'use strict';

const admin = require('./firebase_admin_compat');
const {onCall} = require('firebase-functions/v2/https');
const {createTokenBucketLimiter} = require('./rate_limit');
const {createUserUploadHandlers} = require('./user_upload_handlers');

if (!admin.apps.length) admin.initializeApp();

const db = admin.firestore();
const bucket = admin.storage().bucket('your-firebase-project.firebasestorage.app');
const limitProfile = createTokenBucketLimiter({
  db,
  scope: 'avatar',
  capacity: 6,
  refillIntervalMs: 10 * 60 * 1000,
});
const limitFeedback = createTokenBucketLimiter({
  db,
  scope: 'feedback',
  capacity: 5,
  refillIntervalMs: 12 * 60 * 1000,
});
const handlers = createUserUploadHandlers({
  db,
  bucket,
  limitProfile,
  limitFeedback,
  serverTimestamp: () => admin.firestore.FieldValue.serverTimestamp(),
});

exports.uploadProfilePicture = onCall(
  {enforceAppCheck: true, timeoutSeconds: 60, memory: '256MiB'},
  handlers.uploadProfilePicture,
);

exports.submitFeedback = onCall(
  {enforceAppCheck: true, timeoutSeconds: 60, memory: '256MiB'},
  handlers.submitFeedback,
);
