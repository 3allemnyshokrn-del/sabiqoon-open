'use strict';

const {createHash} = require('node:crypto');
const {HttpsError, onCall} = require('firebase-functions/v2/https');
const admin = require('./firebase_admin_compat');
const {createTokenBucketLimiter} = require('./rate_limit');

const REASONS = new Set(['harassment', 'personal_information', 'spam', 'other']);
const INPUT_FIELDS = new Set(['sessionId', 'competitionId', 'messageId', 'reason']);

function validDocumentId(id) {
  return typeof id === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(id) && !/^__.*__$/.test(id);
}

function validAuthenticatedUid(uid) {
  return typeof uid === 'string' && uid.trim().length > 0 && uid.length <= 128 && !uid.includes('/');
}

function chatReferences(db, data) {
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      Object.keys(data).some((field) => !INPUT_FIELDS.has(field)) ||
      !validDocumentId(data.sessionId) || !validDocumentId(data.messageId) ||
      !REASONS.has(data.reason)) {
    throw new HttpsError('invalid-argument', 'Valid session, message, and reason are required.');
  }
  if (!Object.hasOwn(data, 'competitionId')) {
    return {session: db.collection('sessions').doc(data.sessionId), roles: ['studentUid', 'assistantUid']};
  }
  if (!validDocumentId(data.competitionId)) {
    throw new HttpsError('invalid-argument', 'Invalid competition identifier.');
  }
  return {
    session: db.collection('competitions').doc(data.competitionId).collection('sessions').doc(data.sessionId),
    roles: ['studentId', 'verifierId'],
  };
}

function cannotReport() {
  return new HttpsError('permission-denied', 'This message cannot be reported.');
}

async function handleReportSessionChatMessage(request, {db, now = Date.now, serverTimestamp}) {
  const uid = request.auth?.uid;
  if (!validAuthenticatedUid(uid)) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  const {session, roles} = chatReferences(db, request.data);
  const competitionId = request.data.competitionId;
  const message = session.collection('messages').doc(request.data.messageId);
  const reportId = createHash('sha256').update(JSON.stringify([uid, message.path])).digest('hex');
  const report = db.collection('sessionChatReports').doc(reportId);
  const agreement = db.collection('users').doc(uid).collection('agreements').doc('sessionChat');

  return db.runTransaction(async (transaction) => {
    const [sessionSnapshot, agreementSnapshot] = await Promise.all([
      transaction.get(session), transaction.get(agreement),
    ]);
    const sessionData = sessionSnapshot.data();
    if (!sessionSnapshot.exists) throw cannotReport();
    const participant = roles.some((role) => sessionData[role] === uid);
    if (!participant) {
      const extraReads = [];
      let competitionRef;
      let userRef;
      if (competitionId) {
        competitionRef = db.collection('competitions').doc(competitionId);
        extraReads.push(transaction.get(competitionRef));
      }
      if (request.auth?.token?.admin === true) {
        userRef = db.collection('users').doc(uid);
        extraReads.push(transaction.get(userRef));
      }
      const extraSnapshots = await Promise.all(extraReads);
      let index = 0;
      const competitionSnapshot = competitionId ? extraSnapshots[index++] : null;
      const userSnapshot = userRef ? extraSnapshots[index] : null;
      const isCreator = competitionSnapshot?.data()?.creatorId === uid;
      const isAdmin = request.auth?.token?.admin === true && userSnapshot?.data()?.role === 'admin';
      if (!isCreator && !isAdmin) throw cannotReport();
    }
    const checkedAt = now();
    // Any account that accepted the current chat terms may report in its chats.
    if (agreementSnapshot.data()?.version !== 1) {
      throw cannotReport();
    }

    const [messageSnapshot, reportSnapshot] = await Promise.all([
      transaction.get(message), transaction.get(report),
    ]);
    const senderUid = messageSnapshot.data()?.senderUid;
    if (!validAuthenticatedUid(senderUid) || senderUid === uid) {
      throw cannotReport();
    }
    if (reportSnapshot.exists) return {status: 'received'};

    // Run the existing token bucket against this transaction so a failed
    // report cannot consume quota and concurrent retries only count once.
    const limiter = createTokenBucketLimiter({
      db: {
        collection: (name) => db.collection(name),
        runTransaction: (consume) => consume(transaction),
      },
      scope: 'session_chat_report',
      capacity: 8,
      refillIntervalMs: 15 * 60 * 1000,
      now: () => checkedAt,
    });
    const quota = await limiter(uid);
    if (!quota.allowed) {
      throw new HttpsError('resource-exhausted', 'Too many reports. Try again later.', {
        retryAfterSeconds: quota.retryAfterSeconds,
      });
    }

    transaction.create(report, {
      reporterUid: uid,
      senderUid,
      messagePath: message.path,
      reason: request.data.reason,
      status: 'received',
      reportedAt: serverTimestamp(),
    });
    return {status: 'received'};
  });
}

const reportSessionChatMessage = onCall({region: 'us-central1', enforceAppCheck: true}, (request) =>
  handleReportSessionChatMessage(request, {
    db: admin.firestore(),
    serverTimestamp: admin.firestore.FieldValue.serverTimestamp,
  }));

module.exports = {handleReportSessionChatMessage, reportSessionChatMessage};
