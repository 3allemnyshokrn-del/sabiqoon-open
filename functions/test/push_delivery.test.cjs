'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {deliverPush} = require('../push_delivery');

async function run(values, errors = []) {
  const sent = [], deleted = [];
  const docs = values.map((token, i) => ({
    data: () => ({token}),
    updateTime: {seconds: i},
    ref: {delete: async condition => {
      deleted.push([i, condition]);
      if (i === 0) throw new Error('precondition failed');
    }},
  }));
  const db = {
    collection() { return this; },
    doc() { return this; },
    orderBy(field, order) {
      assert.deepEqual([field, order], ['updatedAt', 'desc']);
      return this;
    },
    limit(n) {
      assert.equal(n, 50);
      return {get: async () => ({docs: docs.slice(0, n)})};
    },
  };
  const messaging = {sendEachForMulticast: async message => {
    sent.push(message);
    return {responses: message.tokens.map((_, i) => ({error: errors[i]}))};
  }};
  await deliverPush(db, messaging, 'student', {data: {title: 'test'}});
  return {sent, deleted};
}

test('skips empty and malformed registrations', async () => {
  for (const values of [[], [null, 1, undefined, '', ' ', 'x'.repeat(4097)]]) {
    assert.deepEqual(await run(values), {sent: [], deleted: []});
  }
});

test('sends only the newest 50 and preserves the payload', async () => {
  const values = Array.from({length: 501}, (_, i) => String(i));
  values[0] = 'x'.repeat(4096);
  const {sent} = await run(values);
  assert.deepEqual(sent, [{tokens: values.slice(0, 50), data: {title: 'test'}}]);
});

test('cleans all invalid duplicates by version despite a concurrent refresh', async () => {
  const {sent, deleted} = await run(['a', '', 'b', 'a', 'c', 'd', 'e', 'f'], [
    {code: 'messaging/registration-token-not-registered'},
    {code: 'messaging/server-unavailable'},
    {code: 'messaging/invalid-registration-token'},
    {code: 'messaging/invalid-argument', message: 'Invalid payload'},
    {code: 'messaging/invalid-argument', message: 'The registration token is not a valid FCM registration token'},
  ]);
  assert.deepEqual(sent[0].tokens, ['a', 'b', 'c', 'd', 'e', 'f']);
  assert.deepEqual(deleted, [0, 3, 4, 6].map(i => [i, {lastUpdateTime: {seconds: i}}]));
});
