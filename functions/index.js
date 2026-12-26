const functions = require('firebase-functions/v1');
const admin = require('./firebase_admin_compat');
const { deliverPush } = require('./push_delivery');
const { isNotificationPair, recordInboxEvent, recitationAcceptance } = require('./notification_inbox');
const {
  FieldPath,
  FieldValue,
  Timestamp,
} = require('firebase-admin/firestore');
admin.initializeApp();

// Server-side AI gateway and one-time secret migration callable.
exports.generateAi = require('./ai_gateway').generateAi;
exports.migrateAiSecrets = require('./ai_gateway').migrateAiSecrets;
exports.resetAiGatewayMetrics = require('./ai_gateway').resetAiGatewayMetrics;

// Privacy-bounded client diagnostics; callable endpoints require App Check.
exports.reportClientIncident = require('./client_incident_reporting').reportClientIncident;
exports.getRecentClientIncidents = require('./client_incident_reporting').getRecentClientIncidents;

// Validated user uploads; image bytes are inspected before Storage writes.
exports.uploadProfilePicture = require('./user_uploads').uploadProfilePicture;
exports.submitFeedback = require('./user_uploads').submitFeedback;

// Accept deletion requests without modifying accounts or their records.
exports.requestAccountDeletion = require('./account_deletion').requestAccountDeletion;
exports.getAccountDeletionStatus = require('./account_deletion').getAccountDeletionStatus;
exports.cancelAccountDeletion = require('./account_deletion').cancelAccountDeletion;
exports.processAccountDeletions = require('./account_deletion_worker').processAccountDeletions;
exports.markSessionChatActivity = require('./session_chat_activity').markSessionChatActivity;
exports.markCompetitionChatActivity = require('./session_chat_activity').markCompetitionChatActivity;
exports.reportSessionChatMessage = require('./session_chat_moderation').reportSessionChatMessage;

const { handleRecordSessionQuality } = require('./session_quality');
exports.recordSessionQuality = functions
  .region('us-central1')
  .https.onCall((data, context) => handleRecordSessionQuality(data, context, {
    db: admin.firestore(),
    FieldValue,
    serverTimestamp: () => FieldValue.serverTimestamp(),
  }));
// Disabled until the AGORA_APP_CERTIFICATE secret is configured.
// exports.createAgoraRtcToken = require('./agora_token').createAgoraRtcToken;

// Reviewed secure server completion fallback (completeSession only).
exports.completeCompetitionSession = require('./competition_commands').completeCompetitionSession;
exports.createPrivateCompetition = functions
  .region('us-central1')
  .https.onCall(require('./competition_commands').handleCreatePrivateCompetition);
exports.recordCompetitionReading = require('./competition_reading').recordCompetitionReading;

const {
  handleReactivateCompetition,
  handleResetCompetitionCycleProgress,
} = require('./competition_cycle_commands');
exports.reactivateCompetition = functions
  .region('us-central1')
  .https.onCall((data, context) => handleReactivateCompetition(data, context, {
    db: admin.firestore(),
    FieldValue,
    now: Date.now(),
    timestampFromMillis: (milliseconds) => Timestamp.fromMillis(milliseconds),
    serverTimestamp: () => FieldValue.serverTimestamp(),
  }));
exports.resetCompetitionCycleProgress = functions
  .region('us-central1')
  .https.onCall((data, context) => handleResetCompetitionCycleProgress(data, context, {
    db: admin.firestore(),
    FieldValue,
    now: Date.now(),
  }));

const {
  handleCheckBoardQuestionAnswer,
  handleMigrateBoardAnswerKeys,
  handleSaveTadabburContent,
} = require('./tadabbur_answer_commands');
exports.checkBoardQuestionAnswer = functions
  .region('us-central1')
  .https.onCall((data, context) => handleCheckBoardQuestionAnswer(data, context, {
    db: admin.firestore(),
    now: () => Date.now(),
  }));
exports.migrateBoardAnswerKeys = functions
  .region('us-central1')
  .https.onCall((data, context) => handleMigrateBoardAnswerKeys(data, context, {
    db: admin.firestore(),
    documentIdField: FieldPath.documentId(),
    serverTimestamp: () => FieldValue.serverTimestamp(),
  }));
exports.saveTadabburContent = functions
  .region('us-central1')
  .https.onCall((data, context) => handleSaveTadabburContent(data, context, {
    db: admin.firestore(),
    serverTimestamp: () => FieldValue.serverTimestamp(),
  }));

const {
  handleCreateTadabburCompetition,
} = require('./tadabbur_competition_commands');
exports.createTadabburCompetition = functions
  .runWith({ timeoutSeconds: 180, memory: '512MB' })
  .region('us-central1')
  .https.onCall((data, context) => handleCreateTadabburCompetition(data, context, {
    db: admin.firestore(),
    documentIdField: FieldPath.documentId(),
    now: () => Date.now(),
    timestampFromMillis: (milliseconds) => Timestamp.fromMillis(milliseconds),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    logger: functions.logger,
  }));

const {
  handleBeginTadabburCompetitionPage,
  handleSubmitTadabburCompetitionAnswer,
  handleSubmitTadabburCompetitionPage,
} = require('./tadabbur_competition_answer_commands');
const tadabburCompetitionAnswerDeps = {
  db: admin.firestore(),
  now: () => Date.now(),
  serverTimestamp: () => FieldValue.serverTimestamp(),
};
exports.beginTadabburCompetitionPage = functions
  .region('us-central1')
  .https.onCall((data, context) =>
    handleBeginTadabburCompetitionPage(data, context, tadabburCompetitionAnswerDeps));
exports.submitTadabburCompetitionAnswer = functions
  .region('us-central1')
  .https.onCall((data, context) =>
    handleSubmitTadabburCompetitionAnswer(data, context, tadabburCompetitionAnswerDeps));
exports.submitTadabburCompetitionPage = functions
  .region('us-central1')
  .https.onCall((data, context) =>
    handleSubmitTadabburCompetitionPage(data, context, tadabburCompetitionAnswerDeps));

// Trusted user-role changes keep the legacy display field aligned with the
// Firebase Auth admin custom claim used by Rules and privileged callables.
exports.setUserRole = require('./admin_commands').setUserRole;

const {
  handleRenewRecurringRequest,
  handleRecurringSessionCompletion,
} = require('./recurring_commands');
const recurringDeps = {
  db: admin.firestore(),
  FieldValue,
  timestampFromDate: (date) => Timestamp.fromDate(date),
};
exports.renewRecurringRecitation = functions
  .region('us-central1')
  .https.onCall((data, context) => handleRenewRecurringRequest(data, context, recurringDeps));

exports.recoverRecurringRecitationAfterSession = functions
  .runWith({ failurePolicy: true })
  .region('us-central1')
  .firestore.document('sessions/{sessionId}')
  .onUpdate(async (change) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    if (before.status === 'completed' || after.status !== 'completed') return null;
    try {
      await handleRecurringSessionCompletion(after, recurringDeps);
    } catch (error) {
      if (error.code === 'failed-precondition') {
        functions.logger.warn('Weekly appointment renewal could not be recovered:', error.message);
        return null;
      }
      throw error;
    }
    return null;
  });

const {
  handleGetCompetitionStanding,
  handleRewardCompetition,
  handleBackfillCompetitionRanking,
} = require('./competition_ranking');
exports.getCompetitionStanding = functions
  .region('us-central1')
  .https.onCall((data, context) => handleGetCompetitionStanding(data, context, {
    db: admin.firestore(),
    documentIdField: FieldPath.documentId(),
  }));
exports.rewardCompetition = functions
  .region('us-central1')
  .https.onCall((data, context) => handleRewardCompetition(data, context, {
    db: admin.firestore(),
    now: Date.now(),
    timestampNow: () => Timestamp.now(),
    serverTimestamp: () => FieldValue.serverTimestamp(),
  }));
exports.backfillCompetitionRanking = functions
  .region('us-central1')
  .https.onCall((data, context) => handleBackfillCompetitionRanking(data, context, {
    db: admin.firestore(),
    documentIdField: FieldPath.documentId(),
    timestampNow: () => Timestamp.now(),
  }));

/**
 * 1. Triggered when a new recitation request is created.
 * Sends FCM push notifications to all targeted assistants.
 */
exports.sendRecitationRequestPush = functions.firestore
  .document('recitationRequests/{requestId}')
  .onCreate(async (snapshot, context) => {
    const data = snapshot.data();
    if (!data) return null;
    if (typeof data.recurrenceSourceRequestId === 'string' && data.recurrenceSourceRequestId.length > 0) {
      functions.logger.info('Weekly renewal created; skipping new-request push');
      return null;
    }

    const { studentName, assistantUids, targetAssistantUid, segments, totalPages, scheduledAt } = data;
    const recipientUids = targetAssistantUid == null ? assistantUids : [targetAssistantUid];

    if (!Array.isArray(recipientUids) || recipientUids.length === 0) {
      functions.logger.info('No assistantUids found, skipping push');
      return null;
    }

    const isScheduled = !!scheduledAt;
    const title = isScheduled ? 'طلب تسميع مجدول' : 'طلب تسميع فوري';

    const segmentText = totalPages > 0 
      ? `${totalPages} صفحة`
      : (segments && segments.length > 0
          ? segments.map((s) => `الجزء ${s.partId}`).join('، ')
          : 'أجزاء مختارة');

    const body = isScheduled 
        ? `${studentName} يطلب حجز موعد تسميع (${segmentText})`
        : `${studentName} جاهز لتسميع ${segmentText}`;

    const requestId = context.params.requestId;
    for (const assistantUid of new Set(recipientUids)) {
      await deliverInboxAndPush({
        senderUid: data.studentUid,
        senderName: studentName || 'طالب',
        recipientUid: assistantUid,
        title,
        body,
        type: 'directSessionRequest',
        referenceId: requestId,
      }, ['recitation-request', requestId], {
        studentName: studentName || 'طالب',
      });
    }
    return { success: true };
  });

exports.sendUserNotifications = require('./social_quota').sendUserNotifications;
exports.changeAppointment = functions.https.onCall((data, context) =>
  require('./appointment_change').changeAppointment(admin.firestore(), context.auth?.uid, data));
exports.createStudentRequest = require('./social_quota').createStudentRequest;

/**
 * 2. Triggered when a recitation request is accepted (claimed).
 * Sends FCM push notification to the student.
 */
exports.sendRecitationAcceptancePush = functions.firestore
  .document('recitationRequests/{requestId}')
  .onUpdate(async (change, context) => {
    const requestId = context.params.requestId;
    const after = change.after.data();
    const next = recitationAcceptance(requestId, after);
    const previous = recitationAcceptance(requestId, change.before.data());
    if (!next || JSON.stringify(next.event) === JSON.stringify(previous?.event)) return null;

    const assistantName = next.senderName || 'أحد مساعديك';
    await deliverInboxAndPush({
      senderUid: next.senderUid,
      senderName: assistantName,
      recipientUid: after.studentUid,
      title: after.status === 'scheduled_accepted'
        ? 'موعد مؤكد'
        : 'تم قبول طلب التسميع',
      body: after.status === 'scheduled_accepted'
        ? `لقد وافق المساعد ${assistantName} على موعد التسميع المجدول.`
        : `لقد قبِل المساعد ${assistantName} طلبك! هل تود بدء الجلسة الآن؟`,
      type: 'sessionAccepted',
      referenceId: requestId,
    }, next.event);
    return null;
  });

/**
 * 3. Triggered when a new student request (e.g., relationship) is created.
 * Sends FCM push notifications to the targeted user.
 */
exports.sendStudentRequestPush = functions.firestore
  .document('studentRequests/{requestId}')
  .onCreate(async (snapshot, context) => {
    const data = snapshot.data();
    if (!data) return null;

    const { type, status, studentUid, studentName, assistantUid, assistantName, initiatorUid } = data;

    if (type !== 'relationship' || status !== 'pending') return null;

    let targetUid = null;
    let title = '';
    let body = '';

    if (initiatorUid === studentUid) {
      targetUid = assistantUid;
      title = 'طلب إضافة جديد';
      body = `يرغب الطالب ${studentName} في إضافتك كمساعد له.`;
    } else if (initiatorUid === assistantUid) {
      targetUid = studentUid;
      title = 'عرض مساعدة جديد';
      body = `عرض المساعد ${assistantName} مساعدتك في التسميع.`;
    }

    if (targetUid) {
      await deliverInboxAndPush({
        senderUid: initiatorUid,
        senderName: (initiatorUid === studentUid ? studentName : assistantName) || 'مستخدم',
        recipientUid: targetUid,
        title,
        body,
        type: 'relationshipRequest',
        referenceId: context.params.requestId,
      }, ['relationship-request', context.params.requestId]);
    }
    return null;
  });

/**
 * 4. Triggered when a student request (relationship) is accepted.
 * Sends FCM push notification back to the initiator.
 */
exports.sendStudentRequestAcceptancePush = functions.firestore
  .document('studentRequests/{requestId}')
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();

    // Check if status changed to accepted or completed
    if (before.status === 'pending' && (after.status === 'accepted' || after.status === 'completed')) {
      const { type, studentUid, studentName, assistantUid, assistantName, initiatorUid } = after;

      if (type !== 'relationship') return null;

      let targetUid = null;
      let title = 'تم قبول الطلب';
      let body = '';

      // If the student initiated, the assistant accepted, so notify the student
      if (initiatorUid === studentUid) {
        targetUid = studentUid;
        body = `وافق ${assistantName} على طلب الإضافة، هو الآن ضمن مساعديك.`;
      } 
      // If the assistant initiated, the student accepted, so notify the assistant
      else if (initiatorUid === assistantUid) {
        targetUid = assistantUid;
        body = `وافق ${studentName} على عرض المساعدة، أنت الآن ضمن مساعديه.`;
      }

      if (targetUid) {
        const acceptedByAssistant = initiatorUid === studentUid;
        await deliverInboxAndPush({
          recipientUid: targetUid,
          senderUid: acceptedByAssistant ? assistantUid : studentUid,
          senderName: (acceptedByAssistant ? assistantName : studentName) || 'مستخدم',
          title,
          body,
          type: 'relationshipAccepted',
          referenceId: context.params.requestId,
        }, ['relationship-accepted', context.params.requestId]);
      }
    }
    return null;
  });

/**
 * 5. Triggered when any new notification document is created in notifications/{notificationId}.
 * Dispatches an FCM push notification directly to the recipient's devices/browser.
 */
exports.sendNotificationPush = functions.firestore
  .document('notifications/{notificationId}')
  .onCreate(async (snapshot, context) => {
    const data = snapshot.data();
    if (!data) return null;

    const recipientUid = data.recipientUid;
    const title = data.title;
    const body = data.body || '';

    if (!recipientUid || !title) return null;

    // Strictly isolate to competition session requests to avoid duplicate pushes for flows handled by dedicated functions
    if (data.type !== 'competitionSessionRequest') return null;

    if (!isNotificationPair(data.senderUid, recipientUid)) return null;

    await sendPushToUser(recipientUid, title, body, {
      type: data.type || 'system',
      referenceId: data.referenceId || '',
      notificationId: context.params.notificationId,
      click_action: 'FLUTTER_NOTIFICATION_CLICK',
    });
    return { success: true };
  });

async function deliverInboxAndPush(notification, event, pushFields = {}) {
  const db = admin.firestore();
  const { senderUid, recipientUid, title, body, type, referenceId } = notification;
  if (!isNotificationPair(senderUid, recipientUid)) return;
  await recordInboxEvent(db, notification, event, () => FieldValue.serverTimestamp());
  await sendPushToUser(recipientUid, title, body, { type, referenceId, ...pushFields });
}

// Helper function to send push to a specific user
async function sendPushToUser(userUid, title, body, dataPayload) {
  try {
    const response = await deliverPush(admin.firestore(), admin.messaging(), userUid, {
      data: {
        ...dataPayload,
        title,
        body,
        click_action: 'FLUTTER_NOTIFICATION_CLICK',
      },
      android: {
        notification: {
          title,
          body,
          sound: 'default',
          channel_id: 'recitation_requests',
          priority: 'high',
          click_action: 'FLUTTER_NOTIFICATION_CLICK',
        },
      },
      apns: {
        payload: {
          aps: {
            alert: { title, body },
            sound: 'default',
            badge: 1,
            'mutable-content': 1,
          },
        },
      },
      webpush: {
        fcmOptions: { link: '/' },
      },
    });
    if (!response) return;
    functions.logger.info(`Push sent to ${userUid}: ${response.successCount} succeeded.`);
  } catch {
    functions.logger.error(`Push failed for ${userUid}`);
  }
}

/**
 * 4. Scheduled Function: Check for expired pending requests every minute.
 * If a request expires (student didn't reply to assistant's acceptance within 5 mins),
 * increment the missedRequestsCount for the student and return the request to open/queue.
 */
let expiryAgeCursor;

exports.manageExpiredRequests = functions.pubsub.schedule('every 1 minutes').onRun(async (context) => {
  const db = admin.firestore();
  const now = Timestamp.now();
  const { runExpirySweep } = require('./recitation_expiry');
  const pushExpiryNotice = ({ recipientUid, title, body, type }) =>
    sendPushToUser(recipientUid, title, body, { type });
  const expiryAgeRef = db.collection('systemJobs').doc('recitationExpiry');
  const expiryDeps = {
    fromMillis: (millis) => Timestamp.fromMillis(millis),
    serverTimestamp: () => FieldValue.serverTimestamp(),
    pushNotice: pushExpiryNotice,
    logger: functions.logger,
    documentIdField: FieldPath.documentId(),
    pageSize: 200,
    maxPages: 5,
    nowMs: Date.now,
    deadlineMs: Date.now() + 40000,
    cursorStore: {
      async load() {
        if (expiryAgeCursor === undefined) {
          const snap = await expiryAgeRef.get();
          expiryAgeCursor = snap.exists ? (snap.data().ageCursor ?? null) : null;
        }
        return expiryAgeCursor;
      },
      async save(cursor) {
        const previous = expiryAgeCursor === undefined ? null : expiryAgeCursor;
        if (cursor === null && previous === null) return;
        if (cursor && previous && cursor.docId === previous.docId &&
            cursor.createdAt && previous.createdAt && cursor.createdAt.isEqual(previous.createdAt)) return;
        // Advance the cache only after the durable write succeeds.
        await expiryAgeRef.set({ ageCursor: cursor, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
        expiryAgeCursor = cursor;
      },
    },
  };

  try {
    const { pending, age, availability } = await runExpirySweep(db, now, expiryDeps);
    functions.logger.info(`Processed ${pending} expired pending requests, ${age} 24h+ requests, and ${availability} availableUntil requests.`);
  } catch (error) {
    functions.logger.error('Error in manageExpiredRequests:', error);
  }
});

const { syncPublicProfile, backfillPublicProfiles } = require('./public_profiles');
const {checkProfileUsername, saveAccountProfile} = require('./account_profiles');
exports.checkProfileUsername = checkProfileUsername;
exports.saveAccountProfile = saveAccountProfile;
exports.syncPublicProfile = syncPublicProfile;
exports.backfillPublicProfiles = backfillPublicProfiles;
