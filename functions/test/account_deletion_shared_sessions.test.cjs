'use strict';

const assert = require('node:assert/strict');
const {test} = require('node:test');
const {Timestamp} = require('firebase-admin/firestore');
const {advanceOrdinarySessionRedaction} = require('../account_deletion_shared_sessions');

const UID = 'synthetic-deleting-party';
const PEER = 'synthetic-retained-party';
const CREATED_AT = Timestamp.fromMillis(1_800_000_000_000);

function harness(entries) {
  const documents = new Map(Object.entries(entries));
  const writesPerStep = [];
  let failCommit = false;

  function collection(path) {
    return {
      where(field, operator, value) {
        assert.equal(operator, '==');
        assert.equal(value, UID);
        return {limit(size) {
          assert.equal(size, path === 'sessions' ? 1 : 50);
          assert.ok(path === 'sessions' ? ['studentUid', 'assistantUid'].includes(field) : field === 'senderUid');
          return {path, field, value, size};
        }};
      },
    };
  }

  const db = {
    collection,
    async runTransaction(work) {
      const writes = [];
      const result = await work({
        async get(query) {
          assert.equal(writes.length, 0, 'Firestore transactions perform reads before writes');
          const docs = [...documents.entries()].filter(([path, record]) => {
            const prefix = `${query.path}/`;
            return path.startsWith(prefix) && !path.slice(prefix.length).includes('/') &&
              record[query.field] === query.value;
          }).slice(0, query.size).map(([path, record]) => ({
            id: path.split('/').at(-1),
            ref: {path, collection: (name) => collection(`${path}/${name}`)},
            data: () => record,
          }));
          return {docs, empty: docs.length === 0};
        },
        set(ref, value) { writes.push([ref.path, value]); },
      });
      if (failCommit) throw new Error('Synthetic commit conflict');
      for (const [path, value] of writes) documents.set(path, value);
      writesPerStep.push(writes.length);
      return result;
    },
  };
  return {db, documents, writesPerStep, setCommitFailure(value) { failCommit = value; }};
}

test('redacts either role and only their messages, retaining the identifiers that grant peer access', async () => {
  const ownMessages = Object.fromEntries(Array.from({length: 51}, (_, index) =>
    [`sessions/to-assistant/messages/redact-${index}`, {
      senderUid: UID, text: 'Private content', createdAt: CREATED_AT,
      attachment: {downloadUrl: 'personal-attachment'}, legacy: {email: 'private@email.test'},
    }],
  ));
  const peerMessage = {senderUid: PEER, text: 'Peer text', createdAt: CREATED_AT};
  const {db, documents, writesPerStep} = harness({
    ...ownMessages,
    'sessions/to-assistant': {
      studentUid: UID, assistantUid: PEER, status: 'completed',
      message: 'Student note', planId: 'student-plan', assistantResponse: 'accepted',
      startedAt: CREATED_AT, endedAt: CREATED_AT,
      chatActivity: {senderUid: UID, at: CREATED_AT},
      completedBoardDocIds: ['board-42'], totalMistakes: 2,
    },
    'sessions/to-assistant/messages/peer': peerMessage,
    'sessions/to-student': {
      studentUid: PEER, assistantUid: UID, status: 'cancelled', cancelledBy: UID,
      requestId: 'shared-request', planId: 'peer-plan', planType: 'reading',
      segments: [{partId: 5, boardIds: [1, 2]}],
    },
    'sessions/unrelated': {studentUid: 'other-student', assistantUid: 'other-assistant', status: 'completed'},
  });

  let checkpoint;
  for (let step = 0; step < 12; step++) {
    checkpoint = await advanceOrdinarySessionRedaction(db, UID, checkpoint);
    if (checkpoint.stage === 'ordinarySessionsComplete') break;
  }
  assert.deepEqual(checkpoint, {stage: 'ordinarySessionsComplete'});
  assert.deepEqual(writesPerStep.slice(0, 2), [50, 1]);
  assert.deepEqual(documents.get('sessions/to-assistant'), {
    studentUid: '', assistantUid: PEER, status: 'completed', assistantResponse: 'accepted',
    startedAt: CREATED_AT, endedAt: CREATED_AT, completedBoardDocIds: ['board-42'], totalMistakes: 2,
  });
  assert.deepEqual(documents.get('sessions/to-student'), {
    studentUid: PEER, assistantUid: '', status: 'cancelled', planId: 'peer-plan', planType: 'reading',
    segments: [{partId: 5, boardIds: [1, 2]}],
  });
  assert.deepEqual(documents.get('sessions/to-assistant/messages/redact-0'), {
    senderUid: '', text: 'تم حذف الرسالة.', createdAt: CREATED_AT,
  });
  assert.deepEqual(documents.get('sessions/to-assistant/messages/peer'), peerMessage);
  assert.equal(documents.get('sessions/unrelated').studentUid, 'other-student');
});

test('blocks active or ambiguous rows before mutating the session or its messages', async () => {
  const ordinaryRow = {studentUid: UID, assistantUid: PEER, status: 'completed'};
  const validMessage = {senderUid: UID, text: 'private', createdAt: CREATED_AT};
  for (const [overrides, reason] of [
    [{status: 'active'}, 'nonterminal-session'],
    [{notes: 'Unattributed free text'}, 'ambiguous-session-text'],
    [{unexpected: {privateData: UID}}, 'unknown-session-fields'],
    [{assistantUid: UID}, 'unverified-participants'],
    [{assistantUid: ''}, 'unverified-participants'],
    [{segments: [{partId: 1, boardIds: [UID]}]}, 'unverified-history-fields'],
  ]) {
    const session = {...ordinaryRow, ...overrides};
    const {db, documents, writesPerStep} = harness({
      'sessions/session': session, 'sessions/session/messages/message': validMessage,
    });
    const result = await advanceOrdinarySessionRedaction(db, UID);
    assert.deepEqual(result, {stage: 'studentSessions', blocked: reason, sessionId: 'session'});
    assert.deepEqual(writesPerStep, [0]);
    assert.deepEqual(documents.get('sessions/session'), session);
    assert.deepEqual(documents.get('sessions/session/messages/message'), validMessage);
  }
});

test('holds an ambiguous message page and retries a transaction failure without skipping records', async () => {
  const {db, documents, setCommitFailure} = harness({
    'sessions/session': {studentUid: UID, assistantUid: PEER, status: 'cancelled', cancelledBy: PEER},
    'sessions/session/messages/invalid': {senderUid: UID, text: 'private', createdAt: 'unknown'},
    'sessions/session/messages/valid': {senderUid: UID, text: 'private', createdAt: CREATED_AT},
  });
  const blocked = await advanceOrdinarySessionRedaction(db, UID);
  assert.equal(blocked.blocked, 'unverified-message-timestamp');
  assert.equal(documents.get('sessions/session/messages/valid').senderUid, UID);
  documents.set('sessions/session/messages/invalid', {senderUid: UID, createdAt: CREATED_AT});

  setCommitFailure(true);
  await assert.rejects(advanceOrdinarySessionRedaction(db, UID, blocked), /commit conflict/);
  assert.equal(documents.get('sessions/session/messages/valid').senderUid, UID);
  setCommitFailure(false);
  const checkpoint = await advanceOrdinarySessionRedaction(db, UID, blocked);
  assert.equal(documents.get('sessions/session/messages/valid').senderUid, '');
  await advanceOrdinarySessionRedaction(db, UID, checkpoint);
  assert.equal(documents.get('sessions/session').cancelledBy, PEER);
});
