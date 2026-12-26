'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {createHash, randomUUID} = require('node:crypto');
const {Timestamp, FieldValue} = require('firebase-admin/firestore');
const {initializeApp, deleteApp} = require('firebase-admin/app');
const {getFirestore} = require('firebase-admin/firestore');
const {handleRequestAccountDeletion, handleCancelAccountDeletion, deletionRequestRef} = require('../account_deletion');
const {handleResetCompetitionCycleProgress} = require('../competition_cycle_commands');
const {openDocumentApi, runDeletionWorker} = require('../account_deletion_worker');

const projectId = 'demo-alsheikh-hifz';
const local = process.env.FIRESTORE_EMULATOR_HOST === '127.0.0.1:18081' &&
  process.env.GCLOUD_PROJECT === projectId;
const minute = 60000;
const grace = 30 * 86400000;

test('deletion lifecycle and peer isolation on demo Firestore', {skip: !local}, async t => {
  const app = initializeApp({projectId}, randomUUID());
  // The scheduler scans an entire database. Isolate it from other emulator suites.
  const database = 'worker-' + randomUUID();
  const db = getFirestore(app, database);
  const documentApi = openDocumentApi(process.env);
  t.after(async () => { await documentApi.close(); await deleteApp(app); });
  const uid = 'worker-' + randomUUID();
  const peer = 'kept-' + randomUUID();
  const competition = 'competitions/' + randomUUID();
  const guest = 'competitions/' + randomUUID();
  const session = 'sessions/' + randomUUID();
  const profile = 'users/' + uid;
  const fence = 'accountDeletionFences/' + uid;
  const request = deletionRequestRef(db, uid);
  const read = async path => (await db.doc(path).get()).data();
  const state = async () => (await request.get()).data();
  let time = 1800000000000;
  const accounts = new Map();
  const calls = [];
  const auth = {
    async getUser(id) {
      if (!accounts.has(id)) throw Object.assign(new Error('gone'), {code: 'auth/user-not-found'});
      return accounts.get(id);
    },
    async updateUser(id, patch) { calls.push('disable'); Object.assign(await this.getUser(id), patch); },
    async revokeRefreshTokens() { calls.push('revoke'); },
    async deleteUser(id) {
      calls.push('delete');
      accounts.delete(id);
      if (id === uid) throw new Error('lost reply');
    },
  };
  const files = new Set(['users/avatars/' + uid + '/main', 'feedbacks/' + uid + '/shot',
    'users/avatars/' + uid + '.png', 'users/avatars/' + peer + '/main', 'feedbacks/feedback_1.png']);
  let fail = true;
  const bucket = {
    file: name => ({name, delete: async () => files.delete(name)}),
    async getFiles({prefix}) {
      if (fail) throw new Error('storage unavailable');
      return [[...files].filter(name => name.startsWith(prefix)).map(this.file)];
    },
  };
  const deps = {db, auth, bucket, documentApi, now: () => time, getUser: id => auth.getUser(id),
    arrayRemove: FieldValue.arrayRemove, databasePath: 'projects/' + projectId + '/databases/' + database};
  const run = (mode = 'live', options = {}) => runDeletionWorker({...deps, ...options}, {
    GCLOUD_PROJECT: projectId, FUNCTIONS_EMULATOR: 'true', ACCOUNT_DELETION_MODE: mode,
    FIRESTORE_EMULATOR_HOST: process.env.FIRESTORE_EMULATOR_HOST,
  });
  async function submit(id) {
    accounts.set(id, {uid: id, metadata: {creationTime: new Date(time - 10000).toUTCString()}});
    const caller = {uid: id, token: {auth_time: time / 1000}};
    await handleRequestAccountDeletion({auth: caller, data: {confirm: true}}, deps);
    return caller;
  }
  const cancelled = await submit('cancel-' + randomUUID());
  const cancelRef = deletionRequestRef(db, cancelled.uid);
  const cancelId = (await cancelRef.get()).data().requestId;
  await handleCancelAccountDeletion({auth: cancelled, data: {requestId: cancelId}}, deps);
  await submit(uid);
  const hash = createHash('sha256').update(uid).digest('hex');
  const student = 'students/' + peer;
  const erased = {
    [profile]: {fullName: 'Private'},
    [profile + '/settings/one']: {personal: true},
    ['students/' + uid + '/evaluations/missing/mistakes/one']: {personal: true},
    ['publicProfiles/' + uid]: {username: 'Private'},
    ['users/' + peer + '/blockedUsers/' + uid]: {blockedAt: Timestamp.now()},
    ['profileUsernames/' + hash]: {uid},
    ['appealLocks/' + uid]: {}, ['appeals/' + uid]: {studentUid: uid},
    ['studyPlans/' + uid]: {studentUid: uid}, ['feedbacks/' + uid]: {userId: uid},
    ['client_incidents/' + uid]: {uid}, ['ai_gateway_events/' + uid]: {uid},
    ['sessionChatReports/' + uid]: {reporterUid: uid},
    ['sessionQualityRecords/' + uid]: {studentUid: uid},
    ['notifications/' + uid]: {senderUid: uid, recipientUid: peer},
    ['notifications/to-' + uid]: {recipientUid: uid},
    ['socialQuotas/p_' + peer + '_' + uid + '_20260801']: {},
    ['feedbacks/flat-' + uid]: {userId: uid,
      imageUrl: 'https://firebasestorage.googleapis.com/v0/b/demo/o/feedbacks%2Ffeedback_1.png?alt=media'},
    ['serverRateLimits/avatar_' + hash]: {},
    ['studentRequests/' + uid]: {assistantUid: uid, studentUid: peer},
    ['recitationRequests/' + uid]: {studentUid: uid, isRecurring: true},
    ['recitationRequests/solo-' + uid]: {studentUid: peer, assistantUids: [uid]},
    ['accountDeletionAvatarUploads/' + uid + '/active/one']: {},
    ['accountDeletionLocators/' + uid + '/entries/one']: {},
    [competition + '/reactivationRequests/one']: {actor: uid},
    [competition + '/invitations/one']: {invitedUid: uid},
    [competition + '/sessions/one/messages/own']: {senderUid: uid},
    [competition + '/tadabburCycles/c/attempts/' + uid + '/pages/1']: {uid},
  };
  const progress = {rank: 2, rankScore: 20, completedCount: 2, cycleId: 'c',
    rankTieAt: Timestamp.fromMillis(time), studentId: uid, avatarUrl: 'private', name: 'Private'};
  const retained = {rank: 1, rankScore: 30, completedCount: 3, cycleId: 'c', studentId: peer};
  const resultPaths = ['/progress/', '/cycles/c/progress/', '/cycles/c/participants/'];
  const peerPaths = ['/evaluations/e', '/evaluations/e/recitation_history/h',
    '/evaluations/e/mistakes/m', '/memorizationProgressEvents/m', '/extraAchievements/x'];
  const shared = 'recitationRequests/shared-' + uid;
  const queued = 'recitationRequests/queued-' + uid;
  const roster = {participants: [uid, peer], participantsCount: 2, status: 'active', type: 'recitation',
    startDate: Timestamp.fromMillis(time), endDate: Timestamp.fromMillis(time + 2 * grace)};
  const batch = db.batch();
  for (const [path, data] of Object.entries({
    ...erased, ['socialQuotas/p_' + uid + '_team_bob_20260801']: {kept: true},
    ['sessionQualityRecords/' + peer]: {studentUid: peer, recordedBy: uid},
    ['users/' + peer]: {students: [uid, 'other'], assistants: [uid, 'other'], badges: ['gold']},
    ['appeals/' + peer]: {resolvedBy: uid, studentUid: peer},
    [shared]: {studentUid: peer, assistantUids: [uid, 'other'], targetAssistantUid: uid,
      claimedBy: uid, assistantName: 'Private', status: 'scheduled_accepted', isRecurring: true},
    [queued]: {studentUid: peer, assistantUids: [uid, 'other'], status: 'open',
      pendingAcceptance: {assistantUid: uid}, queuedAcceptances: [{assistantUid: uid},
        {assistantUid: 'other', assistantName: 'Other', acceptedAt: Timestamp.now()}]},
    [session]: {studentUid: peer, assistantUid: uid, status: 'active', notes: 'Private',
      custom: uid, requestId: 'secret', totalMistakes: 7},
    [session + '/messages/own']: {senderUid: uid, text: 'Private', createdAt: Timestamp.now()},
    [session + '/messages/peer']: {senderUid: peer, text: 'Keep'},
    [competition]: {...roster, creatorId: uid, autoExtend: true, winners: [{uid, rank: 2, email: 'Private'}]},
    [guest]: {...roster, creatorId: peer, designatedAssistantId: uid},
    [guest + '/progress/' + uid]: progress,
    [guest + '/progress/' + peer]: {...progress, studentId: peer},
    [guest + '/history/c']: {winners: [{uid: peer}, {uid}]},
    [competition + '/history/one']: {winners: [{uid: peer}, {uid, fullName: 'Private'}],
      rankings: {[uid]: {rank: 2, photo: 'Private'}}},
    [competition + '/sessions/one']: {studentId: uid, verifierId: peer, status: 'active', notes: 'Private'},
    [competition + '/progress/' + peer]: retained,
    [competition + '/tadabburCycles/c/attempts/' + peer + '/pages/1']: {uid: peer},
  })) batch.set(db.doc(path), data);
  for (const path of resultPaths) batch.set(db.doc(competition + path + uid), progress);
  for (const path of peerPaths) batch.set(db.doc(student + path), {assistantUid: uid, assistantName: 'Private', score: 3});
  for (let i = 0; i < 51; i++) batch.set(db.collection('feedbacks').doc(), {userId: uid});
  await batch.commit();
  time += grace - 1;
  await run();
  time++;
  const initial = await request.get();
  await run('off');
  await runDeletionWorker(deps, {ACCOUNT_DELETION_MODE: 'live', GCLOUD_PROJECT: projectId});
  assert.equal((await run('dry-run'))[2], 1);
  assert.ok(initial.updateTime.isEqual((await request.get()).updateTime));
  assert.equal(await read(fence), undefined);
  assert.deepEqual(calls, []);
  await Promise.all([run(), run()]);
  assert.deepEqual(calls, ['disable', 'revoke']);
  assert.ok(await read(fence));
  assert.equal((await cancelRef.get()).data().status, 'cancelled');
  time += 65 * minute - 1;
  await run();
  assert.ok(await read(profile));
  assert.ok(await read(shared));
  time++;
  await run('live', {steps: 2});
  assert.equal((await state()).checkpoint.stage, 'shared');
  await run();
  const failed = await state();
  assert.equal(failed.checkpoint.inner?.stage, 'avatars', JSON.stringify(failed.checkpoint));
  assert.equal(failed.failures, 1);
  assert.ok(failed.nextRunAt.toMillis() > time);
  await run();
  assert.deepEqual((await state()).checkpoint, failed.checkpoint);
  fail = false;
  time = failed.nextRunAt.toMillis();
  await db.doc('notifications/late-' + uid).set({senderUid: uid});
  await run();
  const intent = await state();
  assert.equal(intent.status, 'finalizing', JSON.stringify(intent.checkpoint));
  assert.equal(intent.pass, 2);
  assert.ok(await read(fence));
  time = intent.nextRunAt.toMillis();
  await run();
  await run();
  assert.deepEqual(calls, ['disable', 'revoke', 'delete']);
  assert.equal(await state(), undefined);
  assert.equal(await read(fence), undefined);
  assert.equal(await read('notifications/late-' + uid), undefined);
  const completions = await db.collection('accountDeletionCompletions').get();
  assert.equal(completions.size, 1);
  assert.deepEqual(Object.keys(completions.docs[0].data()).sort(), ['outcome', 'time']);
  for (const path of Object.keys(erased)) assert.equal(await read(path), undefined, path);
  assert.ok((await db.collection('feedbacks').where('userId', '==', uid).get()).empty);
  assert.deepEqual([...files], ['users/avatars/' + peer + '/main']);
  assert.deepEqual(await read('socialQuotas/p_' + uid + '_team_bob_20260801'), {kept: true});
  assert.deepEqual(await read('users/' + peer), {students: ['other'], assistants: ['other'], badges: ['gold']});
  assert.equal((await read('appeals/' + peer)).resolvedBy, '');
  assert.deepEqual(await read('sessionQualityRecords/' + peer), {studentUid: peer, recordedBy: ''});
  for (const path of peerPaths) assert.deepEqual(await read(student + path),
    {assistantUid: '', assistantName: '', score: 3});
  assert.deepEqual(await read(shared), {studentUid: peer, assistantUids: ['other'], status: 'open',
    targetAssistantUid: null, claimedBy: null, isRecurring: false, sessionId: null, queuedAcceptances: []});
  assert.equal((await read(queued)).pendingAcceptance.assistantUid, 'other');
  assert.deepEqual((await read(queued)).queuedAcceptances, []);
  const history = await read(session);
  assert.equal(history.assistantUid, '');
  assert.equal(history.studentUid, peer);
  assert.equal(history.status, 'cancelled');
  assert.equal(history.totalMistakes, 7);
  for (const key of ['notes', 'custom', 'requestId']) assert.ok(!(key in history));
  assert.equal((await read(session + '/messages/own')).text, 'تم حذف الرسالة.');
  assert.equal((await read(session + '/messages/own')).senderUid, '');
  assert.equal((await read(session + '/messages/peer')).text, 'Keep');
  const comp = await read(competition);
  const alias = comp.creatorId;
  assert.match(alias, /^deleted-[a-f0-9]{32}$/);
  assert.equal(comp.status, 'completed');
  assert.equal(comp.autoExtend, false);
  assert.ok(!comp.isRewarded);
  assert.deepEqual(comp.participants, [peer]);
  assert.deepEqual(comp.winners, [{uid: alias, rank: 2, displayName: 'حساب محذوف'}]);
  for (const path of resultPaths) {
    assert.equal(await read(competition + path + uid), undefined);
    const result = await read(competition + path + alias);
    assert.equal(result.studentId, alias);
    assert.equal(result.name, 'حساب محذوف');
    assert.equal(result.rankScore, 20);
    assert.equal(result.rank, 2);
    assert.equal(result.avatarUrl, undefined);
  }
  assert.deepEqual(await read(competition + '/progress/' + peer), retained);
  assert.deepEqual(await read(competition + '/tadabburCycles/c/attempts/' + peer + '/pages/1'), {uid: peer});
  const archive = await read(competition + '/history/one');
  assert.equal(archive.winners[1].uid, alias);
  assert.equal(archive.winners[0].uid, peer);
  assert.deepEqual(archive.rankings[alias], {rank: 2, displayName: 'حساب محذوف'});
  assert.equal((await read(competition + '/sessions/one')).status, 'cancelled');
  assert.equal((await read(competition + '/sessions/one')).studentId, '');
  assert.equal((await read(guest)).status, 'active');
  assert.equal((await read(guest)).designatedAssistantId, null);
  const tied = (await db.collection(guest + '/progress').orderBy('rankTieAt').get()).docs;
  assert.equal(tied[0].id, peer);
  assert.notEqual(tied[1].id, alias);
  assert.equal((await read(guest + '/history/c')).winners[1].uid, tied[1].id);
  await assert.rejects(handleResetCompetitionCycleProgress({competitionId: guest.split('/')[1]},
    {auth: {uid}}, deps), {code: 'permission-denied'});
  assert.equal(await read(guest + '/progress/' + uid), undefined);

  const replaced = 'replaced-' + randomUUID();
  await submit(replaced);
  accounts.get(replaced).metadata.creationTime = new Date(time + 1000).toUTCString();
  time += grace;
  const bad = deletionRequestRef(db, replaced);
  for (let i = 1; i <= 5; i++) {
    await run();
    const row = (await bad.get()).data();
    assert.equal(row.failures, i);
    time = row.nextRunAt.toMillis();
  }
  assert.equal((await bad.get()).data().status, 'blocked');
  assert.equal(await read('accountDeletionFences/' + replaced), undefined);
  assert.deepEqual(calls, ['disable', 'revoke', 'delete']);

  // Dry-run must report overdue old-app requests although they have no deadline.
  const overdue = db.collection('accountDeletionRequests').doc('old-overdue');
  await overdue.set({uid: 'old-overdue', status: 'pending', requestedAt: Timestamp.fromMillis(time - grace - 1)});
  assert.equal((await run('dry-run'))[3], 1);
  await overdue.delete();

  // A request written by an older app version gets its deadline from the worker.
  const legacy = 'legacy-' + randomUUID();
  accounts.set(legacy, {uid: legacy, metadata: {creationTime: new Date(time - 10000).toUTCString()}});
  const old = deletionRequestRef(db, legacy);
  await old.set({uid: legacy, status: 'pending', requestedAt: Timestamp.fromMillis(time - 5000)});
  await run();
  const normalized = (await old.get()).data();
  assert.equal(normalized.deleteAfter.toMillis(), time - 5000 + grace);
  assert.equal(normalized.status, 'pending');
});
