const { inboxWrite } = require('./notification_inbox');
const DAY_MILLIS = 24 * 60 * 60 * 1000;
const ACCEPTANCE_QUEUE_READ_LIMIT = 50;

function timestampMillis(value) {
  if (typeof value === 'number') {
    return Number.isFinite(value) ? value : null;
  }

  if (!value || (typeof value !== 'object' && typeof value !== 'function')) {
    return null;
  }

  if (typeof value.toMillis === 'function') {
    try {
      const millis = value.toMillis();
      if (typeof millis === 'number' && Number.isFinite(millis)) return millis;
    } catch (_) {
      // Try the toDate fallback when toMillis is unavailable or invalid.
    }
  }

  if (typeof value.toDate === 'function') {
    try {
      const date = value.toDate();
      if (date && typeof date.getTime === 'function') {
        const millis = date.getTime();
        if (typeof millis === 'number' && Number.isFinite(millis)) return millis;
      }
    } catch (_) {
      // Invalid timestamp values must not cause a request to be cancelled.
    }
  }

  return null;
}

function shouldCancelStaleOpenRequest(data, nowMillis) {
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      typeof nowMillis !== 'number' || !Number.isFinite(nowMillis)) {
    return false;
  }

  const hasScheduledAt = Object.prototype.hasOwnProperty.call(data, 'scheduledAt');
  const expiryBaseMillis = hasScheduledAt ?
    timestampMillis(data.scheduledAt) : timestampMillis(data.createdAt);
  if (expiryBaseMillis === null) return false;

  return nowMillis - expiryBaseMillis > DAY_MILLIS;
}

function stageExpiryNotice(transaction, db, recipientUid, title, body, event, deps) {
  if (typeof recipientUid !== 'string' || !recipientUid) return null;
  const notification = { recipientUid, type: 'system', title, body };
  const { ref, data } = inboxWrite(db, notification, event, deps.serverTimestamp);
  transaction.create(ref, data);
  return notification;
}

function isRequestUser(uid) {
  return typeof uid === 'string' && uid.length > 0 && uid.length <= 128 &&
    !uid.includes('/') && uid !== '.' && uid !== '..' && !/^__.*__$/.test(uid);
}

async function expireRecitationAcceptance(db, ref, now, deps) {
  return db.runTransaction(async (transaction) => {
    const data = (await transaction.get(ref)).data();
    const pending = data?.pendingAcceptance;
    const expiry = timestampMillis(pending?.expiresAt);
    if (data?.status !== 'open' || expiry === null || expiry >= now) return [];

    const { studentUid } = data;
    if (!isRequestUser(studentUid)) {
      transaction.update(ref, {
        status: 'cancelled',
        pendingAcceptance: null,
        queuedAcceptances: [],
      });
      return [];
    }

    const availability = timestampMillis(data.availableUntil) ?? Infinity;
    const base = timestampMillis(Object.prototype.hasOwnProperty.call(data, 'scheduledAt')
      ? data.scheduledAt : data.createdAt);
    const ageDeadline = base === null ? Infinity : base + DAY_MILLIS;
    const deadline = Math.min(availability, ageDeadline);
    const dead = deadline < now;
    const student = await transaction.get(db.collection('users').doc(studentUid));
    const linked = new Set(student?.exists && Array.isArray(student.data()?.assistants) ? student.data().assistants : []);
    const isEligible = (uid) => isRequestUser(uid) && uid !== studentUid && linked.has(uid);
    if (dead) {
      transaction.update(ref, { status: 'cancelled', pendingAcceptance: null, queuedAcceptances: [] });
    } else {
      const seen = new Set([pending.assistantUid]);
      const queue = (Array.isArray(data.queuedAcceptances) ? data.queuedAcceptances : [])
        .filter((item) => {
          const uid = item?.assistantUid;
          if (seen.has(uid)) return false;
          seen.add(uid);
          return true;
        });
      const candidates = queue.slice(0, ACCEPTANCE_QUEUE_READ_LIMIT);
      const unchecked = queue.slice(ACCEPTANCE_QUEUE_READ_LIMIT);
      const [next, ...eligibleQueue] = candidates.filter((item) => isEligible(item?.assistantUid));
      if (!next && unchecked.length > 0) {
        // The same expired acceptance is picked up by the next scheduled scan.
        // Defer warnings until the transition is committed, and preserve the FIFO tail.
        transaction.update(ref, { queuedAcceptances: unchecked });
        return [];
      }
      transaction.update(ref, {
        pendingAcceptance: next ? { ...next, expiresAt: deps.fromMillis(now + 5 * 60 * 1000) } : null,
        queuedAcceptances: [...eligibleQueue, ...unchecked],
      });
    }
    const event = ['recitation-acceptance-expired', ref.id, expiry];
    const notices = [];
    if (student?.exists && deadline > expiry) {
      transaction.update(student.ref, { nonComplianceCount: (student.data().nonComplianceCount || 0) + 1 });
      notices.push(stageExpiryNotice(transaction, db, studentUid, 'تحذير الإهمال',
        'لقد تخلفت عن الرد على مساعدك المتاح خلال الوقت المحدد. تكرار هذا السلوك قد يعرض حسابك للإيقاف.',
        [...event, 'student'], deps));
    }
    if (isRequestUser(pending.assistantUid) && pending.assistantUid !== studentUid) {
      notices.push(stageExpiryNotice(transaction, db, pending.assistantUid, 'انتهاء وقت الانتظار',
        'لم يقم الطالب بالدخول لغرفة التسميع في الوقت المحدد. يمكنك قبول طلبات أخرى.',
        [...event, 'assistant'], deps));
    }
    if (dead) {
      const body = availability < ageDeadline
        ? 'انتهت صلاحية طلب التسميع الخاص بك لعدم توفر مساعدين متاحين في الوقت المحدد.'
        : 'تم إلغاء طلب التسميع الخاص بك لعدم توفر مساعدين متاحين في الوقت الحالي.';
      notices.push(stageExpiryNotice(transaction, db, studentUid, 'إلغاء الطلب', body,
        ['recitation-request-cancelled', ref.id], deps));
    }
    return notices.filter(Boolean);
  });
}

async function cancelExpiredOpenRequest(db, ref, now, reason, deps) {
  return db.runTransaction(async (transaction) => {
    const data = (await transaction.get(ref)).data();
    if (data?.status !== 'open') return null;
    const pastAvailability = timestampMillis(data.availableUntil);
    const due = reason === 'availability'
      ? pastAvailability !== null && pastAvailability < now
      : shouldCancelStaleOpenRequest(data, now);
    if (!due) return null;
    if (!isRequestUser(data.studentUid)) {
      transaction.update(ref, { status: 'cancelled', pendingAcceptance: null, queuedAcceptances: [] });
      return null;
    }
    transaction.update(ref, { status: 'cancelled' });
    const body = reason === 'availability'
      ? 'انتهت صلاحية طلب التسميع الخاص بك لعدم توفر مساعدين متاحين في الوقت المحدد.'
      : 'تم إلغاء طلب التسميع الخاص بك لعدم توفر مساعدين متاحين في الوقت الحالي.';
    return stageExpiryNotice(transaction, db, data.studentUid, 'إلغاء الطلب', body,
      ['recitation-request-cancelled', ref.id], deps);
  });
}

async function drainQuery(baseQuery, {
  pageSize = 200,
  maxPages = 5,
  startAfter = null,
  cursorOf,
  handle,
  deadlineMs,
  nowMs = Date.now,
  logger,
}) {
  let processed = 0;
  const pastDeadline = () => Boolean(deadlineMs) && nowMs() > deadlineMs;
  for (let page = 0; page < maxPages; page += 1) {
    // The deadline is shared by every query of a sweep and checked per row, so
    // a later query never starts, and a page never continues, past the budget.
    if (pastDeadline()) break;
    let q = baseQuery.limit(pageSize);
    if (startAfter) q = q.startAfter(...startAfter);
    const snap = await q.get();
    for (const doc of snap.docs) {
      if (pastDeadline()) return { processed, exhausted: false, cursor: startAfter };
      try {
        await handle(doc);
      } catch (e) {
        logger?.error?.('expiry row failed', doc.id, e?.message);
      }
      processed += 1;
      startAfter = cursorOf(doc);
    }
    if (snap.docs.length < pageSize) return { processed, exhausted: true, cursor: null };
  }
  return { processed, exhausted: false, cursor: startAfter };
}

async function runExpirySweep(db, nowTs, deps) {
  const now = nowTs.toMillis();
  const clock = typeof deps.nowMs === 'function' ? deps.nowMs : Date.now;
  // Each query gets a fair share of the time left, so a backlog in one query
  // never starves the others: 1/3 for pending, 1/2 of the rest for age, then all.
  const drainDeps = (queriesLeft) => {
    let deadlineMs = deps.deadlineMs;
    if (deadlineMs) {
      const left = Math.max(0, deadlineMs - clock());
      deadlineMs = Math.min(deadlineMs, clock() + Math.floor(left / queriesLeft));
    }
    return {
      pageSize: deps.pageSize,
      maxPages: deps.maxPages,
      deadlineMs,
      nowMs: clock,
      logger: deps.logger,
    };
  };

  // A failure in one query or in the cursor store is logged and never skips
  // the later cleanup queries of the same sweep.
  const guarded = async (label, work, fallback) => {
    try {
      return await work();
    } catch (e) {
      deps.logger?.error?.(`expiry ${label} failed`, e?.message);
      return fallback;
    }
  };
  const failed = { processed: 0, exhausted: false, cursor: null };

  const pending = await guarded('pending', () => drainQuery(
    db.collection('recitationRequests')
      .where('status', '==', 'open')
      .where('pendingAcceptance.expiresAt', '<', nowTs)
      .orderBy('pendingAcceptance.expiresAt'),
    {
      ...drainDeps(3),
      cursorOf: (doc) => [doc],
      handle: async (doc) => {
        const notices = await expireRecitationAcceptance(db, doc.ref, now, deps);
        await Promise.all(notices.map(deps.pushNotice));
      },
    },
  ), failed);

  const oneDayAgo = deps.fromMillis(now - DAY_MILLIS);
  const cursorLoad = await guarded('cursor load', async () => ({ value: await deps.cursorStore.load() }), null);
  const storedCursor = cursorLoad?.value ?? null;
  // Without a readable cursor the age drain is skipped this run, so it never
  // overwrites a stored cursor it could not see.
  const age = !cursorLoad ? failed : await guarded('age', () => drainQuery(
    db.collection('recitationRequests')
      .where('status', '==', 'open')
      .where('createdAt', '<', oneDayAgo)
      .orderBy('createdAt')
      .orderBy(deps.documentIdField),
    {
      ...drainDeps(2),
      startAfter: storedCursor ? [storedCursor.createdAt, storedCursor.docId] : null,
      cursorOf: (doc) => [doc.get('createdAt'), doc.id],
      handle: async (doc) => {
        const notice = await cancelExpiredOpenRequest(db, doc.ref, now, 'age', deps);
        if (notice) await deps.pushNotice(notice);
      },
    },
  ), failed);
  if (cursorLoad && age !== failed) {
    await guarded('cursor save', async () => {
      if (age.exhausted) {
        await deps.cursorStore.save(null);
      } else if (age.cursor) {
        await deps.cursorStore.save({ createdAt: age.cursor[0], docId: age.cursor[1] });
      }
    }, null);
  }

  const availability = await guarded('availability', () => drainQuery(
    db.collection('recitationRequests')
      .where('status', '==', 'open')
      .where('availableUntil', '<', nowTs)
      .orderBy('availableUntil'),
    {
      ...drainDeps(1),
      cursorOf: (doc) => [doc],
      handle: async (doc) => {
        const notice = await cancelExpiredOpenRequest(db, doc.ref, now, 'availability', deps);
        if (notice) await deps.pushNotice(notice);
      },
    },
  ), failed);

  return { pending: pending.processed, age: age.processed, availability: availability.processed };
}

module.exports = {
  shouldCancelStaleOpenRequest,
  expireRecitationAcceptance,
  cancelExpiredOpenRequest,
  drainQuery,
  runExpirySweep,
};
