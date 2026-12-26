'use strict';

const {randomUUID} = require('node:crypto');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {FieldPath, Timestamp, FieldValue} = require('firebase-admin/firestore');
const admin = require('./firebase_admin_compat');
const {deletionRequestRef, handleGetAccountDeletionStatus} = require('./account_deletion');
const {deletionFenceRef, avatarUploadAdmissions} = require('./account_deletion_fence');
const {advancePrivateAccountCleanup} = require('./account_deletion_private_cleanup');
const {advanceOrdinarySessionRedaction} = require('./account_deletion_shared_sessions');
const {advanceShared, advanceCompetitions} = require('./account_deletion_sweep');

const MINUTE = 60000;
const stamp = Timestamp.fromMillis;
const START = {stage: 'shared'};
const LEASE = 10 * MINUTE; // Longer than the function timeout, even on a hung RPC.

function permitted(env) {
  if (!['dry-run', 'live'].includes(env.ACCOUNT_DELETION_MODE)) return false;
  if (env.FUNCTIONS_EMULATOR === 'true') {
    return env.GCLOUD_PROJECT === 'demo-alsheikh-hifz' && env.FIRESTORE_EMULATOR_HOST === '127.0.0.1:18081';
  }
  return env.GCLOUD_PROJECT === 'your-firebase-project' && !env.FIRESTORE_EMULATOR_HOST &&
    !env.FIREBASE_AUTH_EMULATOR_HOST && !env.FIREBASE_STORAGE_EMULATOR_HOST;
}

function validRow(db, ref, row, now) {
  const {uid, requestedAt, authCreatedAt, deleteAfter} = row;
  return typeof uid === 'string' && uid && uid.length <= 128 && !uid.includes('/') &&
    !['.', '..'].includes(uid) && !/^__.*__$/.test(uid) &&
    ref.id === deletionRequestRef(db, uid).id && typeof row.requestId === 'string' &&
    row.requestId.trim() && requestedAt instanceof Timestamp && authCreatedAt instanceof Timestamp &&
    authCreatedAt.toMillis() > 0 && requestedAt.toMillis() >= authCreatedAt.toMillis() &&
    deleteAfter instanceof Timestamp && deleteAfter.toMillis() <= now &&
    deleteAfter.isEqual(new Timestamp(requestedAt.seconds + 30 * 86400, requestedAt.nanoseconds));
}

async function identity(auth, row) {
  try {
    const user = await auth.getUser(row.uid);
    if (user.uid !== row.uid || Date.parse(user.metadata.creationTime) !== row.authCreatedAt.toMillis()) {
      throw new Error('identity');
    }
    return user;
  } catch (error) {
    if (error.code === 'auth/user-not-found' && row.status === 'finalizing') return null;
    throw error;
  }
}

function failure(row, now) {
  const failures = (row.failures || 0) + 1;
  const patch = {failures, lease: null, nextRunAt: stamp(now + MINUTE * 2 ** failures)};
  if (failures >= 5) {
    Object.assign(patch, {status: 'blocked', reason: 'DELETION_STEP_FAILED',
      resumeStage: row.checkpoint?.inner?.stage || row.checkpoint?.key || row.checkpoint?.stage || row.status});
    console.error('Account deletion blocked', patch.resumeStage);
  }
  return patch;
}

async function claim({db, auth, now}, ref) {
  return db.runTransaction(async tx => {
    const row = (await tx.get(ref)).data();
    const time = now();
    if (!row || !['pending', 'processing', 'finalizing'].includes(row.status) ||
        (row.nextRunAt instanceof Timestamp && row.nextRunAt.toMillis() > time) ||
        (row.lease?.until instanceof Timestamp && row.lease.until.toMillis() > time) ||
        (row.deleteAfter instanceof Timestamp && row.deleteAfter.toMillis() > time)) return;
    const until = stamp(time + LEASE);
    const patch = {lease: {id: randomUUID(), until}, nextRunAt: until};
    try {
      if (!validRow(db, ref, row, time)) throw new Error('invalid request');
      const fence = deletionFenceRef(db, row.uid);
      const existing = await tx.get(fence);
      const user = await identity(auth, row);
      if (row.status === 'pending') {
        if (existing.exists) throw new Error('existing fence');
        tx.create(fence, {createdAt: stamp(time), requestId: row.requestId});
        Object.assign(patch, {status: 'processing', secret: randomUUID(), pass: 1,
          checkpoint: {stage: 'disable'}, failures: 0});
      } else if (existing.data()?.requestId !== row.requestId || !row.secret ||
          (row.status === 'finalizing' && (row.pass !== 2 || row.checkpoint.stage !== 'finalizing')) ||
          (row.checkpoint.stage !== 'disable' &&
          (!(row.disabledAt instanceof Timestamp) || row.disabledAt.toMillis() < row.deleteAfter.toMillis() ||
           (user && !user.disabled)))) {
        throw new Error('unverified processing state');
      }
    } catch {
      tx.update(ref, failure(row, time));
      return;
    }
    tx.update(ref, patch);
    return {...row, ...patch};
  });
}

// Only the current lease may move a checkpoint or complete the request.
async function save({db}, ref, row, patch) {
  return db.runTransaction(async tx => {
    const current = (await tx.get(ref)).data();
    if (current?.lease?.id !== row.lease.id || current.requestId !== row.requestId ||
        current.status !== row.status) return false;
    if (patch) tx.update(ref, patch);
    else {
      tx.delete(ref);
      tx.delete(deletionFenceRef(db, row.uid));
      tx.delete(avatarUploadAdmissions(db, row.uid).parent);
      tx.create(db.collection('accountDeletionCompletions').doc(),
        {time: FieldValue.serverTimestamp(), outcome: 'deleted'});
    }
    return true;
  });
}

async function step(deps, row) {
  const {auth, db, now} = deps;
  const {uid, checkpoint: cp} = row;
  if (cp.stage !== 'disable') {
    const ready = row.disabledAt.toMillis() + 65 * MINUTE;
    if (now() < ready) return {lease: null, nextRunAt: stamp(ready)};
  }
  if (row.status === 'finalizing') {
    if (cp.stage !== 'finalizing') throw new Error('missing deletion intent');
    if (await identity(auth, row)) {
      try { await auth.deleteUser(uid); }
      catch (error) { if (error.code !== 'auth/user-not-found') throw error; }
    }
    const uploads = await avatarUploadAdmissions(db, uid).limit(50).get();
    if (uploads.empty) return null;
    const batch = db.batch();
    uploads.forEach(doc => batch.delete(doc.ref));
    await batch.commit();
    return {checkpoint: cp};
  }
  if (cp.stage === 'disable') {
    await auth.updateUser(uid, {disabled: true});
    await auth.revokeRefreshTokens(uid);
    const disabledAt = stamp(now());
    return {disabledAt, checkpoint: START, lease: null,
      nextRunAt: stamp(disabledAt.toMillis() + 65 * MINUTE)};
  }
  switch (cp.stage) {
    case 'shared':
      return {checkpoint: await advanceShared(deps, uid, cp)};
    case 'sessions': {
      const next = await advanceOrdinarySessionRedaction(db, uid, cp.inner, now);
      return {checkpoint: next.stage === 'ordinarySessionsComplete'
        ? {stage: 'competitions'} : {stage: 'sessions', inner: next}};
    }
    case 'competitions':
      return {checkpoint: await advanceCompetitions(deps, row)};
    case 'private': {
      const next = await advancePrivateAccountCleanup(deps, uid, cp.inner);
      if (next.stage !== 'privateCleanupComplete') return {checkpoint: {stage: 'private', inner: next}};
      if (row.pass === 1) return {pass: 2, checkpoint: START};
      if (row.pass === 2) return {status: 'finalizing', checkpoint: {stage: 'finalizing'}};
    }
    default: throw new Error('invalid checkpoint');
  }
}

// Requests from older app versions have no deadline until something reads
// them. Normalize them here so they are not stuck pending forever.
async function normalizeLegacy({db, auth, now}, stopAt) {
  const pending = db.collection('accountDeletionRequests').where('status', '==', 'pending')
    .orderBy(FieldPath.documentId()).limit(100);
  let last;
  do {
    const {docs} = await (last ? pending.startAfter(last) : pending).get();
    for (const doc of docs) {
      const {uid, deleteAfter} = doc.data();
      if (deleteAfter || typeof uid !== 'string' || !uid) continue;
      try {
        await handleGetAccountDeletionStatus({auth: {uid}, data: {}},
          {db, now, getUser: id => auth.getUser(id)});
      } catch (error) {
        console.error('Legacy deletion request not normalized', error.code || error.name);
      }
    }
    last = docs.length === 100 ? docs.at(-1) : undefined;
  } while (last && Date.now() < stopAt);
}

async function runDeletionWorker(deps, env = process.env) {
  if (!permitted(env)) return;
  const {db, now} = deps;
  const budget = deps.timeBudgetMs ?? 420000;
  const deadline = Date.now() + budget;
  let remaining = deps.steps ?? 3000;
  const requests = db.collection('accountDeletionRequests');
  const queries = ['processing', 'finalizing', 'pending'].map(status => requests
    .where('status', '==', status)
    .where(status === 'pending' ? 'deleteAfter' : 'nextRunAt', '<=', stamp(now())));
  if (env.ACCOUNT_DELETION_MODE === 'dry-run') {
    const counts = await Promise.all(queries.map(async q => (await q.count().get()).data().count));
    // Requests from older apps have no deadline yet, so the query above misses them.
    const rows = (await requests.where('status', '==', 'pending')
      .select('deleteAfter', 'requestedAt').get()).docs;
    const legacyDue = rows.filter(row => !row.get('deleteAfter') &&
      row.get('requestedAt')?.toMillis() <= now() - 30 * 86400000).length;
    console.info('Due account deletions', {processing: counts[0], finalizing: counts[1],
      pending: counts[2], legacyDue, pendingTotal: rows.length});
    return [...counts, legacyDue];
  }
  await normalizeLegacy(deps, deadline - budget / 2);
  for (const query of queries.reverse()) {
    for (const {ref} of (await query.limit(10).get()).docs) {
      if (remaining <= 0 || Date.now() >= deadline) return;
      const row = await claim(deps, ref);
      if (!row) continue;
      while (row.lease) {
        const release = remaining-- <= 0 || Date.now() >= deadline;
        let patch;
        try {
          patch = release ? {lease: null, nextRunAt: stamp(now())} : await step(deps, row);
          if (!release && patch) patch.failures = 0;
          if (!await save(deps, ref, row, patch) || !patch) break;
        } catch (error) {
          console.error('Account deletion step failed', row.checkpoint.stage, error.code || error.name);
          await save(deps, ref, row, failure(row, now()));
          break;
        }
        Object.assign(row, patch);
      }
    }
  }
}

function openDocumentApi(env) {
  const {FirestoreClient} = require('@google-cloud/firestore').v1;
  if (!env.FIRESTORE_EMULATOR_HOST) return new FirestoreClient();
  if (env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:18081' ||
      env.GCLOUD_PROJECT !== 'demo-alsheikh-hifz') throw new Error('Unexpected emulator');
  const client = new FirestoreClient({
    projectId: env.GCLOUD_PROJECT, servicePath: '127.0.0.1', port: 18081,
    sslCreds: require('@grpc/grpc-js').credentials.createInsecure(),
  });
  const options = {autoPaginate: false, otherArgs: {headers: {Authorization: 'Bearer owner'}}};
  return {
    listCollectionIds: request => client.listCollectionIds(request, options),
    listDocuments: request => client.listDocuments(request, options),
    close: () => client.close(),
  };
}

const processAccountDeletions = onSchedule({
  schedule: 'every 10 minutes', region: 'us-central1', maxInstances: 1, timeoutSeconds: 540,
}, async () => {
  if (!permitted(process.env)) return;
  const db = admin.firestore();
  if (process.env.ACCOUNT_DELETION_MODE === 'dry-run') return runDeletionWorker({db, now: Date.now});
  if (process.env.FUNCTIONS_EMULATOR === 'true' &&
      (process.env.FIREBASE_AUTH_EMULATOR_HOST !== '127.0.0.1:19099' ||
       process.env.FIREBASE_STORAGE_EMULATOR_HOST !== '127.0.0.1:19199')) return;
  const documentApi = openDocumentApi(process.env);
  try {
    await runDeletionWorker({db, auth: admin.auth(), bucket: admin.storage().bucket(),
      now: Date.now, arrayRemove: FieldValue.arrayRemove, documentApi,
      databasePath: 'projects/' + process.env.GCLOUD_PROJECT + '/databases/(default)'});
  } finally {
    await documentApi.close();
  }
});

module.exports = {processAccountDeletions, runDeletionWorker, openDocumentApi};
