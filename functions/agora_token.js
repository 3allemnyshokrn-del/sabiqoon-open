'use strict';

const functions = require('firebase-functions/v1');
const admin = require('./firebase_admin_compat');
const { HttpsError } = functions.https;
const { RtcRole, RtcTokenBuilder } = require('agora-token');

const TOKEN_LIFETIME_SECONDS = 3600;

function invalidArgument() {
  throw new HttpsError('invalid-argument', 'Invalid Agora token request.');
}

function validateRequest(data, context) {
  if (!context?.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      typeof data.sessionId !== 'string' || data.sessionId.length < 1 ||
      data.sessionId.length > 128 || data.sessionId.includes('/') ||
      !Number.isSafeInteger(data.uid) || data.uid < 0 || data.uid > 4294967295) {
    invalidArgument();
  }
  return context.auth.uid;
}

async function handleCreateAgoraRtcToken(data, context, deps) {
  const actorUid = validateRequest(data, context);
  const sessionSnapshot = await deps.db.collection('sessions').doc(data.sessionId).get();
  if (!sessionSnapshot.exists) {
    throw new HttpsError('not-found', 'Session does not exist.');
  }

  const session = sessionSnapshot.data() || {};
  if (actorUid !== session.studentUid && actorUid !== session.assistantUid) {
    throw new HttpsError('permission-denied', 'Caller is not a session participant.');
  }

  const settingsSnapshot = await deps.db.collection('settings').doc('general').get();
  const settings = settingsSnapshot.exists ? settingsSnapshot.data() || {} : {};
  const appId = settings.agoraAppId;
  const appCertificate = deps.appCertificate;
  if (typeof appId !== 'string' || appId.trim().length === 0 ||
      typeof appCertificate !== 'string' || appCertificate.trim().length === 0) {
    throw new HttpsError('failed-precondition', 'Agora is not configured');
  }

  const channelName = data.sessionId.replace(/[^a-zA-Z0-9]/g, '');
  const token = RtcTokenBuilder.buildTokenWithUid(
    appId,
    appCertificate,
    channelName,
    data.uid,
    RtcRole.PUBLISHER,
    TOKEN_LIFETIME_SECONDS,
    TOKEN_LIFETIME_SECONDS,
  );

  return {
    appId,
    channelName,
    uid: data.uid,
    token,
    expiresAt: deps.now() + TOKEN_LIFETIME_SECONDS,
  };
}

const createAgoraRtcToken = functions
  .runWith({ secrets: ['AGORA_APP_CERTIFICATE'] })
  .region('us-central1')
  .https.onCall((data, context) => handleCreateAgoraRtcToken(data, context, {
    db: admin.firestore(),
    appCertificate: process.env.AGORA_APP_CERTIFICATE,
    now: () => Math.floor(Date.now() / 1000),
  }));

module.exports = { handleCreateAgoraRtcToken, createAgoraRtcToken };
