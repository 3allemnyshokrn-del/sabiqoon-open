'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {Timestamp} = require('firebase-admin/firestore');
const {deletionRequestRef, handleRequestAccountDeletion,
  handleGetAccountDeletionStatus: status, handleCancelAccountDeletion: cancel} = require('../account_deletion');

const NOW = 1_800_000_000;
const CALLER = 'test-caller';

function call(data = {confirm: true}, authTime = NOW) {
  return {auth: {uid: CALLER, token: {auth_time: authTime}}, data};
}

function createHarness() {
  const records = new Map();
  const timestamp = Timestamp.fromMillis(NOW * 1000);
  let transactions = 0;
  // Model serializable transactions so concurrent requests observe the same record.
  let previous = Promise.resolve();
  const db = {
    collection(name) {
      assert.equal(name, 'accountDeletionRequests');
      return {doc: (id) => id};
    },
    runTransaction(work) {
      transactions += 1;
      const result = previous.then(() => work({
        get: async (key) => ({
          data: () => records.has(key) ? {...records.get(key)} : undefined,
        }),
        update(key, fields) { Object.assign(records.get(key), fields); },
        set(key, record) {
          records.set(key, record);
        },
      }));
      previous = result.catch(() => {});
      return result;
    },
  };
  return {
    deps: {db, now: () => NOW * 1000, getUser: async (uid) => ({uid,
      metadata: {creationTime: new Date((NOW - 86400) * 1000).toUTCString()}})},
    records,
    timestamp,
    countTransactions: () => transactions,
  };
}

test('accepts an authenticated and confirmed request once across retries', async () => {
  const {deps, records, timestamp} = createHarness();
  const [first, retry] = await Promise.all([
    handleRequestAccountDeletion(call(), deps),
    handleRequestAccountDeletion(call(), deps),
  ]);

  assert.deepEqual(first, {status: 'pending'});
  assert.deepEqual(retry, first);
  assert.equal(records.size, 1);
  const [[key, record]] = records.entries();
  assert.match(key, /^[a-f0-9]{64}$/);
  assert.deepEqual(record, {uid: CALLER, status: 'pending', requestedAt: timestamp,
    requestId: record.requestId, authCreatedAt: Timestamp.fromMillis((NOW - 86400) * 1000),
    deleteAfter: Timestamp.fromMillis((NOW + 30 * 86400) * 1000)});
  assert.match(record.requestId, /^[a-f0-9-]{36}$/);
});

test('rejects unsigned, unconfirmed, or target-overriding requests before touching storage', async () => {
  const {deps, countTransactions} = createHarness();
  await assert.rejects(handleRequestAccountDeletion({data: {confirm: true}}, deps), {
    code: 'unauthenticated',
  });
  for (const input of [{}, {confirm: false}, {confirm: true, uid: 'someone-else'}, [true]]) {
    await assert.rejects(handleRequestAccountDeletion(call(input), deps), {
      code: 'invalid-argument',
    });
  }
  assert.equal(countTransactions(), 0);
});

test('requires recent signed auth_time and accepts the five-minute boundary', async () => {
  const {deps, countTransactions} = createHarness();
  const invalidTokens = [{}, {auth_time: NOW - 301}, {auth_time: NOW + 31}, {auth_time: `${NOW}`}];
  for (const token of invalidTokens) {
    const request = {...call(), auth: {uid: CALLER, token}};
    await assert.rejects(handleRequestAccountDeletion(request, deps), {
      code: 'failed-precondition',
      details: {reason: 'RECENT_SIGN_IN_REQUIRED'},
    });
  }
  assert.equal(countTransactions(), 0);
  assert.deepEqual(await handleRequestAccountDeletion(call({confirm: true}, NOW - 300), deps), {
    status: 'pending',
  });
});

test('does not acknowledge a request when persistence fails', async () => {
  const {deps} = createHarness();
  const unavailable = new Error('Synthetic write failure');
  deps.db.runTransaction = async () => { throw unavailable; };
  await assert.rejects(handleRequestAccountDeletion(call(), deps), unavailable);
});

test('status and cancellation reject foreign targets and extra fields', async () => {
  const {deps, countTransactions} = createHarness();
  for (const handler of [status, cancel]) {
    await assert.rejects(handler({}, deps), {code: 'unauthenticated'});
    for (const extra of [{uid: 'other'}, {path: 'users/x'}, {deleteAfter: NOW}]) {
      const data = handler === cancel ? {requestId: 'old', ...extra} : extra;
      await assert.rejects(handler(call(data), deps), {code: 'invalid-argument'});
    }
  }
  assert.equal(countTransactions(), 0);
  assert.deepEqual(await status(call({}), deps), {status: 'none'});
});

test('cancel needs no fresh login, is idempotent and cannot cancel a replacement', async () => {
  const {deps} = createHarness();
  await handleRequestAccountDeletion(call(), deps);
  const first = await status(call({}), deps);
  assert.deepEqual(first, {status: 'pending', requestId: first.requestId,
    requestedAt: NOW * 1000, deleteAfter: (NOW + 30 * 86400) * 1000});
  deps.now = () => first.deleteAfter - 1;
  const old = call({requestId: first.requestId}, NOW - 301);
  for (let i = 0; i < 2; i++) assert.equal((await cancel(old, deps)).status, 'cancelled');
  await handleRequestAccountDeletion(call({confirm: true}, Math.floor(deps.now() / 1000)), deps);
  const next = await status(call({}), deps);
  assert.notEqual(next.requestId, first.requestId);
  assert.ok(next.deleteAfter > first.deleteAfter);
  assert.equal((await cancel(old, deps)).status, 'stale');
  assert.deepEqual(await status(call({}), deps), next);
});

test('at equality neither transaction order lets cancellation beat a claim', async () => {
  for (const claimFirst of [true, false]) {
    const {deps, records} = createHarness();
    await handleRequestAccountDeletion(call(), deps);
    const first = await status(call({}), deps);
    deps.now = () => first.deleteAfter;
    const key = deletionRequestRef(deps.db, CALLER);
    const claim = () => deps.db.runTransaction((tx) => tx.update(key, {status: 'processing'}));
    const attempt = () => cancel(call({requestId: first.requestId}), deps);
    const results = await Promise.all(claimFirst ? [claim(), attempt()] : [attempt(), claim()]);
    assert.equal(results[claimFirst ? 1 : 0].status, claimFirst ? 'processing' : 'pending');
    await handleRequestAccountDeletion(call({confirm: true}, deps.now() / 1000), deps);
    assert.equal(records.get(key).status, 'processing');
  }
});

test('a retried cancellation rechecks the deadline after contention', async () => {
  const {deps, records} = createHarness();
  await handleRequestAccountDeletion(call(), deps);
  const first = await status(call({}), deps);
  const run = deps.db.runTransaction;
  let now = first.deleteAfter - 1;
  deps.now = () => now;
  deps.db.runTransaction = async (work) => {
    // Simulate a discarded attempt followed by a Firestore retry at cutoff.
    const result = await work({
      get: async (key) => ({data: () => ({...records.get(key)})}),
      update() {},
    });
    assert.equal(result.status, 'cancelled');
    now++;
    return run(work);
  };
  assert.deepEqual(await cancel(call({requestId: first.requestId}), deps), first);
});

test('legacy status and stale cancel preserve original timestamp and deadline', async () => {
  for (const viaCancel of [true, false]) {
    const {deps, records} = createHarness();
    const requestedAt = new Timestamp(NOW - 100, 123456000);
    records.set(deletionRequestRef(deps.db, CALLER), {uid: CALLER, status: 'pending', requestedAt});
    deps.now = () => (NOW + 31 * 86400) * 1000;
    if (viaCancel) await cancel(call({requestId: 'unknown'}), deps);
    const first = await status(call({}), deps);
    assert.equal(first.deleteAfter, requestedAt.toMillis() + 30 * 86400000);
    assert.deepEqual(await status(call({}), deps), first);
    assert.equal((await cancel(call({requestId: first.requestId}), deps)).status, 'pending');
  }
});

test('quarantines ambiguous, replaced or inconsistent requests without disclosing data', async () => {
  for (const fields of [{uid: 'other'}, {requestedAt: null}, {requestedAt: new Timestamp(NOW + 1, 0)},
    {requestedAt: new Timestamp(NOW - 86400, 0)}, {requestId: 'partial'}]) {
    const {deps, records, timestamp} = createHarness();
    const key = deletionRequestRef(deps.db, CALLER);
    records.set(key, {uid: CALLER, status: 'pending', requestedAt: timestamp, ...fields});
    assert.deepEqual(await status(call({}), deps), {status: 'blocked'});
    assert.equal(records.get(key).status, 'blocked');
  }
  const {deps} = createHarness();
  await handleRequestAccountDeletion(call(), deps);
  deps.getUser = async (uid) => ({uid, metadata: {creationTime: new Date((NOW - 1) * 1000).toUTCString()}});
  assert.deepEqual(await status(call({}), deps), {status: 'blocked'});
});

const DEMO_PROJECT = 'demo-alsheikh-hifz';
const emulatorHost = process.env.FIRESTORE_EMULATOR_HOST || '';
const emulatorActive = /^127\.0\.0\.1:\d+$/.test(emulatorHost) &&
  process.env.GCLOUD_PROJECT === DEMO_PROJECT;

function emulatorToken(uid, adminClaim) {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  const payload = {
    iss: `https://securetoken.google.com/${DEMO_PROJECT}`, aud: DEMO_PROJECT,
    sub: uid, user_id: uid, iat: now - 60, exp: now + 3600,
    firebase: {sign_in_provider: 'custom'},
  };
  if (adminClaim) payload.admin = true;
  return `${encode({alg: 'none', typ: 'JWT'})}.${encode(payload)}.`;
}

async function clientRead(path, uid, adminClaim) {
  const origin = `http://${emulatorHost}/v1/projects/${DEMO_PROJECT}/databases/(default)/documents`;
  const response = await fetch(`${origin}/${path}`, {
    headers: {Authorization: `Bearer ${emulatorToken(uid, adminClaim)}`},
    signal: AbortSignal.timeout(15000),
  });
  return {status: response.status, body: await response.json()};
}

test('exported callable queues the request and Firestore rules protect the queue', {
  skip: emulatorActive ? false : 'Requires the local demo Firestore emulator.',
}, async (t) => {
  const {requestAccountDeletion} = require('../index');
  const admin = require('../firebase_admin_compat');
  const db = admin.firestore();
  const uid = `synthetic-deletion-${randomUUID()}`;
  t.mock.method(admin.auth(), 'getUser', async () => ({uid,
    metadata: {creationTime: new Date(Date.now() - 60000).toUTCString()}}));
  const user = db.collection('users').doc(uid);
  const appAdmin = db.collection('users').doc(`synthetic-admin-${randomUUID()}`);
  const job = deletionRequestRef(db, uid);
  const profile = {fullName: 'Synthetic Account'};
  await user.create(profile);

  const request = {data: {confirm: true}, auth: {
    uid, token: {auth_time: Math.floor(Date.now() / 1000)},
  }};
  try {
    await appAdmin.create({role: 'admin'});
    assert.deepEqual(await requestAccountDeletion.run(request), {status: 'pending'});
    const first = (await job.get()).data();
    assert.equal(first.uid, uid);
    assert.equal(first.status, 'pending');
    assert.deepEqual(await requestAccountDeletion.run(request), {status: 'pending'});
    assert.deepEqual((await job.get()).data(), first);
    assert.deepEqual((await user.get()).data(), profile);

    for (const identity of [{uid, claim: false}, {uid: appAdmin.id, claim: true}]) {
      const control = await clientRead(`users/${identity.uid}`, identity.uid, identity.claim);
      assert.equal(control.status, 200, 'The emulator must accept the test ID token.');
      for (const path of [job.path, job.parent.path]) {
        const denied = await clientRead(path, identity.uid, identity.claim);
        assert.equal(denied.status, 403, `${path}: ${JSON.stringify(denied.body)}`);
        assert.equal(denied.body.error.status, 'PERMISSION_DENIED');
      }
    }
  } finally {
    await Promise.all([job.delete(), user.delete(), appAdmin.delete()]);
  }
});
