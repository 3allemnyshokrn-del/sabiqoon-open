'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {Timestamp} = require('firebase-admin/firestore');
const {recordChatActivity} = require('../session_chat_activity');

function room(status = 'active', fields = null) {
  const data = fields ?? {status, studentUid: 'student', assistantUid: 'assistant'};
  const writes = [];
  const session = {firestore: {runTransaction: (run) => run({
    get: async (ref) => {
      assert.equal(ref, session);
      return {data: () => data};
    },
    update: (ref, patch) => {
      assert.equal(ref, session);
      writes.push(patch);
      Object.assign(data, patch);
    },
  })}};
  const send = (senderUid, createdAt) => recordChatActivity({
    ref: {parent: {parent: session}},
    data: () => ({senderUid, createdAt, text: 'private message'}),
  });
  return {writes, send};
}

test('only sender and commit time survive retries and reordered delivery', async () => {
  const {writes, send} = room();
  const at = new Timestamp(100, 5);
  await send('student', at);
  await send('student', at);
  await send('assistant', new Timestamp(100, 4));
  assert.deepEqual(writes, [{chatActivity: {senderUid: 'student', at}}]);
  const next = new Timestamp(100, 6);
  await send('assistant', next);
  assert.deepEqual(writes[1], {chatActivity: {senderUid: 'assistant', at: next}});
});

test('no marker outside active sessions or for an unknown sender', async () => {
  for (const status of ['completed', 'cancelled', 'pending', 'finalizing', 'active']) {
    const {writes, send} = room(status);
    await send(status === 'active' ? 'other' : 'assistant', Timestamp.now());
    assert.deepEqual(writes, []);
  }
});

test('a competition room marks messages from its studentId and verifierId', async () => {
  const {writes, send} = room('active',
      {status: 'active', studentId: 'student', verifierId: 'assistant'});
  await send('other', new Timestamp(100, 1));
  await send('student', new Timestamp(100, 2));
  await send('assistant', new Timestamp(100, 3));
  assert.deepEqual(writes.map((w) => w.chatActivity.senderUid), ['student', 'assistant']);
});
