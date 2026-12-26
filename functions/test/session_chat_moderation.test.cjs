'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {createHash, randomUUID} = require('node:crypto');
const {Timestamp} = require('firebase-admin/firestore');
const {handleReportSessionChatMessage, reportSessionChatMessage} = require('../session_chat_moderation');

const ORDINARY = 'sessions/session-1';
const COMPETITION = 'competitions/comp-1/sessions/session-1';
const timestamp = Symbol('server timestamp');
const NOW = 1_800_000_000_000;
const baseInput = {sessionId: 'session-1', messageId: 'message-1', reason: 'harassment'};

const localFirestore = process.env.GCLOUD_PROJECT === 'demo-alsheikh-hifz' &&
  process.env.FIRESTORE_EMULATOR_HOST === '127.0.0.1:18081';

test('the session chat reporting function is exported for the restored chat', () => {
  assert.equal(typeof require('../index').reportSessionChatMessage, 'function');
});

test('the deferred reporting implementation persists one private report through Firestore', {
  skip: localFirestore ? false : 'Requires the isolated demo Firestore emulator.',
}, async () => {
  const admin = require('../firebase_admin_compat');
  const db = admin.firestore();
  const uid = `reporter-${randomUUID()}`;
  const session = db.collection('sessions').doc(`chat-${randomUUID()}`);
  const message = session.collection('messages').doc('message-1');
  const identity = createHash('sha256').update(JSON.stringify([uid, message.path])).digest('hex');
  const report = db.collection('sessionChatReports').doc(identity);
  const quotaId = `session_chat_report_${createHash('sha256').update(uid).digest('hex')}`;
  const quota = db.collection('serverRateLimits').doc(quotaId);
  const agreement = db.collection('users').doc(uid).collection('agreements').doc('sessionChat');
  const request = {auth: {uid}, data: {...baseInput, sessionId: session.id}};
  try {
    await session.create({studentUid: uid, assistantUid: 'synthetic-sender'});
    await message.create({senderUid: 'synthetic-sender', text: 'Synthetic test message'});
    await assert.rejects(reportSessionChatMessage.run(request), {code: 'permission-denied'});
    await agreement.create({version: 2});
    await assert.rejects(reportSessionChatMessage.run(request), {code: 'permission-denied'});
    assert.equal((await report.get()).exists, false);
    assert.equal((await quota.get()).exists, false);
    await agreement.update({version: 1});
    assert.deepEqual(await reportSessionChatMessage.run(request), {status: 'received'});
    const firstReport = (await report.get()).data();
    assert.equal(firstReport.messagePath, message.path);
    assert.equal(firstReport.reporterUid, uid);
    assert.equal(firstReport.senderUid, 'synthetic-sender');
    assert.equal(Object.hasOwn(firstReport, 'text'), false);
    assert.deepEqual(await reportSessionChatMessage.run(request), {status: 'received'});
    assert.deepEqual((await report.get()).data(), firstReport);
  } finally {
    await Promise.all([message.delete(), session.delete(), report.delete(), quota.delete(), agreement.delete()]);
  }
});

function harness(fixtures = {}) {
  const rows = new Map(Object.entries(fixtures));
  let rejectCommit = false;
  let lastTransaction = Promise.resolve();

  function collection(path) {
    return {doc(id) {
      const documentPath = `${path}/${id}`;
      return {path: documentPath, collection: (name) => collection(`${documentPath}/${name}`)};
    }};
  }

  const db = {
    collection,
    runTransaction(work) {
      const result = lastTransaction.then(async () => {
        const pending = new Map();
        const value = await work({
          async get(ref) {
            assert.equal(pending.size, 0, 'transaction reads must precede writes');
            return {exists: rows.has(ref.path), data: () => rows.get(ref.path)};
          },
          create(ref, data) {
            assert.equal(rows.has(ref.path), false);
            pending.set(ref.path, data);
          },
          set(ref, data) { pending.set(ref.path, data); },
        });
        if (rejectCommit) throw new Error('Synthetic write failure');
        for (const [path, data] of pending) rows.set(path, data);
        return value;
      });
      lastTransaction = result.catch(() => {});
      return result;
    },
  };

  return {
    rows,
    deps: {db, now: () => NOW, serverTimestamp: () => timestamp},
    failCommit(value) { rejectCommit = value; },
    list(collectionName) {
      return [...rows].filter(([path]) => path.startsWith(`${collectionName}/`));
    },
  };
}

function call(deps, data = baseInput, uid = 'student') {
  return handleReportSessionChatMessage({data, auth: {uid, token: {admin: true}}}, deps);
}

function termsAgreements(...uids) {
  return Object.fromEntries(uids.map((uid) => [`users/${uid}/agreements/sessionChat`, {
    version: 1,
  }]));
}

test('the actual participants may report the other sender in either chat path', async () => {
  const ordinaryMessage = {senderUid: 'assistant', text: 'private text', attachment: 'private link'};
  const fixtures = {
    ...termsAgreements('student', 'verifier'),
    [ORDINARY]: {studentUid: 'student', assistantUid: 'assistant'},
    [`${ORDINARY}/messages/message-1`]: ordinaryMessage,
    [COMPETITION]: {studentId: 'student', verifierId: 'verifier'},
    [`${COMPETITION}/messages/message-1`]: {senderUid: 'student'},
  };
  const state = harness(fixtures);
  assert.deepEqual(await call(state.deps), {status: 'received'});
  assert.deepEqual(await call(state.deps, {...baseInput, competitionId: 'comp-1'}, 'verifier'), {
    status: 'received',
  });
  const reports = state.list('sessionChatReports');
  assert.equal(reports.length, 2);
  assert.match(reports[0][0], /^sessionChatReports\/[a-f0-9]{64}$/);
  assert.deepEqual(reports[0][1], {
    reporterUid: 'student', senderUid: 'assistant', reason: 'harassment',
    messagePath: `${ORDINARY}/messages/message-1`, status: 'received', reportedAt: timestamp,
  });
  assert.equal(reports[1][1].messagePath, `${COMPETITION}/messages/message-1`);
  assert.equal(reports[1][1].senderUid, 'student');
  assert.deepEqual(state.rows.get(`${ORDINARY}/messages/message-1`), ordinaryMessage);
});

test('rejects unauthenticated, nonparticipant, self and missing-sender reports', async () => {
  const state = harness({
    ...termsAgreements('student', 'assistant', 'stranger', 'creator', 'admin-both', 'admin-claim', 'admin-role'),
    [ORDINARY]: {studentUid: 'student', assistantUid: 'assistant'},
    [`${ORDINARY}/messages/message-1`]: {senderUid: 'student'},
    [`${ORDINARY}/messages/blank`]: {senderUid: ''},
    'competitions/comp-1': {creatorId: 'creator'},
    'users/admin-both': {role: 'admin'},
    'users/admin-role': {role: 'admin'},
    [COMPETITION]: {studentId: 'student', verifierId: 'verifier'},
    [`${COMPETITION}/messages/message-1`]: {senderUid: 'student'},
  });
  await assert.rejects(handleReportSessionChatMessage({data: baseInput}, state.deps), {code: 'unauthenticated'});
  for (const [data, uid] of [
    [baseInput, 'stranger'], [baseInput, 'student'],
    [{...baseInput, messageId: 'missing'}, 'assistant'],
    [{...baseInput, messageId: 'blank'}, 'student'],
    [{...baseInput, sessionId: 'missing'}, 'student'],
    [{...baseInput, competitionId: 'comp-1'}, 'assistant'],
  ]) {
    await assert.rejects(call(state.deps, data, uid), {code: 'permission-denied'});
  }
  assert.deepEqual(state.list('sessionChatReports'), []);
  assert.deepEqual(state.list('serverRateLimits'), []);
});

test('competition creator and fully verified admins can report both chat types only when authorized', async () => {
  const state = harness({
    ...termsAgreements('creator', 'admin-both', 'admin-claim', 'admin-role'),
    [ORDINARY]: {studentUid: 'student', assistantUid: 'assistant'},
    [`${ORDINARY}/messages/message-1`]: {senderUid: 'assistant'},
    'competitions/comp-1': {creatorId: 'creator'},
    [COMPETITION]: {studentId: 'student', verifierId: 'verifier'},
    [`${COMPETITION}/messages/message-1`]: {senderUid: 'verifier'},
    'users/admin-both': {role: 'admin'},
    'users/admin-role': {role: 'admin'},
  });
  assert.deepEqual(await call(state.deps, {...baseInput, competitionId: 'comp-1'}, 'creator'), {status: 'received'});
  assert.deepEqual(await call(state.deps, baseInput, 'admin-both'), {status: 'received'});
  assert.deepEqual(await call(state.deps, {...baseInput, competitionId: 'comp-1'}, 'admin-both'), {status: 'received'});
  await assert.rejects(handleReportSessionChatMessage({data: baseInput, auth: {uid: 'admin-claim', token: {admin: true}}}, state.deps), {code: 'permission-denied'});
  await assert.rejects(handleReportSessionChatMessage({data: baseInput, auth: {uid: 'admin-role', token: {}}}, state.deps), {code: 'permission-denied'});
  await assert.rejects(call(state.deps, baseInput, 'creator'), {code: 'permission-denied'});
  await assert.rejects(call(state.deps, {...baseInput, competitionId: 'other-comp'}, 'creator'), {code: 'permission-denied'});
});

test('reports require the current accepted chat terms version', async () => {
  const state = harness({
    [ORDINARY]: {studentUid: 'student', assistantUid: 'assistant'},
    [`${ORDINARY}/messages/message-1`]: {senderUid: 'assistant'},
  });
  const path = 'users/student/agreements/sessionChat';
  await assert.rejects(call(state.deps), {code: 'permission-denied'});
  for (const version of [0, 2, '1', null]) {
    state.rows.set(path, {version});
    await assert.rejects(call(state.deps), {code: 'permission-denied'});
  }
  assert.equal(state.list('sessionChatReports').length, 0);
  assert.equal(state.list('serverRateLimits').length, 0);
  state.rows.set(path, {version: 1, acceptedAt: new Date(NOW)});
  assert.deepEqual(await call(state.deps), {status: 'received'});
  assert.equal(state.list('sessionChatReports').length, 1);
  assert.equal(state.list('serverRateLimits')[0][1].tokens, 7);
});

test('rejects unsupported reasons, path aliases, and attempted added fields', async () => {
  const state = harness();
  for (const changes of [
    {reason: 'unrecognized'}, {sessionId: '../x'}, {messageId: '..'}, {competitionId: 'x/y'},
    {competitionId: null}, {messageId: 'x%2Fy'}, {messageId: 'x'.repeat(129)},
    {reporterUid: 'someone-else'}, {text: 'copy of reported content'},
  ]) {
    await assert.rejects(call(state.deps, {...baseInput, ...changes}), {code: 'invalid-argument'});
  }
  assert.equal(state.rows.size, 0);
});

test('concurrent duplicates consume one token; new reports are bounded and not written on quota failure', async () => {
  const messages = Object.fromEntries(Array.from({length: 9}, (_, index) =>
    [`${ORDINARY}/messages/message-${index + 1}`, {senderUid: 'assistant'}],
  ));
  const state = harness({
    ...termsAgreements('student'),
    [ORDINARY]: {studentUid: 'student', assistantUid: 'assistant'},
    ...messages,
  });
  assert.deepEqual(await Promise.all([
    call(state.deps), call(state.deps, {...baseInput, reason: 'other'}),
  ]), [{status: 'received'}, {status: 'received'}]);
  assert.equal(state.list('sessionChatReports').length, 1);
  assert.equal(state.list('sessionChatReports')[0][1].reason, 'harassment');
  assert.equal(state.list('serverRateLimits')[0][1].tokens, 7);

  for (let index = 2; index <= 8; index++) {
    await call(state.deps, {...baseInput, messageId: `message-${index}`});
  }
  await assert.rejects(call(state.deps, {...baseInput, messageId: 'message-9'}), {
    code: 'resource-exhausted', details: {retryAfterSeconds: 900},
  });
  assert.deepEqual(await call(state.deps), {status: 'received'});
  assert.equal(state.list('sessionChatReports').length, 8);
  assert.equal(state.list('serverRateLimits')[0][1].tokens, 0);
});

test('persistence failure leaves the queue and reporting quota untouched', async () => {
  const state = harness({
    ...termsAgreements('student'),
    [ORDINARY]: {studentUid: 'student', assistantUid: 'assistant'},
    [`${ORDINARY}/messages/message-1`]: {senderUid: 'assistant'},
  });
  state.failCommit(true);
  await assert.rejects(call(state.deps), /Synthetic write failure/);
  assert.deepEqual(state.list('sessionChatReports'), []);
  assert.deepEqual(state.list('serverRateLimits'), []);
  state.failCommit(false);
  assert.deepEqual(await call(state.deps), {status: 'received'});
});
