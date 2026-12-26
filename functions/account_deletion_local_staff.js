'use strict';

const {randomUUID} = require('node:crypto');
const {deleteApp, initializeApp} = require('firebase-admin/app');
const admin = require('./firebase_admin_compat');
const {deletionRequestRef} = require('./account_deletion');
const {deletionFenceRef, avatarUploadAdmissions} = require('./account_deletion_fence');
const {advancePrivateAccountCleanup} = require('./account_deletion_private_cleanup');
const {advanceOrdinarySessionRedaction} = require('./account_deletion_shared_sessions');

const PROJECT = 'demo-alsheikh-hifz';
const FIRESTORE_HOST = '127.0.0.1:18081';
const AUTH_HOST = '127.0.0.1:19099';
const STORAGE_HOST = '127.0.0.1:19199';
const LEASE_MS = 5 * 60 * 1000;
// uploadProfilePicture has a 60s timeout. Compare Firestore times, never the staff clock.
const ABANDONED_UPLOAD_MS = 5 * 60 * 1000;
const BLOCKERS = Object.freeze([
  'competition-locator-and-writes', 'requests-and-shared-notifications',
  'feedback-appeals-and-administrative-records', 'retention-and-write-fences',
]);

function assertLocalEmulators() {
  if (process.env.GCLOUD_PROJECT !== PROJECT ||
      process.env.FIRESTORE_EMULATOR_HOST !== FIRESTORE_HOST ||
      process.env.FIREBASE_AUTH_EMULATOR_HOST !== AUTH_HOST ||
      process.env.FIREBASE_STORAGE_EMULATOR_HOST !== STORAGE_HOST ||
      (process.env.STORAGE_EMULATOR_HOST && process.env.STORAGE_EMULATOR_HOST !== `http://${STORAGE_HOST}`)) {
    throw new Error('This tool requires all three local demo emulators.');
  }
}

function assertSyntheticUid(uid) {
  if (typeof uid !== 'string' || !/^account-deletion-fixture-[a-f0-9-]{36}$/.test(uid)) {
    throw new Error('A synthetic account-deletion fixture is required.');
  }
}

async function reconcileFencedAvatar(bucket, uid, upload) {
  const {admittedAt, path, state} = upload.data();
  const age = upload.readTime.toMillis() - admittedAt?.toMillis?.();
  if (!Number.isFinite(age) || age <= ABANDONED_UPLOAD_MS ||
      !['saving', 'discarding'].includes(state) ||
      !['jpg', 'png', 'gif', 'webp'].some(ext => path === `users/avatars/${uid}/${upload.id}.${ext}`)) return;

  // DELETE checks for absence too. Keep the admission if a late save reappears.
  const file = bucket.file(path);
  await file.delete({ignoreNotFound: true});
  if ((await file.exists())[0]) return;
  try {
    await upload.ref.delete({lastUpdateTime: upload.updateTime});
  } catch (error) {
    // NOT_FOUND or FAILED_PRECONDITION: another worker removed or changed it.
    if (error.code !== 5 && error.code !== 9) throw error;
  }
}

async function claimCheckpoint(db, requestRef, uid, owner) {
  return db.runTransaction(async (transaction) => {
    const data = (await transaction.get(requestRef)).data();
    if (data?.uid !== uid || data.status !== 'pending') {
      throw new Error('A pending deletion request for this account is required.');
    }
    const progress = data.staffCleanup ?? {stage: 'ordinarySessions'};
    if (progress.lease?.until > Date.now()) throw new Error('Another staff invocation holds the lease.');
    const fenceRef = deletionFenceRef(db, uid);
    const [fence, uploads] = await Promise.all([
      transaction.get(fenceRef), transaction.get(avatarUploadAdmissions(db, uid).limit(1)),
    ]);
    if (!fence.exists) {
      transaction.create(fenceRef, {createdAt: admin.firestore.FieldValue.serverTimestamp()});
      transaction.delete(db.collection('publicProfiles').doc(uid));
    }
    if (!uploads.empty) return {...progress, waitingFor: 'avatar-upload', upload: uploads.docs[0]};
    if (progress.stage === 'blocked') return progress;
    const lease = {owner, until: Date.now() + LEASE_MS};
    transaction.update(requestRef, {staffCleanup: {...progress, lease}});
    return {...progress, lease};
  });
}

async function saveCheckpoint(db, requestRef, uid, owner, progress) {
  await db.runTransaction(async (transaction) => {
    const data = (await transaction.get(requestRef)).data();
    if (data?.uid !== uid || data.status !== 'pending' || data.staffCleanup?.lease?.owner !== owner) {
      throw new Error('Lost the deletion checkpoint lease.');
    }
    transaction.update(requestRef, {staffCleanup: progress});
  });
}

async function advanceStage(deps, uid, {stage, checkpoint}) {
  if (stage === 'ordinarySessions') {
    const next = await advanceOrdinarySessionRedaction(deps.db, uid, checkpoint);
    if (next.stage === 'ordinarySessionsComplete') return {stage: 'privateData'};
    return {stage, checkpoint: next};
  }
  if (stage === 'privateData') {
    const next = await advancePrivateAccountCleanup(deps, uid, checkpoint);
    if (next.stage === 'privateCleanupComplete') return {stage: 'blocked', blockers: BLOCKERS};
    return {stage, checkpoint: next};
  }
  throw new Error('Unknown staff deletion stage.');
}

// Run only on explicitly tagged, disabled fixtures in the local demo project.
// This rehearsal has no Auth mutation or completion transition. A disabled
// fixture is test isolation, not proof of a production server/client write fence.
async function openLocalStaffDeletion() {
  assertLocalEmulators();
  const {credentials} = require('@grpc/grpc-js');
  const {v1} = require('@google-cloud/firestore');
  const app = initializeApp({projectId: PROJECT, storageBucket: `${PROJECT}.appspot.com`}, randomUUID());
  const db = admin.firestore(app);
  const auth = admin.auth(app);
  const bucket = admin.storage(app).bucket();
  const client = new v1.FirestoreClient({
    projectId: PROJECT, servicePath: '127.0.0.1', port: 18081,
    sslCreds: credentials.createInsecure(),
  });
  const headers = {Authorization: 'Bearer owner'};
  const deps = {
    db, bucket, databasePath: `projects/${PROJECT}/databases/(default)`,
    arrayRemove: admin.firestore.FieldValue.arrayRemove,
    documentApi: {
      listCollectionIds: (request, options) => client.listCollectionIds(request, {...options, otherArgs: {headers}}),
      listDocuments: (request, options) => client.listDocuments(request, {...options, otherArgs: {headers}}),
    },
  };

  return {
    async advance(uid) {
      assertLocalEmulators();
      assertSyntheticUid(uid);
      const user = await auth.getUser(uid);
      if (user.disabled !== true || user.customClaims?.accountDeletionFixture !== true) {
        throw new Error('Only a disabled and explicitly tagged Auth fixture can be rehearsed.');
      }

      const requestRef = deletionRequestRef(db, uid);
      const owner = randomUUID();
      const progress = await claimCheckpoint(db, requestRef, uid, owner);
      if (progress.upload) {
        // The fence committed. Re-query on the next advance before leasing any work.
        await reconcileFencedAvatar(bucket, uid, progress.upload);
        return {status: 'pending', stage: progress.stage, waitingFor: progress.waitingFor};
      }
      if (progress.stage === 'blocked') return {status: 'pending', stage: 'blocked', blockers: BLOCKERS};
      const {lease, ...previous} = progress;
      let next;
      try {
        next = await advanceStage(deps, uid, previous);
      } catch (error) {
        await saveCheckpoint(db, requestRef, uid, owner, previous);
        throw error;
      }
      await saveCheckpoint(db, requestRef, uid, owner, next);
      return {status: 'pending', ...next};
    },
    async close() {
      await Promise.all([client.close(), db.terminate()]);
      await deleteApp(app);
    },
  };
}

if (require.main === module) {
  (async () => {
    const rehearsal = await openLocalStaffDeletion();
    try {
      process.stdout.write(`${JSON.stringify(await rehearsal.advance(process.argv[2]))}\n`);
    } finally {
      await rehearsal.close();
    }
  })().catch((error) => {
    process.stderr.write(`${error.message}\n`);
    process.exitCode = 1;
  });
}

module.exports = {openLocalStaffDeletion, reconcileFencedAvatar};
