'use strict';

const assert = require('node:assert/strict');
const {test} = require('node:test');
const {inspectLegacyCompetitionInventoryPage: inspect} =
  require('../account_deletion_competition_legacy_inventory');

const databasePath = 'projects/test-inventory/databases/(default)';
const competition = 'competitions/competition';
const archive = `${competition}/cycles/archived`;
const attempts = `${competition}/tadabburCycles/tadabbur/attempts`;
const current = {type: 'current-progress', competitionId: 'competition'};
const prior = {...current, type: 'prior-progress', cycleId: 'archived'};
const parents = {...current, type: 'attempt-parent', cycleId: 'tadabbur'};
const pages = {...parents, type: 'attempt-page', uid: 'account'};
const name = (path) => `${databasePath}/documents/${path}`;
const string = (stringValue) => ({stringValue});
const missing = (path) => ({name: name(path)});
const doc = (path, fields = {}) => ({
  ...missing(path), createTime: {seconds: '1'}, updateTime: {seconds: '1'}, fields,
});

function fixture(...responses) {
  const calls = [];
  const documentApi = {
    async listDocuments(request, options) {
      assert.deepEqual(options, {autoPaginate: false});
      assert.ok(calls.length < responses.length);
      calls.push(request);
      return responses[calls.length - 1];
    },
  };
  return {calls, deps: {databasePath, documentApi}};
}

test('scans one bounded page per call and follows only the Firestore page token', async () => {
  const first = doc(`${competition}/progress/account`);
  const {calls, deps} = fixture(
    [[first], {pageToken: 'opaque-one', parent: 'unused'}],
    [[], {pageToken: 'opaque-two'}],
    [[], null],
  );
  const result = await inspect(deps, current);
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0], {
    parent: name(competition), collectionId: 'progress', pageSize: 25, showMissing: true,
    mask: {fieldPaths: ['studentId', 'uid', 'competitionId', 'cycleId', 'pageNumber']},
  });
  assert.deepEqual(result.findings, [
    {type: 'current-progress', path: `${competition}/progress/account`, state: 'candidate'},
  ]);
  const replayable = JSON.parse(JSON.stringify(result.nextCursor));
  await assert.rejects(inspect(deps, prior, replayable), /Invalid competition inventory cursor/);
  assert.equal(calls.length, 1);
  const partial = await inspect(deps, current, replayable);
  assert.deepEqual(calls[1], {...calls[0], pageToken: 'opaque-one'});
  assert.deepEqual(partial.findings, []);
  const terminal = await inspect(deps, current, partial.nextCursor);
  assert.deepEqual(calls[2], {...calls[0], pageToken: 'opaque-two'});
  assert.deepEqual(terminal, {status: 'inspected', findings: [], nextCursor: null});
});

test('reports conflicts for progress ownership, cycle mismatch and a missing leaf', async () => {
  const {calls, deps} = fixture([[
    doc(`${archive}/progress/legacy`),
    doc(`${archive}/progress/account`, {studentId: string('account'), uid: string('other')}),
    doc(`${archive}/progress/other`, {cycleId: string('wrong-cycle')}),
    missing(`${archive}/progress/orphan-parent`),
  ], null]);
  const result = await inspect(deps, prior);
  assert.equal(calls[0].parent, name(archive));
  assert.equal(result.status, 'conflicts');
  assert.deepEqual(result.findings.map(({type, state, reason}) => [type, state, reason]), [
    ['prior-progress', 'candidate', undefined],
    ['prior-progress', 'conflict', 'unverified-owner'],
    ['prior-progress', 'conflict', 'unverified-cycle'],
    ['prior-progress', 'conflict', 'missing-leaf-document'],
  ]);
});

test('exposes absent attempt parents for traversal and verifies each page against its exact path', async () => {
  const owner = {
    uid: string('account'), competitionId: string('competition'), cycleId: string('tadabbur'),
  };
  const {calls, deps} = fixture(
    [[missing(`${attempts}/account`), doc(`${attempts}/present`)], null],
    [[
      doc(`${attempts}/account/pages/604`, {...owner, pageNumber: {integerValue: '604'}}),
      doc(`${attempts}/account/pages/1`, {pageNumber: {integerValue: '1'}}),
      doc(`${attempts}/account/pages/02`, {...owner, pageNumber: {integerValue: '2'}}),
      doc(`${attempts}/account/pages/2`, {...owner, pageNumber: {integerValue: '3'}}),
      doc(`${attempts}/account/pages/3`, {
        ...owner, competitionId: string('foreign'), pageNumber: {integerValue: 3},
      }),
    ], null],
  );
  const parentPage = await inspect(deps, parents);
  assert.equal(calls[0].collectionId, 'attempts');
  assert.deepEqual(parentPage.findings.map(({state, parentExists}) => [state, parentExists]), [
    ['traverse-attempt-pages', false],
    ['traverse-attempt-pages', true],
  ]);
  const attemptPage = await inspect(deps, pages);
  assert.equal(calls[1].parent, name(`${attempts}/account`));
  assert.equal(calls[1].collectionId, 'pages');
  assert.equal(attemptPage.status, 'conflicts');
  assert.deepEqual(attemptPage.findings.map(({state, reason}) => [state, reason]), [
    ['candidate', undefined],
    ['conflict', 'unverified-owner'],
    ['conflict', 'unverified-page'],
    ['conflict', 'unverified-page'],
    ['conflict', 'unverified-competition'],
  ]);
});

test('traverses missing competition and cycle ancestors into exact inventory resources', async () => {
  const root = {type: 'competition-root'};
  const {calls, deps} = fixture(
    [[missing(competition), doc('competitions/other')], {pageToken: 'next-competitions'}],
    [[missing(archive)], null],
    [[missing(`competitions/competition/tadabburCycles/tadabbur`)], null],
    [[], null],
  );
  const page = await inspect(deps, root);
  assert.equal(calls[0].parent, `${databasePath}/documents`);
  assert.equal(calls[0].collectionId, 'competitions');
  assert.equal(calls[0].showMissing, true);
  assert.deepEqual(page.findings.map(({state, parentExists}) => [state, parentExists]), [
    ['traverse-ancestor', false], ['traverse-ancestor', true],
  ]);
  const {nextResources} = page.findings[0];
  assert.deepEqual(nextResources, [
    current, {type: 'standard-cycle-root', competitionId: 'competition'},
    {type: 'tadabbur-cycle-root', competitionId: 'competition'},
  ]);
  await assert.rejects(inspect(deps, nextResources[1], page.nextCursor), /inventory cursor/);
  const standard = await inspect(deps, nextResources[1]);
  const tadabbur = await inspect(deps, nextResources[2]);
  assert.deepEqual(standard.findings.map(({nextResources}) => nextResources), [[prior]]);
  assert.deepEqual(tadabbur.findings.map(({nextResources}) => nextResources), [[parents]]);
  await inspect(deps, root, page.nextCursor);
  assert.deepEqual(calls.map((call) => call.collectionId), [
    'competitions', 'cycles', 'tadabburCycles', 'competitions',
  ]);
  assert.equal(calls[3].pageToken, 'next-competitions');
});

test('rejects invalid scopes before reading and rejects foreign or malformed listings', async () => {
  const valid = doc(`${competition}/progress/account`);
  const {calls, deps} = fixture(
    [[doc(`${competition}/progress/account/sub/nested`)], null],
    [[doc(`${competition}/progress/account`), valid], null],
    [Array(26).fill(valid), null],
    [[], {pageToken: 'x'.repeat(8193)}],
    [[], {pageToken: 'repeat'}],
    [[], {pageToken: 'repeat'}],
  );
  for (const resource of [
    {...current, type: 'answer-keys'},
    {...current, type: 'competition-root'},
    {...prior, type: 'standard-cycle-root'},
    {...current, competitionId: '../foreign'},
    {...prior, cycleId: '__reserved__'},
    {...pages, uid: 'account/pages'},
    {...current, uid: 'account'},
  ]) {
    await assert.rejects(inspect(deps, resource), /Invalid competition inventory resource/);
  }
  await assert.rejects(inspect({...deps, databasePath: name(competition)}, current),
    /Invalid competition inventory database/);
  await assert.rejects(inspect(deps, current, {scope: 'foreign', token: 'x'}),
    /Invalid competition inventory cursor/);
  assert.equal(calls.length, 0);
  await assert.rejects(inspect(deps, current), /Unexpected competition inventory document path/);
  await assert.rejects(inspect(deps, current), /Unexpected competition inventory document path/);
  await assert.rejects(inspect(deps, current), /Invalid competition inventory page/);
  await assert.rejects(inspect(deps, current), /Invalid competition inventory continuation/);
  const partial = await inspect(deps, current);
  await assert.rejects(inspect(deps, current, partial.nextCursor), /Invalid competition inventory continuation/);
});

test('suppresses upstream error details that can include private document addresses', async () => {
  const documentApi = {
    async listDocuments() { throw new Error(name(`${attempts}/account`)); },
  };
  await assert.rejects(inspect({databasePath, documentApi}, current), {
    message: 'Competition inventory listing failed.',
  });
});
