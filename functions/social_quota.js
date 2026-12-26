'use strict';

const functions = require('firebase-functions/v1');
const admin = require('./firebase_admin_compat');
const { FieldPath, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { HttpsError } = functions.https;
const { inboxEventId, recitationAcceptance } = require('./notification_inbox');

const RELATIONSHIP_REQUESTS_PER_DAY = 20;
const NOTIFICATIONS_PER_RECIPIENT_PER_DAY = 20;
const NOTIFICATIONS_PER_SENDER_PER_DAY = 200;
const PUBLIC_SEARCH_MAX = 2;
const PUBLIC_SEARCH_WINDOW_DAYS = 30;
const MAX_NOTIFICATIONS_PER_CALL = 50;
const FANOUT_BATCH_SIZE = 400;
const DAY_MS = 24 * 60 * 60 * 1000;

const ALLOWED_NOTIFICATION_TYPES = new Set([
  'system',
  'sessionRequest',
  'sessionAccepted',
  'sessionRejected',
  'sessionRescheduled',
  'rescheduleAccepted',
  'sessionEnded',
  'directSessionRequest',
  'relationshipRequest',
  'publicRequest',
  'competitionSessionRequest',
  'relationshipAccepted',
]);
const UNSAFE_NOTIFICATION_TEXT = /https?:\/\/|www\.|<[\p{L}/!]|[\p{Cc}\p{Zl}\p{Zp}]/iu;
const CANCELLATION_TITLE = 'إلغاء طلب التسميع';
const CANCELLATION_PREFIX = 'طالب التسميع ';
const CANCELLATION_SUFFIX = ' ألغى الطلب. سيتم احتساب ذلك في رصيد حالات عدم الالتزام الخاصة به.';

function fail(deps, code, message) {
  const ErrorType = deps.HttpsError || HttpsError;
  throw new ErrorType(code, message);
}

function authenticatedUid(context, deps) {
  const uid = context?.auth?.uid;
  if (typeof uid !== 'string' || uid.trim().length === 0) {
    fail(deps, 'unauthenticated', 'يجب تسجيل الدخول لإكمال العملية.');
  }
  return uid.trim();
}

function asDate(value) {
  if (value instanceof Date) return value;
  if (value && typeof value.toDate === 'function') return value.toDate();
  return null;
}

function timestampFromMillis(deps, millis) {
  if (typeof deps.Timestamp.fromMillis === 'function') {
    return deps.Timestamp.fromMillis(millis);
  }
  return deps.Timestamp.fromDate(new Date(millis));
}

function nowMillis(deps) {
  const value = deps.now ? deps.now() : Date.now();
  if (value instanceof Date) return value.getTime();
  if (value && typeof value.toMillis === 'function') return value.toMillis();
  if (value && typeof value.toDate === 'function') return value.toDate().getTime();
  return Number(value);
}

function quotaDay(deps) {
  const millis = nowMillis(deps);
  const date = new Date(millis);
  const dayStart = Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate());
  const day = `${date.getUTCFullYear()}${String(date.getUTCMonth() + 1).padStart(2, '0')}${String(date.getUTCDate()).padStart(2, '0')}`;
  return {
    millis,
    day,
    expiresAt: timestampFromMillis(deps, dayStart + 3 * DAY_MS),
  };
}

function countFrom(snapshot) {
  const count = snapshot.exists ? snapshot.data()?.count : 0;
  return Number.isSafeInteger(count) && count >= 0 ? count : 0;
}

function displayName(data, fallback) {
  for (const field of ['fullName', 'username', 'name']) {
    if (typeof data?.[field] === 'string' && data[field].trim().length > 0) {
      return data[field].trim();
    }
  }
  return fallback;
}

function matchesCancellationTemplate({ title, body }) {
  if (title !== CANCELLATION_TITLE || !body.startsWith(CANCELLATION_PREFIX) ||
      !body.endsWith(CANCELLATION_SUFFIX)) {
    return false;
  }
  const name = body.slice(CANCELLATION_PREFIX.length, -CANCELLATION_SUFFIX.length);
  return name.trim().length > 0 && [...name].length <= 60;
}

function validateNotificationInput(data, senderUid, deps) {
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      !Array.isArray(data.notifications) || data.notifications.length < 1 ||
      data.notifications.length > MAX_NOTIFICATIONS_PER_CALL) {
    fail(deps, 'invalid-argument', 'بيانات الإشعار غير صالحة.');
  }

  const seen = new Set();
  const notifications = data.notifications.map((item) => {
    if (!item || typeof item !== 'object' || Array.isArray(item) ||
        typeof item.recipientUid !== 'string' || item.recipientUid.trim().length === 0 ||
        !ALLOWED_NOTIFICATION_TYPES.has(item.type) ||
        typeof item.title !== 'string' || item.title.length > 120 ||
        UNSAFE_NOTIFICATION_TEXT.test(item.title) ||
        typeof item.body !== 'string' || item.body.length > 500 ||
        UNSAFE_NOTIFICATION_TEXT.test(item.body) ||
        typeof item.referenceId !== 'string' || item.referenceId.length > 200) {
      fail(deps, 'invalid-argument', 'بيانات الإشعار غير صالحة.');
    }
    const recipientUid = item.recipientUid.trim();
    if (recipientUid.includes('/') || recipientUid === senderUid) {
      fail(deps, 'invalid-argument', 'مستلم الإشعار غير صالح.');
    }
    const notification = {
      recipientUid,
      type: item.type,
      title: item.title,
      body: item.body,
      referenceId: item.referenceId,
    };
    const key = `${recipientUid}\u001f${item.type}\u001f${item.referenceId}`;
    if (seen.has(key)) fail(deps, 'invalid-argument', 'توجد عناصر مكررة في الدفعة.');
    seen.add(key);
    return notification;
  });
  return notifications;
}

function notificationQuotaRefs(db, senderUid, recipientUids, day) {
  const nRef = db.collection('socialQuotas').doc(`n_${senderUid}_${day}`);
  const pRefs = new Map();
  for (const recipientUid of recipientUids) {
    pRefs.set(recipientUid, db.collection('socialQuotas')
      .doc(`p_${senderUid}_${recipientUid}_${day}`));
  }
  return { nRef, pRefs };
}

async function readNotificationQuotas(transaction, refs) {
  const nSnapshot = await transaction.get(refs.nRef);
  const pSnapshots = new Map();
  for (const [recipientUid, ref] of refs.pRefs) {
    pSnapshots.set(recipientUid, await transaction.get(ref));
  }
  return { nCount: countFrom(nSnapshot), pSnapshots };
}

function writeNotificationQuotas(transaction, refs, current, increments, expiresAt) {
  transaction.set(refs.nRef, {
    count: current.nCount + increments.total,
    expiresAt,
  });
  for (const [recipientUid, increment] of increments.perRecipient) {
    transaction.set(refs.pRefs.get(recipientUid), {
      count: countFrom(current.pSnapshots.get(recipientUid)) + increment,
      expiresAt,
    });
  }
}

function notificationData(notification, senderUid, senderName, deps) {
  return {
    recipientUid: notification.recipientUid,
    senderUid,
    senderName,
    type: notification.type,
    title: notification.title,
    body: notification.body,
    referenceId: notification.referenceId,
    status: 'unread',
    createdAt: deps.FieldValue.serverTimestamp(),
  };
}

// The caller has already verified the sender, recipient and referenced action.
async function stageVerifiedNotification(
  transaction, notification, deps, quotaWindow = quotaDay({ Timestamp, ...deps }),
) {
  const { id, senderUid, senderName, recipientUid } = notification;
  const { day, expiresAt } = quotaWindow;
  const refs = notificationQuotaRefs(deps.db, senderUid, [recipientUid], day);
  const current = await readNotificationQuotas(transaction, refs);
  if (current.nCount >= NOTIFICATIONS_PER_SENDER_PER_DAY ||
      countFrom(current.pSnapshots.get(recipientUid)) >= NOTIFICATIONS_PER_RECIPIENT_PER_DAY) {
    fail(deps, 'resource-exhausted', 'تم بلوغ الحد اليومي للإشعارات.');
  }
  writeNotificationQuotas(transaction, refs, current, {
    total: 1,
    perRecipient: new Map([[recipientUid, 1]]),
  }, expiresAt);
  transaction.create(deps.db.collection('notifications').doc(id),
    notificationData(notification, senderUid, senderName, deps));
}

// Older clients send these same events after saving a recitation request.
// Use the trigger's ID only after matching the authenticated parties to that
// source. Session and studentRequest notices keep their existing behavior.
async function legacyRecitationInboxId(transaction, db, notification, senderUid) {
  const { type, referenceId, recipientUid } = notification;
  if (!['directSessionRequest', 'sessionAccepted'].includes(type) ||
      !validUid(referenceId) || referenceId.includes(':')) return undefined;
  const request = (await transaction.get(db.collection('recitationRequests').doc(referenceId))).data();
  if (!request) return undefined;
  if (type === 'directSessionRequest' && request.studentUid === senderUid &&
      (request.targetAssistantUid != null
        ? request.targetAssistantUid === recipientUid
        : Array.isArray(request.assistantUids) && request.assistantUids.includes(recipientUid))) {
    if (!['open', 'scheduled'].includes(request.status)) return null;
    return inboxEventId(['recitation-request', referenceId], recipientUid);
  }
  if (type === 'sessionAccepted' && request.studentUid === recipientUid) {
    const acceptance = recitationAcceptance(referenceId, request);
    if (acceptance?.senderUid === senderUid) return inboxEventId(acceptance.event, recipientUid);
    if (request.claimedBy === senderUid ||
        (Array.isArray(request.assistantUids) && request.assistantUids.includes(senderUid))) return null;
  }
  return undefined;
}

async function handleSendUserNotifications(data, context, deps) {
  const senderUid = authenticatedUid(context, deps);
  const notifications = validateNotificationInput(data, senderUid, deps);
  const recipientUids = [...new Set(notifications.map((item) => item.recipientUid))];
  const { day, expiresAt } = quotaDay(deps);
  const senderRef = deps.db.collection('users').doc(senderUid);
  const recipientRefs = new Map(recipientUids.map((uid) => [
    uid,
    deps.db.collection('users').doc(uid),
  ]));
  const notificationRefs = notifications.map(() => deps.db.collection('notifications').doc());

  return deps.db.runTransaction(async (transaction) => {
    const senderSnapshot = await transaction.get(senderRef);
    if (!senderSnapshot.exists) fail(deps, 'not-found', 'المستخدم غير موجود.');
    const sender = senderSnapshot.data();
    const isAdmin = context.auth.token?.admin === true && sender?.role === 'admin';
    if (!isAdmin && notifications.some((item) =>
      item.type === 'system' && !matchesCancellationTemplate(item))) {
      fail(deps, 'invalid-argument', 'نص إشعار النظام غير صالح.');
    }
    for (const recipientUid of recipientUids) {
      const recipientSnapshot = await transaction.get(recipientRefs.get(recipientUid));
      if (!recipientSnapshot.exists) fail(deps, 'not-found', 'المستلم غير موجود.');
    }

    const staged = [];
    for (const [index, notification] of notifications.entries()) {
      const eventId = await legacyRecitationInboxId(transaction, deps.db, notification, senderUid);
      if (eventId === null) continue;
      const ref = eventId ? deps.db.collection('notifications').doc(eventId) : notificationRefs[index];
      if (eventId && (await transaction.get(ref)).exists) continue;
      staged.push({ notification, ref });
    }
    if (staged.length === 0) return { created: 0 };

    const quotaRefs = notificationQuotaRefs(deps.db, senderUid,
      new Set(staged.map(({ notification }) => notification.recipientUid)), day);
    const current = await readNotificationQuotas(transaction, quotaRefs);
    const perRecipient = new Map();
    const created = staged.length;
    for (const { notification } of staged) {
      perRecipient.set(notification.recipientUid,
        (perRecipient.get(notification.recipientUid) || 0) + 1);
    }
    if (current.nCount + created > NOTIFICATIONS_PER_SENDER_PER_DAY) {
      fail(deps, 'resource-exhausted', 'تم بلوغ الحد اليومي للإشعارات.');
    }
    for (const [recipientUid, increment] of perRecipient) {
      if (countFrom(current.pSnapshots.get(recipientUid)) + increment >
          NOTIFICATIONS_PER_RECIPIENT_PER_DAY) {
        fail(deps, 'resource-exhausted', 'تم بلوغ الحد اليومي للإشعارات لهذا المستلم.');
      }
    }

    const senderName = displayName(sender, 'مستخدم');
    writeNotificationQuotas(transaction, quotaRefs, current, {
      total: created,
      perRecipient,
    }, expiresAt);
    for (const { notification, ref } of staged) {
      transaction.set(ref, notificationData(notification, senderUid, senderName, deps));
    }
    return { created };
  });
}

function validUid(value) {
  return typeof value === 'string' && value.trim().length > 0 && !value.includes('/');
}

function cleanUid(value) {
  return value.trim();
}

function relationshipQuery(db, studentUid, assistantUid) {
  return db.collection('studentRequests')
    .where('studentUid', '==', studentUid)
    .where('assistantUid', '==', assistantUid)
    .where('type', '==', 'relationship');
}

async function readDailyRequestQuota(transaction, ref) {
  const snapshot = await transaction.get(ref);
  return { snapshot, count: countFrom(snapshot) };
}

function setDailyRequestQuota(transaction, ref, prior, expiresAt) {
  transaction.set(ref, { count: prior.count + 1, expiresAt });
}

async function createRelationshipRequest(data, actorUid, deps) {
  if (!validUid(data.assistantUid) ||
      (data.studentUid !== undefined && !validUid(data.studentUid))) {
    fail(deps, 'invalid-argument', 'بيانات طلب الربط غير صالحة.');
  }

  const requestedUid = cleanUid(data.assistantUid);
  let studentUid = actorUid;
  let assistantUid = requestedUid;
  if (data.studentUid !== undefined) {
    const requestedStudentUid = cleanUid(data.studentUid);
    if (requestedStudentUid === actorUid) {
      studentUid = actorUid;
      assistantUid = requestedUid;
    } else if (requestedUid === actorUid) {
      studentUid = requestedStudentUid;
      assistantUid = actorUid;
    } else {
      fail(deps, 'permission-denied', 'غير مصرح بهذا الطلب.');
    }
  }
  if (studentUid === assistantUid) {
    fail(deps, 'invalid-argument', 'لا يمكن إنشاء ربط مع الحساب نفسه.');
  }

  const db = deps.db;
  const studentRef = db.collection('users').doc(studentUid);
  const assistantRef = db.collection('users').doc(assistantUid);
  const actorRef = db.collection('users').doc(actorUid);
  const requestRef = db.collection('studentRequests').doc();
  const quotaWindow = quotaDay(deps);
  const { day, expiresAt } = quotaWindow;
  const requestQuotaRef = db.collection('socialQuotas').doc(`r_${actorUid}_${day}`);
  const notificationId = actorUid === studentUid
    ? inboxEventId(['relationship-request', requestRef.id], assistantUid) : null;

  await db.runTransaction(async (transaction) => {
    const actorSnapshot = await transaction.get(actorRef);
    const studentSnapshot = actorUid === studentUid
      ? actorSnapshot
      : await transaction.get(studentRef);
    const assistantSnapshot = actorUid === assistantUid
      ? actorSnapshot
      : await transaction.get(assistantRef);
    if (!studentSnapshot.exists || !assistantSnapshot.exists) {
      fail(deps, 'not-found', 'أحد المستخدمين غير موجود.');
    }

    const forward = await transaction.get(relationshipQuery(db, studentUid, assistantUid));
    const reverse = await transaction.get(relationshipQuery(db, assistantUid, studentUid));
    const duplicate = [...forward.docs, ...reverse.docs].some((doc) => {
      const request = doc.data();
      return request.status === 'pending' || request.status === 'accepted';
    });
    if (duplicate) fail(deps, 'failed-precondition', 'يوجد طلب نشط بين الطرفين.');

    const linkedAssistants = studentSnapshot.data()?.assistants;
    if (Array.isArray(linkedAssistants) && linkedAssistants.includes(assistantUid)) {
      fail(deps, 'failed-precondition', 'المساعد مرتبط بهذا الطالب بالفعل.');
    }

    const requestQuota = await readDailyRequestQuota(transaction, requestQuotaRef);
    if (requestQuota.count >= RELATIONSHIP_REQUESTS_PER_DAY) {
      fail(deps, 'resource-exhausted', 'تم بلوغ الحد اليومي لطلبات الربط.');
    }

    const studentName = displayName(studentSnapshot.data(), 'مستخدم');
    const assistantName = displayName(assistantSnapshot.data(), 'مساعد');
    if (notificationId) {
      await stageVerifiedNotification(transaction, {
        id: notificationId,
        senderUid: actorUid,
        senderName: studentName,
        recipientUid: assistantUid,
        type: 'relationshipRequest',
        title: 'طلب إضافة مساعد',
        body: `يرغب ${studentName} في إضافتك كمساعد له في التسميع`,
        referenceId: requestRef.id,
      }, deps, quotaWindow);
    }
    transaction.set(requestRef, {
      studentUid,
      studentName,
      assistantUid,
      assistantName,
      initiatorUid: actorUid,
      type: 'relationship',
      status: 'pending',
      createdAt: deps.FieldValue.serverTimestamp(),
    });
    setDailyRequestQuota(transaction, requestQuotaRef, requestQuota, expiresAt);
  });

  return { requestId: requestRef.id };
}

function timestampMillis(value) {
  if (value instanceof Date) return value.getTime();
  if (value && typeof value.toMillis === 'function') return value.toMillis();
  if (value && typeof value.toDate === 'function') return value.toDate().getTime();
  return null;
}

async function fanoutPublicRequest(request, requestId, deps) {
  const baseQuery = deps.db.collection('publicProfiles')
    .where('isPublicAssistant', '==', true)
    .orderBy(FieldPath.documentId())
    .limit(FANOUT_BATCH_SIZE);
  const expectedGender = request.studentGender || 'ذكر';
  const requestRef = deps.db.collection('studentRequests').doc(requestId);
  const studentRef = deps.db.collection('users').doc(request.studentUid);

  let cursor = null;
  while (true) {
    const pageQuery = cursor ? baseQuery.startAfter(cursor) : baseQuery;
    const snapshot = await pageQuery.get();
    const candidateUids = snapshot.docs.flatMap((profileDoc) => {
      const profile = profileDoc.data() || {};
      const assistantGender = typeof profile.gender === 'string' && profile.gender.length > 0
        ? profile.gender
        : 'ذكر';
      return assistantGender === expectedGender && profileDoc.id !== request.studentUid ? [profileDoc.id] : [];
    });
    if (candidateUids.length) {
      // Keep the same document IDs if Firestore retries this page's transaction.
      const noticeRefs = candidateUids.map(() => deps.db.collection('notifications').doc());
      const continues = await deps.db.runTransaction(async (transaction) => {
        const current = (await transaction.get(requestRef)).data();
        if (current?.status !== 'pending' || current.type !== 'public_search' ||
            current.studentUid !== request.studentUid) return false;

        // Current assistants already follow the student, so they get no public notice.
        const studentData = (await transaction.get(studentRef)).data() || {};
        const currentAssistants = new Set(
          Array.isArray(studentData.assistants) ? studentData.assistants : [],
        );
        for (const [index, recipientUid] of candidateUids.entries()) {
          if (currentAssistants.has(recipientUid)) continue;
          transaction.set(noticeRefs[index], {
            recipientUid,
            senderUid: request.studentUid,
            senderName: request.studentName,
            type: 'publicRequest',
            title: 'طلب إضافة مساعد عام',
            body: `يطلب ${request.studentName} إضافة مساعد له`,
            referenceId: requestId,
            status: 'unread',
            createdAt: deps.FieldValue.serverTimestamp(),
          });
        }
        return true;
      });
      if (!continues) return;
    }
    if (snapshot.docs.length < FANOUT_BATCH_SIZE) break;
    cursor = snapshot.docs[snapshot.docs.length - 1];
  }
}

async function createPublicSearchRequest(actorUid, deps) {
  const db = deps.db;
  const actorRef = db.collection('users').doc(actorUid);
  const requestRef = db.collection('studentRequests').doc();
  const { day, millis, expiresAt } = quotaDay(deps);
  const requestQuotaRef = db.collection('socialQuotas').doc(`r_${actorUid}_${day}`);
  const searchQuotaRef = db.collection('socialQuotas').doc(`s_${actorUid}`);
  let request;

  await db.runTransaction(async (transaction) => {
    const userSnapshot = await transaction.get(actorRef);
    if (!userSnapshot.exists) fail(deps, 'not-found', 'المستخدم غير موجود.');

    const requestQuota = await readDailyRequestQuota(transaction, requestQuotaRef);
    const searchSnapshot = await transaction.get(searchQuotaRef);
    const cutoff = millis - PUBLIC_SEARCH_WINDOW_DAYS * DAY_MS;
    const oldDates = Array.isArray(searchSnapshot.data()?.dates)
      ? searchSnapshot.data().dates
      : [];
    const dates = oldDates.filter((value) => {
      const valueMillis = timestampMillis(value);
      return valueMillis !== null && valueMillis >= cutoff && valueMillis <= millis;
    });
    if (dates.length >= PUBLIC_SEARCH_MAX) {
      fail(deps, 'resource-exhausted', 'تم بلوغ الحد العام لطلبات المساعدة.');
    }
    if (requestQuota.count >= RELATIONSHIP_REQUESTS_PER_DAY) {
      fail(deps, 'resource-exhausted', 'تم بلوغ الحد اليومي للطلبات.');
    }

    const userData = userSnapshot.data() || {};
    const studentName = displayName(userData, 'مستخدم');
    const rawGender = typeof userData.gender === 'string' ? userData.gender : '';
    const studentGender = rawGender.length > 0 ? rawGender : 'ذكر';
    request = {
      studentUid: actorUid,
      studentName,
      studentGender,
      assistantUid: '',
      assistantName: '',
      initiatorUid: actorUid,
      type: 'public_search',
      status: 'pending',
      createdAt: deps.FieldValue.serverTimestamp(),
    };
    transaction.set(requestRef, request);
    setDailyRequestQuota(transaction, requestQuotaRef, requestQuota, expiresAt);
    dates.push(timestampFromMillis(deps, millis));
    transaction.set(searchQuotaRef, {
      dates,
      // Keep the rolling-window document until the latest date has aged out,
      // then allow a short TTL grace period.
      expiresAt: timestampFromMillis(deps, millis + (PUBLIC_SEARCH_WINDOW_DAYS + 2) * DAY_MS),
    });
  });

  try {
    await fanoutPublicRequest(request, requestRef.id, deps);
  } catch (_) {
    // The request is already committed. Notification delivery must not turn a
    // successful request into a retry that creates a duplicate request.
    deps.logger?.error?.('Public request notification fanout failed.');
  }
  return { requestId: requestRef.id };
}

async function handleCreateStudentRequest(data, context, deps) {
  const actorUid = authenticatedUid(context, deps);
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      !['relationship', 'public_search'].includes(data.type)) {
    fail(deps, 'invalid-argument', 'بيانات الطلب غير صالحة.');
  }
  if (data.type === 'public_search') return createPublicSearchRequest(actorUid, deps);
  return createRelationshipRequest(data, actorUid, deps);
}

function createSocialQuotaHandlers(deps) {
  return {
    sendUserNotifications: (data, context) => handleSendUserNotifications(data, context, deps),
    createStudentRequest: (data, context) => handleCreateStudentRequest(data, context, deps),
  };
}

const sendUserNotifications = functions.region('us-central1').https.onCall((data, context) =>
  createSocialQuotaHandlers({
    db: admin.firestore(),
    FieldValue,
    Timestamp,
  }).sendUserNotifications(data, context));

const createStudentRequest = functions.region('us-central1').https.onCall((data, context) =>
  createSocialQuotaHandlers({
    db: admin.firestore(),
    FieldValue,
    Timestamp,
  }).createStudentRequest(data, context));

module.exports = {
  RELATIONSHIP_REQUESTS_PER_DAY,
  NOTIFICATIONS_PER_RECIPIENT_PER_DAY,
  NOTIFICATIONS_PER_SENDER_PER_DAY,
  PUBLIC_SEARCH_MAX,
  PUBLIC_SEARCH_WINDOW_DAYS,
  MAX_NOTIFICATIONS_PER_CALL,
  FANOUT_BATCH_SIZE,
  createSocialQuotaHandlers,
  stageVerifiedNotification,
  sendUserNotifications,
  createStudentRequest,
};
