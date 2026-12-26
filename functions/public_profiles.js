'use strict';

const functions = require('firebase-functions/v1');
const admin = require('./firebase_admin_compat');
const { FieldPath, FieldValue } = require('firebase-admin/firestore');
const {deletionFenceRef} = require('./account_deletion_fence');
const { HttpsError } = functions.https;
const PROJECTION_BATCH_SIZE = 25;

function buildPublicProfile(uid, userData) {
  const source = userData && typeof userData === 'object' ? userData : {};
  return {
    uid,
    fullName: typeof source.fullName === 'string' ? source.fullName : '',
    nameWords: typeof source.fullName === 'string'
      ? [...new Set(source.fullName.slice(0, 256).toLowerCase().split(/\s+/).filter(Boolean))].slice(0, 16)
      : [],
    username: typeof source.username === 'string' ? source.username.toLowerCase() : '',
    profilePictureUrl: typeof source.profilePictureUrl === 'string'
      ? source.profilePictureUrl
      : null,
    isPublicAssistant: source.isPublicAssistant === true,
    gender: typeof source.gender === 'string' ? source.gender : '',
    badgesCount: Number.isInteger(source.badgesCount) && source.badgesCount >= 0
      ? source.badgesCount
      : 0,
    quranicCv: source.isPublicAssistant === true && typeof source.quranicCv === 'string'
      ? source.quranicCv
      : '',
  };
}

async function projectCurrentProfiles(uids, {db, serverTimestamp}) {
  await db.runTransaction(async (transaction) => {
    // Backfill and event delivery can outlive the profile snapshots they got
    // initially. Re-read the current source and fence before any writes.
    const sources = uids.map((uid) => db.collection('users').doc(uid));
    const fences = uids.map((uid) => deletionFenceRef(db, uid));
    const snapshots = await transaction.getAll(...sources, ...fences);
    for (const [index, uid] of uids.entries()) {
      const profileRef = db.collection('publicProfiles').doc(uid);
      if (!snapshots[index].exists || snapshots[index + uids.length].exists) {
        transaction.delete(profileRef);
      } else {
        transaction.set(profileRef, {
          ...buildPublicProfile(uid, snapshots[index].data()),
          updatedAt: serverTimestamp(),
        });
      }
    }
  });
}

async function handleSyncPublicProfile(uid, deps) {
  await projectCurrentProfiles([uid], deps);
}

function invalidBackfillInput() {
  throw new HttpsError('invalid-argument', 'Invalid public profile backfill input.');
}

async function handleBackfillPublicProfiles(data, context, deps) {
  const uid = context?.auth?.uid;
  if (!uid) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }

  if (context.auth.token?.admin !== true) {
    throw new HttpsError('permission-denied', 'Admin access is required.');
  }
  const callerSnapshot = await deps.db.collection('users').doc(uid).get();
  if (!callerSnapshot.exists || callerSnapshot.data()?.role !== 'admin') {
    throw new HttpsError('permission-denied', 'Admin access is required.');
  }

  const input = data == null ? {} : data;
  if (typeof input !== 'object' || Array.isArray(input)) invalidBackfillInput();

  const limit = input.limit === undefined ? 200 : input.limit;
  const startAfterUid = input.startAfterUid === undefined ? null : input.startAfterUid;
  if (!Number.isSafeInteger(limit) || limit < 1 || limit > 500 ||
      (startAfterUid !== null && typeof startAfterUid !== 'string')) {
    invalidBackfillInput();
  }

  let query = deps.db.collection('users').orderBy(deps.documentIdField);
  if (startAfterUid !== null) query = query.startAfter(startAfterUid);
  const snapshot = await query.limit(limit + 1).get();
  const page = snapshot.docs.slice(0, limit);
  const hasMore = snapshot.docs.length > limit;

  for (let index = 0; index < page.length; index += PROJECTION_BATCH_SIZE) {
    const uids = page.slice(index, index + PROJECTION_BATCH_SIZE).map((doc) => doc.id);
    await projectCurrentProfiles(uids, deps);
  }

  return {
    processed: page.length,
    nextStartAfterUid: page.length > 0 ? page[page.length - 1].id : startAfterUid,
    done: !hasMore,
  };
}

const syncPublicProfile = functions.firestore
  .document('users/{uid}')
  .onWrite((_change, context) => handleSyncPublicProfile(
    context.params.uid,
    {
      db: admin.firestore(),
      serverTimestamp: () => FieldValue.serverTimestamp(),
    },
  ));

const backfillPublicProfiles = functions
  .region('us-central1')
  .https.onCall((data, context) => handleBackfillPublicProfiles(data, context, {
    db: admin.firestore(),
    documentIdField: FieldPath.documentId(),
    serverTimestamp: () => FieldValue.serverTimestamp(),
  }));

module.exports = {
  buildPublicProfile,
  handleSyncPublicProfile,
  handleBackfillPublicProfiles,
  syncPublicProfile,
  backfillPublicProfiles,
};
