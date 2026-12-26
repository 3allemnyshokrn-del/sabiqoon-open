const { createHash } = require('node:crypto');

const WEEK = 7 * 24 * 60 * 60 * 1000;

function createCallableError(code, message) {
  const error = new Error(message);
  error.code = code;
  return error;
}

function toDate(value) {
  if (value instanceof Date) return value;
  if (typeof value === 'number' && Number.isFinite(value)) return new Date(value);
  if (value && typeof value.toDate === 'function') return value.toDate();
  return null;
}

function toMillis(value) {
  const date = toDate(value);
  const millis = date instanceof Date ? date.getTime() : NaN;
  return Number.isFinite(millis) ? millis : null;
}

function nextRequestId(requestId) {
  return `weekly-${createHash('sha256').update(requestId).digest('hex').slice(0, 32)}`;
}

function waitForDocument(ref, timeoutMs) {
  return new Promise((resolve) => {
    let settled = false;
    let timer;
    let unsubscribe = null;

    const callUnsubscribe = (fn) => {
      if (typeof fn !== 'function') return false;
      fn();
      return true;
    };

    const finish = (value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      const fn = unsubscribe;
      unsubscribe = null;
      if (!callUnsubscribe(fn)) {
        setImmediate(() => callUnsubscribe(unsubscribe));
      }
      resolve(value);
    };

    timer = setTimeout(() => finish(null), timeoutMs);
    const handle = ref.onSnapshot(
      (snapshot) => {
        if (snapshot && snapshot.exists === true) finish(snapshot);
      },
      () => finish(null),
    );

    if (typeof handle === 'function' ||
        (handle && typeof handle.unsubscribe === 'function')) {
      unsubscribe = typeof handle === 'function' ? handle : () => handle.unsubscribe();
      if (settled) {
        const fn = unsubscribe;
        unsubscribe = null;
        callUnsubscribe(fn);
      }
    }
  });
}

async function performRecurringRenewal(requestId, deps = {}) {
  const db = deps.db;
  const fieldValue = deps.FieldValue;
  const timestampFromDate = deps.timestampFromDate;
  if (!db || !fieldValue || typeof timestampFromDate !== 'function') {
    throw new Error('Renewal dependencies are not configured.');
  }
  const nowMs = typeof deps.nowMillis === 'function' ? deps.nowMillis() : Date.now();
  const requestRef = db.collection('recitationRequests').doc(requestId);

  return db.runTransaction(async (transaction) => {
    const requestSnapshot = await transaction.get(requestRef);
    if (!requestSnapshot.exists) {
      // The completion trigger retries on errors; a deleted source request is final.
      return { success: true, renewed: false, reason: 'not-found' };
    }
    const request = requestSnapshot.data();
    const studentUid = request.studentUid;
    const assistantUid = request.claimedBy;
    const sessionId = request.sessionId;
    if (request.isRecurring !== true || request.status !== 'claimed' ||
        !studentUid || !assistantUid || !sessionId ||
        !Array.isArray(request.assistantUids) ||
        !request.assistantUids.includes(assistantUid) ||
        (request.targetAssistantUid && request.targetAssistantUid !== assistantUid)) {
      return { success: true, renewed: false };
    }

    const sessionRef = db.collection('sessions').doc(sessionId);
    const studentRef = db.collection('users').doc(studentUid);
    const nextId = nextRequestId(requestId);
    const nextRef = db.collection('recitationRequests').doc(nextId);
    const studentNotificationRef = db.collection('notifications').doc(`${nextId}-student`);
    const assistantNotificationRef = db.collection('notifications').doc(`${nextId}-assistant`);
    const [sessionSnapshot, studentSnapshot, nextSnapshot,
      studentNotificationSnapshot, assistantNotificationSnapshot] = await Promise.all([
      transaction.get(sessionRef),
      transaction.get(studentRef),
      transaction.get(nextRef),
      transaction.get(studentNotificationRef),
      transaction.get(assistantNotificationRef),
    ]);
    const session = sessionSnapshot.data() || {};
    const student = studentSnapshot.data() || {};
    if (!sessionSnapshot.exists || session.status !== 'completed' ||
        session.requestId !== requestId || session.studentUid !== studentUid ||
        session.assistantUid !== assistantUid ||
        !Array.isArray(student.assistants) || !student.assistants.includes(assistantUid)) {
      throw createCallableError('failed-precondition', 'لم تكتمل الجلسة أو انتهى ارتباط المساعد.');
    }

    const scheduledAtMs = toMillis(request.scheduledAt);
    if (scheduledAtMs === null) {
      throw createCallableError('failed-precondition', 'الموعد الأصلي لا يحتوي على وقت صالح.');
    }
    let nextMs = scheduledAtMs + WEEK;
    if (nextMs <= nowMs) {
      nextMs += Math.ceil((nowMs - nextMs + 1) / WEEK) * WEEK;
    }
    const nextScheduledAt = new Date(nextMs);
    if (nextSnapshot.exists) {
      const existing = nextSnapshot.data() || {};
      const existingScheduledMs = toMillis(existing.scheduledAt);
      const offset = existingScheduledMs === null ? NaN : existingScheduledMs - scheduledAtMs;
      if (existing.recurrenceSourceRequestId !== requestId ||
          existing.studentUid !== studentUid || existing.claimedBy !== assistantUid ||
          !(offset > 0 && offset % WEEK === 0)) {
        throw createCallableError('already-exists', 'معرّف التجديد مستخدم لطلب مختلف.');
      }
    }
    const result = { success: true, renewed: true, idempotent: nextSnapshot.exists, requestId: nextId };
    if (nextSnapshot.exists && studentNotificationSnapshot.exists && assistantNotificationSnapshot.exists) {
      return result;
    }
    if (!nextSnapshot.exists) transaction.create(nextRef, {
      studentUid,
      studentName: request.studentName || '',
      assistantUids: [...new Set(student.assistants)],
      targetAssistantUid: assistantUid,
      claimedBy: assistantUid,
      assistantName: request.assistantName || '',
      status: 'scheduled_accepted',
      segments: Array.isArray(request.segments) ? request.segments : [],
      sessionType: request.sessionType || 'memorization',
      createdAt: fieldValue.serverTimestamp(),
      scheduledAt: timestampFromDate(nextScheduledAt),
      totalPages: Number(request.totalPages) || 0,
      isRecurring: true,
      recurringDays: Array.isArray(request.recurringDays) ? request.recurringDays : [],
      competitionId: request.competitionId || null,
      planId: request.planId || null,
      planType: request.planType || 'memorization',
      planSelectionMode: request.planSelectionMode || 'none',
      needsPlanRefresh: true,
      sessionId: null,
      pendingAcceptance: null,
      queuedAcceptances: [],
      recurrenceSourceRequestId: requestId,
    });
    createRenewalNotifications({
      transaction,
      fieldValue,
      studentUid,
      assistantUid,
      nextId,
      studentNotificationRef,
      assistantNotificationRef,
      studentNotificationExists: studentNotificationSnapshot.exists,
      assistantNotificationExists: assistantNotificationSnapshot.exists,
    });
    return result;
  });
}

async function handleRenewRecurringRequest(data, context, deps = {}) {
  const db = deps.db;
  const actor = context?.auth?.uid;
  const requestId = typeof data?.requestId === 'string' ? data.requestId.trim() : '';

  if (!actor) throw createCallableError('unauthenticated', 'تسجيل الدخول مطلوب.');
  if (!requestId || requestId.includes('/')) {
    throw createCallableError('invalid-argument', 'معرّف طلب التسميع غير صالح.');
  }
  if (!db) {
    throw new Error('Renewal dependencies are not configured.');
  }

  const requestSnapshot = await db.collection('recitationRequests').doc(requestId).get();
  if (!requestSnapshot.exists) {
    throw createCallableError('not-found', 'طلب التسميع الأصلي غير موجود.');
  }
  const request = requestSnapshot.data() || {};
  if (actor !== request.studentUid && actor !== request.claimedBy) {
    throw createCallableError('permission-denied', 'لست طرفًا في جلسة التسميع.');
  }
  if (request.isRecurring !== true) {
    return { success: true, renewed: false };
  }

  const nextId = nextRequestId(requestId);
  const nextRef = db.collection('recitationRequests').doc(nextId);
  const snap = await (deps.waitForDocument || waitForDocument)(
    nextRef,
    deps.renewalWaitMs ?? 8000,
  );
  if (snap && snap.exists && snap.data()?.recurrenceSourceRequestId === requestId) {
    return { success: true, renewed: true, idempotent: true, requestId: nextId };
  }
  return { success: true, renewed: false, pending: true };
}

async function handleRecurringSessionCompletion(sessionData, deps = {}) {
  const requestId = typeof sessionData?.requestId === 'string'
    ? sessionData.requestId.trim()
    : '';
  if (sessionData?.status !== 'completed' || !requestId) {
    return { success: true, renewed: false, reason: 'not-recurring' };
  }
  return performRecurringRenewal(requestId, deps);
}

function createRenewalNotifications({
  transaction,
  fieldValue,
  studentUid,
  assistantUid,
  nextId,
  studentNotificationRef,
  assistantNotificationRef,
  studentNotificationExists,
  assistantNotificationExists,
}) {
  const common = {
    senderUid: 'system',
    senderName: 'النظام',
    type: 'system',
    title: 'تجديد الموعد الأسبوعي',
    status: 'unread',
    referenceId: nextId,
    createdAt: fieldValue.serverTimestamp(),
  };
  if (!studentNotificationExists) {
    transaction.create(studentNotificationRef, {
      ...common,
      recipientUid: studentUid,
      body: 'تم تحديد موعد التسميع الأسبوعي القادم تلقائياً.',
    });
  }
  if (!assistantNotificationExists) {
    transaction.create(assistantNotificationRef, {
      ...common,
      recipientUid: assistantUid,
      body: 'تم تحديد موعد التسميع الأسبوعي القادم تلقائياً للطالب.',
    });
  }
}

module.exports = {
  handleRenewRecurringRequest,
  handleRecurringSessionCompletion,
  performRecurringRenewal,
  waitForDocument,
};
