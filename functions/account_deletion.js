'use strict';

const {createHash, randomUUID} = require('node:crypto');
const {HttpsError, onCall} = require('firebase-functions/v2/https');
const admin = require('./firebase_admin_compat');

const REQUEST_COLLECTION = 'accountDeletionRequests';
const RECENT_SIGN_IN_SECONDS = 5 * 60;
const ALLOWED_CLOCK_SKEW_SECONDS = 30;

function deletionRequestRef(db, uid) {
  const key = createHash('sha256').update(uid).digest('hex');
  return db.collection(REQUEST_COLLECTION).doc(key);
}

const {Timestamp} = admin.firestore;
const GRACE_SECONDS = 30 * 86400;

function deadline(start) {
  return new Timestamp(start.seconds + GRACE_SECONDS, start.nanoseconds);
}

function publicStatus(row) {
  return {
    status: row.status, requestId: row.requestId,
    requestedAt: row.requestedAt.toMillis(), deleteAfter: row.deleteAfter.toMillis(),
  };
}

async function handleDeletion(action, request, deps) {
  const uid = request.auth?.uid;
  if (typeof uid !== 'string' || !uid) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  const data = request.data ?? {};
  const size = Object.keys(data).length;
  if (typeof data !== 'object' || Array.isArray(data) ||
      (action === 'status' ? size !== 0 : size !== 1) ||
      (action === 'request' && data.confirm !== true) ||
      (action === 'cancel' && (typeof data.requestId !== 'string' || !data.requestId.trim()))) {
    throw new HttpsError('invalid-argument', 'Invalid account deletion parameters.');
  }

  const requestTime = action === 'request' ? Timestamp.fromMillis(deps.now()) : null;
  if (action === 'request') {
    const signedIn = request.auth.token?.auth_time;
    if (!Number.isSafeInteger(signedIn) || signedIn <= 0 ||
        signedIn < requestTime.seconds - RECENT_SIGN_IN_SECONDS ||
        signedIn > requestTime.seconds + ALLOWED_CLOCK_SKEW_SECONDS) {
      throw new HttpsError('failed-precondition', 'A recent sign-in is required.', {
        reason: 'RECENT_SIGN_IN_REQUIRED',
      });
    }
  }
  const ref = deletionRequestRef(deps.db, uid);
  return deps.db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    const row = snapshot.data();
    if (!row && action === 'status') return {status: 'none'};
    const user = await deps.getUser(uid).catch((error) => {
      if (error.code !== 'auth/user-not-found') throw error;
      return null;
    });
    // A concurrent submit may have committed after this invocation began.
    const now = row || !requestTime ? Timestamp.fromMillis(deps.now()) : requestTime;
    const creationTime = user?.metadata?.creationTime;
    const created = typeof creationTime === 'string' ? Date.parse(creationTime) : NaN;
    const validUser = user?.uid === uid && created > 0 && created <= now.toMillis();

    function quarantine() {
      if (row && ['pending', 'cancelled'].includes(row.status)) {
        tx.update(ref, {status: 'blocked', reason: 'INVALID_IDENTITY_OR_DATES',
          resumeStage: row.status});
        console.error('Account deletion quarantined', ref.id ?? ref);
      }
      return {status: 'blocked'};
    }

    if (!validUser) return quarantine();
    if (row) {
      if (!['pending', 'cancelled', 'processing', 'finalizing', 'completed'].includes(row.status)) {
        return {status: 'blocked'};
      }
      const start = row.requestedAt;
      if (row.uid !== uid || !(start instanceof Timestamp) ||
          start.toMillis() < created || start.toMillis() > now.toMillis()) {
        return quarantine();
      }
      const legacy = row.status === 'pending' &&
        Object.keys(row).every((key) => ['uid', 'status', 'requestedAt'].includes(key));
      if (legacy) {
        // Auth creationTime is second-resolution. Same-second ordering is ambiguous.
        if (start.seconds <= Math.floor(created / 1000)) return quarantine();
        const fields = {requestId: randomUUID(), authCreatedAt: Timestamp.fromMillis(created),
          deleteAfter: deadline(start)};
        tx.update(ref, fields);
        Object.assign(row, fields);
      } else if (!(row.authCreatedAt instanceof Timestamp) ||
          !row.authCreatedAt.isEqual(Timestamp.fromMillis(created)) ||
          !(row.deleteAfter instanceof Timestamp) || !row.deleteAfter.isEqual(deadline(start)) ||
          typeof row.requestId !== 'string' || !row.requestId.trim()) {
        return quarantine();
      }
    }

    if (action === 'request') {
      if (!row || row.status === 'cancelled') {
        tx.set(ref, {uid, status: 'pending', requestId: randomUUID(),
          authCreatedAt: Timestamp.fromMillis(created), requestedAt: now, deleteAfter: deadline(now)});
      } else if (row.status !== 'pending') {
        return {status: row.status};
      }
      return {status: 'pending'};
    }
    if (action === 'cancel') {
      if (!row || row.requestId !== data.requestId) {
        // Return after the transaction so legacy normalization is committed.
        return {status: 'stale'};
      }
      if (row.status === 'pending' && now.toMillis() < row.deleteAfter.toMillis()) {
        tx.update(ref, {status: 'cancelled'});
        row.status = 'cancelled';
      }
    }
    return publicStatus(row);
  });
}

const handleRequestAccountDeletion = (request, deps) => handleDeletion('request', request, deps);
const handleGetAccountDeletionStatus = (request, deps) => handleDeletion('status', request, deps);
const handleCancelAccountDeletion = (request, deps) => handleDeletion('cancel', request, deps);

// Same local-only App Check exemption as account_profiles.js.
const localDemo = process.env.FUNCTIONS_EMULATOR === 'true' &&
  process.env.GCLOUD_PROJECT === 'demo-alsheikh-hifz' &&
  process.env.FIRESTORE_EMULATOR_HOST === '127.0.0.1:18081';

function callable(handler) {
  return onCall({region: 'us-central1', enforceAppCheck: !localDemo}, (request) =>
    handler(request, {db: admin.firestore(), now: Date.now, getUser: (uid) => admin.auth().getUser(uid)}));
}

module.exports = {
  deletionRequestRef,
  handleRequestAccountDeletion,
  handleGetAccountDeletionStatus,
  handleCancelAccountDeletion,
  requestAccountDeletion: callable(handleRequestAccountDeletion),
  getAccountDeletionStatus: callable(handleGetAccountDeletionStatus),
  cancelAccountDeletion: callable(handleCancelAccountDeletion),
};
