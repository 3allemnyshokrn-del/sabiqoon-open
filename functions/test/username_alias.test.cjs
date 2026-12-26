'use strict';

const assert = require('node:assert/strict');
const {test} = require('node:test');
const {punycodeEncode, usernameAliasEmail, usernameAliasLocalPart} = require('../username_alias');

test('Punycode matches RFC 3492 and the reference values the client uses', () => {
  // RFC 3492, section 7.1 (A): Arabic (Egyptian).
  assert.equal(
    punycodeEncode('\u0644\u064A\u0647\u0645\u0627\u0628\u062A\u0643\u0644\u0645\u0648\u0634\u0639\u0631\u0628\u064A\u061F'),
    'egbpdaj6bu4bxfgehfvwxn',
  );
  assert.equal(punycodeEncode('سابقون'), 'mgbc5a0dual');
  assert.equal(punycodeEncode('سابقون2'), '2-ymcd6b9dyan');
  assert.equal(punycodeEncode('أحمد.علي_1'), '._1-6ye4cm5e8df8c');
});

test('ASCII usernames keep their existing alias; others get an xn-- alias', () => {
  assert.equal(usernameAliasLocalPart('member.one'), 'member.one');
  assert.equal(usernameAliasEmail('member'), 'member@users.sabiqoon.web.app');
  assert.equal(usernameAliasEmail('سابقون'), 'xn--mgbc5a0dual@users.sabiqoon.web.app');
  assert.equal(usernameAliasLocalPart('سابقون2'), 'xn--2-ymcd6b9dyan');
});

test('the username rule matches the app rule', () => {
  const {isValidUsername} = require('../username_alias');
  for (const ok of ['سابقون', 'سابقون2', 'member.one', 'أحمد_علي', 'a-b', 'محمد-٣']) {
    assert.equal(isValidUsername(ok), true, ok);
  }
  for (const bad of ['سَابِقون', 'سابـقون', 'name!', '.name', 'name.', 'a..b', 'xn--abc', 'a+b', 'a'.repeat(65), '']) {
    assert.equal(isValidUsername(bad), false, bad);
  }
});
