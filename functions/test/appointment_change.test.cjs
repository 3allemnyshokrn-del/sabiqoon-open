'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {Timestamp} = require('firebase-admin/firestore');
const {changeAppointment} = require('../appointment_change');

function setup() {
  const request = {
    studentUid: 's', claimedBy: 'a', assistantUids: ['a', 'b'],
    scheduledAt: Timestamp.fromMillis(10000), status: 'scheduled_accepted',
  };
  const student = {assistants: ['a', 'b']};
  const notices = new Map();
  const docs = {'recitationRequests/r': request, 'users/s': student};
  const db = {
    collection: name => ({doc: id => name + '/' + id}),
    runTransaction: job => job({
      get: async key => ({exists: key in docs, data: () => docs[key]}),
      update: (key, fields) => Object.assign(docs[key], fields),
      set: (key, value) => notices.set(key, value),
    }),
  };
  const run = (uid, action, at = 20000) => changeAppointment(db, uid,
    {requestId: 'r', original: 10000, at, action}, () => 5000);
  return {request, student, run, notices};
}

test('only a current proposal can move the confirmed appointment', async () => {
  const {run, request, notices} = setup();
  await run('a', 'propose');
  await run('a', 'propose');
  assert.equal(notices.size, 1);
  assert.equal([...notices.values()][0].recipientUid, 's');
  await run('a', 'propose', 30000);
  await assert.rejects(run('s', 'accept'), {code: 'failed-precondition'});
  assert.equal(request.scheduledAt.toMillis(), 10000);
  await run('s', 'accept', 30000);
  assert.equal(request.scheduledAt.toMillis(), 30000);
  assert.deepEqual([...notices.values()].map(n => n.recipientUid), ['s', 'a']);
  await assert.rejects(run('a', 'cancel'), {code: 'failed-precondition'});
});

test('only the matched parties may act in their own roles', async () => {
  const {run, student} = setup();
  await assert.rejects(run(null, 'accept'), {code: 'unauthenticated'});
  for (const [uid, action] of [['s', 'propose'], ['a', 'accept'], ['b', 'cancel'], ['b', 'propose']]) {
    await assert.rejects(run(uid, action), {code: 'permission-denied'});
  }
  await assert.rejects(run('a', 'propose', 4000), {code: 'invalid-argument'});
  student.assistants = [];
  await assert.rejects(run('a', 'propose'), {code: 'permission-denied'});
});

test('cancellation prevents a racing acceptance', async () => {
  const {run, request} = setup();
  await run('a', 'propose');
  await run('a', 'cancel');
  assert.equal(request.status, 'cancelled');
  await assert.rejects(run('s', 'accept'), {code: 'permission-denied'});
});
