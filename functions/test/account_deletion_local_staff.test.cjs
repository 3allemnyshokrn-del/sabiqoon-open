'use strict';

const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {test} = require('node:test');
const {deleteApp, initializeApp} = require('firebase-admin/app');
const admin = require('../firebase_admin_compat');
const {deletionRequestRef, handleRequestAccountDeletion} = require('../account_deletion');
const {openLocalStaffDeletion, reconcileFencedAvatar} = require('../account_deletion_local_staff');

function admission(age, overrides = {}) {
  const path = 'users/avatars/alice/id.png';
  const data = {path, state: 'saving', admittedAt: {toMillis: () => 1000}, ...overrides};
  const upload = {
    id: 'id', readTime: {toMillis: () => 1000 + age}, updateTime: {}, data: () => data,
    ref: {delete: () => assert.fail('unexpected release')},
  };
  return upload;
}

test('fresh, boundary, undated and foreign admissions never touch Storage', async () => {
  for (const upload of [admission(61000), admission(300000), admission(400000, {admittedAt: null}),
    admission(400000, {path: 'users/avatars/bob/id.png'})]) {
    await reconcileFencedAvatar(null, 'alice', upload);
  }
});

test('stale saves and interrupted discards drain only after Storage is clear', async () => {
  for (const state of ['saving', 'discarding']) {
    const upload = admission(300001, {state});
    let present = state === 'discarding';
    let released = false;
    const bucket = {file(path) {
      assert.equal(path, 'users/avatars/alice/id.png');
      return {
        async delete({ignoreNotFound}) {
          assert.ok(present || ignoreNotFound);
          present = false;
        },
        async exists() { return [present]; },
      };
    }};
    upload.ref.delete = async ({lastUpdateTime}) => {
      assert.equal(lastUpdateTime, upload.updateTime);
      assert.equal(present, false);
      if (released) throw Object.assign(new Error('changed'), {code: 9});
      released = true;
    };
    await reconcileFencedAvatar(bucket, 'alice', upload);
    assert.ok(released);
    await reconcileFencedAvatar(bucket, 'alice', upload);
  }
});

test('Storage errors and late writes retain the admission for retry', async () => {
  const upload = admission(400000);
  const file = {async delete() {}, async exists() { return [true]; }};
  const bucket = {file: () => file};
  await reconcileFencedAvatar(bucket, 'alice', upload);
  file.delete = async () => { throw new Error('offline'); };
  await assert.rejects(reconcileFencedAvatar(bucket, 'alice', upload), /offline/);
});

const PROJECT = 'demo-alsheikh-hifz';
const active = process.env.GCLOUD_PROJECT === PROJECT &&
  process.env.FIRESTORE_EMULATOR_HOST === '127.0.0.1:18081' &&
  process.env.FIREBASE_AUTH_EMULATOR_HOST === '127.0.0.1:19099' &&
  process.env.FIREBASE_STORAGE_EMULATOR_HOST === '127.0.0.1:19199';

test('staff tool refuses an environment without the exact local demo Auth host', async () => {
  const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
  delete process.env.FIREBASE_AUTH_EMULATOR_HOST;
  try {
    await assert.rejects(openLocalStaffDeletion(), /local demo emulators/);
  } finally {
    if (authHost !== undefined) process.env.FIREBASE_AUTH_EMULATOR_HOST = authHost;
  }
});

test('staff rehearsal resumes across local Firestore, Auth, and Storage without claiming completion', {
  skip: active ? false : 'Requires the three isolated demo emulators.',
}, async () => {
  const uid = `account-deletion-fixture-${randomUUID()}`;
  const peer = `synthetic-peer-${randomUUID()}`;
  const app = initializeApp({projectId: PROJECT, storageBucket: `${PROJECT}.appspot.com`}, randomUUID());
  const auth = admin.auth(app);
  const db = admin.firestore(app);
  const bucket = admin.storage(app).bucket();
  const staff = await openLocalStaffDeletion();
  const job = deletionRequestRef(db, uid);
  const user = db.doc(`users/${uid}`);
  const settings = user.collection('settings').doc('fixture');
  const session = db.collection('sessions').doc(randomUUID());
  const ownMessage = session.collection('messages').doc('own');
  const peerMessage = session.collection('messages').doc('peer');
  const outgoingNotification = db.collection('notifications').doc(randomUUID());
  const avatar = bucket.file(`users/avatars/${uid}/fixture.png`);
  const timestamp = admin.firestore.Timestamp.now();

  try {
    await auth.createUser({uid, disabled: true});
    await assert.rejects(staff.advance(uid), /explicitly tagged Auth fixture/);
    await auth.setCustomUserClaims(uid, {accountDeletionFixture: true});
    await assert.rejects(staff.advance(uid), /pending deletion request/);
    await handleRequestAccountDeletion({
      auth: {uid, token: {auth_time: Math.floor(Date.now() / 1000)}}, data: {confirm: true},
    }, {db, now: Date.now, getUser: id => auth.getUser(id)});

    await Promise.all([
      user.create({fullName: 'Synthetic fixture'}), settings.create({fixture: true}),
      session.create({studentUid: uid, assistantUid: peer, status: 'active'}),
      ownMessage.create({senderUid: uid, text: 'Own synthetic message', createdAt: timestamp}),
      peerMessage.create({senderUid: peer, text: 'Peer fixture', createdAt: timestamp}),
      outgoingNotification.create({senderUid: uid, recipientUid: peer}),
      avatar.save(Buffer.from('Synthetic fixture'), {resumable: false}),
    ]);

    const held = await staff.advance(uid);
    assert.equal(held.checkpoint.blocked, 'nonterminal-session');
    assert.equal((await settings.get()).exists, true);
    assert.equal((await ownMessage.get()).data().senderUid, uid);
    await session.update({status: 'completed'});
    await staff.advance(uid);
    await staff.close();

    const resumed = await openLocalStaffDeletion();
    try {
      let result;
      for (let step = 0; step < 40; step++) {
        result = await resumed.advance(uid);
        if (result.stage === 'blocked') break;
      }
      assert.equal(result.status, 'pending');
      assert.equal(result.stage, 'blocked');
      assert.ok(result.blockers.includes('competition-locator-and-writes'));
      assert.deepEqual(await resumed.advance(uid), result);
    } finally {
      await resumed.close();
    }

    assert.equal((await user.get()).exists, false);
    assert.equal((await settings.get()).exists, false);
    assert.deepEqual(await avatar.exists(), [false]);
    assert.equal((await ownMessage.get()).data().senderUid, '');
    assert.equal((await peerMessage.get()).data().text, 'Peer fixture');
    assert.deepEqual((await session.get()).data(), {studentUid: '', assistantUid: peer, status: 'completed'});
    assert.equal((await outgoingNotification.get()).exists, true);
    assert.equal((await job.get()).data().status, 'pending');
    assert.equal((await auth.getUser(uid)).uid, uid);
  } finally {
    // close() is intentionally independent of fixture cleanup.
    await staff.close().catch(() => {});
    await Promise.all([
      ownMessage.delete(), peerMessage.delete(), session.delete(),
      user.delete(), settings.delete(), outgoingNotification.delete(), job.delete(),
      avatar.delete({ignoreNotFound: true}), auth.deleteUser(uid),
    ]);
    await db.terminate();
    await deleteApp(app);
  }
});
