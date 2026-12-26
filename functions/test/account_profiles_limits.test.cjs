'use strict';

const assert = require('node:assert/strict');
const {test} = require('node:test');
const {callerNetwork, createAccountProfileHandlers} = require('../account_profiles');

const snapshot = {docs: [], exists: false, data: () => undefined};
const ref = {get: async () => snapshot};
const query = {...ref, doc: () => ref, where: () => query, limit: () => query};
const getDb = () => ({collection: () => query});
const check = (address, app) => ({
  data: {username: 'reader'}, app, rawRequest: {headers: {'x-forwarded-for': address}},
});
const tooMany = {code: 'resource-exhausted'};

test('username checks without a valid App Check token are limited per network', async () => {
  const {checkProfileUsername} = createAccountProfileHandlers({getDb});
  for (let i = 0; i < 30; i++) {
    // A made-up leading entry must not give the caller a fresh allowance.
    assert.deepEqual(await checkProfileUsername(check(`10.0.0.${i}, 203.0.113.5`)), {available: true});
  }
  await assert.rejects(async () => checkProfileUsername(check('203.0.113.5')), tooMany);
  assert.deepEqual(await checkProfileUsername(check('203.0.113.6')), {available: true});
  assert.deepEqual(await checkProfileUsername(check('203.0.113.5', {appId: 'app'})), {available: true});
});

test('profile saves without a valid App Check token are limited per account', async () => {
  const {saveAccountProfile} = createAccountProfileHandlers({getDb});
  const save = (uid, app) => async () => saveAccountProfile({data: {operation: 'none'}, app, auth: uid && {uid}});
  for (let i = 0; i < 10; i++) await assert.rejects(save('one'), {code: 'invalid-argument'});
  await assert.rejects(save('one'), tooMany);
  await assert.rejects(save('two'), {code: 'invalid-argument'});
  await assert.rejects(save('one', {appId: 'app'}), {code: 'invalid-argument'});
  await assert.rejects(save(undefined), {code: 'unauthenticated'});
});

test('the limiter receives a digest, never the address', async () => {
  const keys = [];
  const {checkProfileUsername} = createAccountProfileHandlers({getDb, allowCheck: (key) => keys.push(key)});
  await checkProfileUsername(check('203.0.113.5'));
  assert.match(keys[0], /^[0-9a-f]{64}$/);
});

test('the caller network ignores forged entries and groups one IPv6 customer', () => {
  const network = (value, ip) => callerNetwork({headers: {'x-forwarded-for': value}, ip});
  assert.equal(network('1.1.1.1, 203.0.113.5'), '203.0.113.5');
  assert.equal(network('::ffff:203.0.113.5'), '203.0.113.5');
  assert.equal(network('2001:db8:1:2:3:4:5:6'), network('2001:db8:1:2:9::1'));
  assert.notEqual(network('2001:db8:1:2::1'), network('2001:db8:1:3::1'));
  assert.equal(network('2001:db8::1'), network('2001:0db8:0:0:1:2:3:4'));
  assert.notEqual(network('2001:db8::1:0:0:0:1'), network('2001:db8::2:0:0:0:1'));
  assert.equal(network('::1'), '0:0:0:0');
  assert.equal(network('::ffff:cb00:7105'), '203.0.113.5');
  assert.equal(network('::ffff:1:2:3:4:5:6'), network('::ffff:1:2:3:4:5:7'));
  assert.equal(network('2001:db8::1%a:b:c:d:e:f:g:h:i'), network('2001:db8::1'));
  for (const odd of ['', ' ', 'not-an-address', '::', '1:2:3:4:5:6:7::', '64:ff9b::1.2.3.4', 'fe80::1%eth0']) {
    assert.equal(typeof network(odd), 'string');
  }
  assert.equal(network(undefined, '127.0.0.1'), '127.0.0.1');
  assert.equal(callerNetwork(undefined), 'unknown');
});
