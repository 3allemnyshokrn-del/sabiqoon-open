const assert = require('node:assert/strict');
const test = require('node:test');

const { buildPublicAppConfig, planPublicConfigWrite } = require('../public_app_config');

test('copies only allowlisted fields and reports excluded field names without values', () => {
  const appData = {
    primaryImagesBaseUrl: 'https://images.example.test',
    explanationVersions: { '1': 3 },
    privateAdminNote: 'must not be returned',
    geminiApiKey: 'secret-value',
  };

  const result = buildPublicAppConfig(appData, [
    'primaryImagesBaseUrl',
    'explanationVersions',
    'geminiApiKey',
  ]);

  assert.deepEqual(result.data, {
    primaryImagesBaseUrl: 'https://images.example.test',
    explanationVersions: { '1': 3 },
  });
  assert.deepEqual(result.copied, ['primaryImagesBaseUrl', 'explanationVersions']);
  assert.deepEqual(result.excluded, ['privateAdminNote', 'geminiApiKey']);
  assert.equal(JSON.stringify(result.copied).includes('must not be returned'), false);
  assert.equal(JSON.stringify(result.excluded).includes('secret-value'), false);
});

test('returns empty data for invalid source and supports a Set allowlist', () => {
  assert.deepEqual(buildPublicAppConfig(null, ['field']), {
    data: {},
    copied: [],
    excluded: [],
  });
  assert.deepEqual(buildPublicAppConfig({ field: 1, other: 2 }, new Set(['field'])), {
    data: { field: 1 },
    copied: ['field'],
    excluded: ['other'],
  });
});

test('migration plan keeps missing fields and deletes only non-allowlisted public fields', () => {
  const allowlist = ['primaryImagesBaseUrl', 'explanationVersions'];

  // app_config missing: nothing to write, and no existing allowlisted field is deleted.
  assert.deepEqual(
    planPublicConfigWrite({}, { primaryImagesBaseUrl: 'https://kept.example.test' }, allowlist),
    { data: {}, copied: [], excluded: [], staleFields: [] },
  );

  // Non-allowlisted public fields are reported for deletion by name only.
  const plan = planPublicConfigWrite(
    { primaryImagesBaseUrl: 'https://images.example.test', geminiApiKey: 'secret-value' },
    { primaryImagesBaseUrl: 'old', geminiApiKey: 'leaked-value', legacyField: 1 },
    allowlist,
  );
  assert.deepEqual(plan.data, { primaryImagesBaseUrl: 'https://images.example.test' });
  assert.deepEqual(plan.staleFields, ['geminiApiKey', 'legacyField']);
  assert.equal(JSON.stringify(plan).includes('secret-value'), false);
  assert.equal(JSON.stringify(plan).includes('leaked-value'), false);
});
