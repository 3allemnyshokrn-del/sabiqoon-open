'use strict';

const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {test} = require('node:test');
const {deleteApp, initializeApp} = require('firebase-admin/app');
const {getFirestore} = require('firebase-admin/firestore');

const project = 'demo-alsheikh-hifz';
const authHost = '127.0.0.1:19099';
const firestoreHost = '127.0.0.1:18081';
const functionsHost = '127.0.0.1:15001';
const usingLocalEmulators = process.env.GCLOUD_PROJECT === project &&
  process.env.FIREBASE_AUTH_EMULATOR_HOST === authHost &&
  process.env.FIRESTORE_EMULATOR_HOST === firestoreHost;
const password = 'sample-password-for-local-auth';

const profile = (username) => ({
  operation: 'register', username, fullName: 'Local Test', gender: 'أنثى',
  isPublicAssistant: false, quranicCv: '',
});
const update = (username) => ({operation: 'edit', username, isPublicAssistant: false, quranicCv: ''});

async function post(url, body, token, headers = {}) {
  const response = await fetch(url, {
    method: 'POST',
    headers: {'Content-Type': 'application/json', ...(token && {Authorization: `Bearer ${token}`}), ...headers},
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(45000),
  });
  return [response.status, await response.json()];
}

function authRequest(method, data) {
  return post(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:${method}?key=demo-key`, data);
}

function call(name, data, token, headers) {
  return post(`http://${functionsHost}/${project}/us-central1/${name}`, {data}, token, headers);
}

async function createAccount(email) {
  const [status, result] = await authRequest('signUp', {email, password, returnSecureToken: true});
  assert.equal(status, 200, JSON.stringify(result));
  return result;
}

test('password registration, login, recovery and shared username reservations on the demo emulators', {
  skip: !usingLocalEmulators && 'Requires the isolated Auth, Functions and Firestore demo emulators.',
}, async (t) => {
  const app = initializeApp({projectId: project}, randomUUID());
  t.after(() => deleteApp(app));
  const db = getFirestore(app);
  const id = randomUUID().slice(0, 12);
  const alias = `user-${id}`;
  const syntheticEmail = `${alias}@users.sabiqoon.web.app`;
  const gmail = `test-${id}@gmail.com`;
  const synthetic = await createAccount(syntheticEmail);
  const gmailAccount = await createAccount(gmail);
  const another = await createAccount(`other-${id}@gmail.com`);
  const canonical = `member-${id}`;

  await t.test('requires identity and rejects client supplied UID, role and mismatched alias', async () => {
    assert.equal((await call('saveAccountProfile', profile(alias)))[0], 401);
    for (const extra of [{uid: another.localId}, {role: 'admin'}]) {
      assert.equal((await call('saveAccountProfile', {...profile(alias), ...extra}, synthetic.idToken))[0], 400);
    }
    assert.equal((await call('saveAccountProfile', profile(canonical), synthetic.idToken))[0], 400);
    assert.equal((await db.doc(`users/${synthetic.localId}`).get()).exists, false);
  });

  await t.test('synthetic account writes the shared profile and signs in with its mapped address', async () => {
    assert.equal((await call('saveAccountProfile', profile(alias.toUpperCase()), synthetic.idToken))[0], 200);
    const user = (await db.doc(`users/${synthetic.localId}`).get()).data();
    assert.equal(user.uid, synthetic.localId);
    assert.equal(user.username, alias);
    assert.equal(user.gender, 'أنثى');
    assert.deepEqual(user.assistants, []);
    assert.deepEqual(user.students, []);
    for (const key of ['email', 'role', 'password']) assert.equal(user[key], undefined);
    const [status, signedIn] = await authRequest('signInWithPassword', {email: syntheticEmail, password});
    assert.equal(status, 200);
    assert.equal(signedIn.localId, synthetic.localId);
    assert.equal((await call('saveAccountProfile', update(`renamed-${id}`), synthetic.idToken))[0], 200);
    assert.equal((await call('saveAccountProfile', profile(alias), another.idToken))[0], 409);
  });

  await t.test('parallel password registrations with the same handle have exactly one winner', async () => {
    assert.deepEqual(await call('checkProfileUsername', {username: canonical}), [200, {result:{available:true}}]);
    const clients = [gmailAccount, another];
    const results = await Promise.all(clients.map((account, index) => call(
      'saveAccountProfile', profile(index === 0 ? canonical.toUpperCase() : canonical), account.idToken,
    )));
    assert.deepEqual(results.map(([status]) => status).sort(), [200, 409], JSON.stringify(results));
    const winner = clients[results.findIndex(([status]) => status === 200)];
    const records = await db.collection('users').where('username', '==', canonical).get();
    assert.deepEqual(records.docs.map((doc) => doc.id), [winner.localId]);
    assert.equal((await call('saveAccountProfile', {...profile(canonical), fullName:'Retry'}, winner.idToken))[0], 200);
    assert.equal((await records.docs[0].ref.get()).get('fullName'), 'Local Test');
    assert.deepEqual(await call('checkProfileUsername', {username: canonical}), [200, {result:{available:false}}]);
  });

  await t.test('one check returns free suggestions for a taken name and rejects invalid names', async () => {
    assert.deepEqual(await call('checkProfileUsername', {username: canonical, suggest: true}),
      [200, {result: {available: false, suggestions: [`${canonical}1`, `${canonical}2`, `${canonical}3`]}}]);
    await db.doc(`users/legacy-s-${id}`).set({username: `${canonical}2`});
    assert.deepEqual(await call('checkProfileUsername', {username: canonical, suggest: true}),
      [200, {result: {available: false, suggestions: [`${canonical}1`, `${canonical}3`, `${canonical}4`]}}]);
    assert.deepEqual(await call('checkProfileUsername', {username: 'bad!name'}),
      [200, {result: {available: false, valid: false}}]);
    assert.equal((await call('saveAccountProfile', update('bad!name'), gmailAccount.idToken))[0], 400);
  });

  await t.test('an Arabic username registers through its xn-- sign-in alias', async () => {
    const arabic = `سابق${Date.now() % 1000000}`;
    const {usernameAliasEmail} = require('../username_alias');
    const account = await createAccount(usernameAliasEmail(arabic));
    assert.equal((await call('saveAccountProfile', profile(arabic), account.idToken))[0], 200);
    assert.equal((await db.doc(`users/${account.localId}`).get()).get('username'), arabic);
    assert.deepEqual(await call('checkProfileUsername', {username: arabic}), [200, {result: {available: false}}]);
  });

  await t.test('a device without a valid App Check token can register', async () => {
    // The Firebase SDK sends a placeholder like this when attestation fails.
    const rejected = {'X-Firebase-AppCheck': Buffer.from('{"error":"UNKNOWN_ERROR"}').toString('base64')};
    const username = `device-${id}`;
    const account = await createAccount(`device-${id}@gmail.com`);
    assert.deepEqual(await call('checkProfileUsername', {username}, undefined, rejected),
      [200, {result: {available: true}}]);
    assert.equal((await call('saveAccountProfile', profile(username), undefined, rejected))[0], 401);
    assert.equal((await call('saveAccountProfile', profile(username), account.idToken, rejected))[0], 200);
    assert.equal((await db.doc(`users/${account.localId}`).get()).get('username'), username);
  });

  await t.test('legacy source profiles and deletion fences still apply', async () => {
    const legacy = `legacy-${id}`;
    await db.doc(`users/${legacy}`).set({username: legacy});
    assert.equal((await call('saveAccountProfile', update(legacy), synthetic.idToken))[0], 409);
    await db.doc(`accountDeletionFences/${synthetic.localId}`).set({createdAt: new Date()});
    assert.equal((await call('saveAccountProfile', update(`after-fence-${id}`), synthetic.idToken))[0], 403);
  });

  await t.test('Gmail sign-in and Firebase reset link use the real email', async () => {
    const [status, signedIn] = await authRequest('signInWithPassword', {email: gmail, password});
    assert.equal(status, 200);
    assert.equal(signedIn.localId, gmailAccount.localId);
    assert.equal((await authRequest('sendOobCode', {requestType:'PASSWORD_RESET', email:gmail}))[0], 200);
    const response = await fetch(`http://${authHost}/emulator/v1/projects/${project}/oobCodes`);
    assert.equal(response.status, 200);
    const {oobCodes} = await response.json();
    assert.ok(oobCodes.some((code) => code.email === gmail && code.requestType === 'PASSWORD_RESET' && code.oobLink));
  });
});
