'use strict';

const assert = require('node:assert/strict');
const {test} = require('node:test');
const {FieldPath, Timestamp} = require('firebase-admin/firestore');
const {inspectCurrentCompetitionProgress} = require('../account_deletion_competition_discovery');

const UID = 'synthetic-account';
const NOW = 1_800_000_000_000;
const TERMINAL = {status: 'completed', endDate: Timestamp.fromMillis(NOW - 1), participants: [UID]};

function fixture(rows) {
  const pointReads = [];
  const cursors = [];
  let cursor = null;
  const query = {
    where(field, operator, uid) {
      assert.deepEqual([field, operator, uid], ['participants', 'array-contains', UID]);
      cursor = null;
      return query;
    },
    orderBy(field) {
      assert.equal(field.isEqual(FieldPath.documentId()), true);
      return query;
    },
    limit(size) { assert.equal(size, 21); return query; },
    startAfter(id) { cursors.push(id); cursor = id; return query; },
    async get() {
      return {docs: rows.filter(({id}) => cursor === null || id > cursor).slice(0, 21)
        .map(({id, competition, progress}) => ({
          id, data: () => competition,
          ref: {collection(name) {
            assert.equal(name, 'progress');
            return {doc(uid) {
              assert.equal(uid, UID);
              return {async get() {
                pointReads.push(id);
                return {exists: progress != null, data: () => progress};
              }};
            }};
          }},
        }))};
    },
  };
  return {pointReads, cursors, db: {collection(name) {
    assert.equal(name, 'competitions');
    return query;
  }}};
}

test('bounded current-roster census replays its cursor and stays blocked at the end', async () => {
  const rows = Array.from({length: 22}, (_, index) => ({
    id: `competition-${String(index).padStart(2, '0')}`,
    competition: TERMINAL,
    progress: {completedPages: [1]},
  }));
  const {db, pointReads, cursors} = fixture(rows);
  const first = await inspectCurrentCompetitionProgress(db, UID, {now: NOW});
  assert.equal(first.matches.length, 20);
  assert.equal(pointReads.length, 20);
  assert.equal(first.nextAfter, 'competition-19');
  assert.equal(first.matches.every((match) => match.state === 'visible-current-progress'), true);

  const next = {after: first.nextAfter, now: NOW};
  const last = await inspectCurrentCompetitionProgress(db, UID, next);
  assert.deepEqual(await inspectCurrentCompetitionProgress(db, UID, next), last);
  assert.deepEqual(cursors, ['competition-19', 'competition-19']);
  assert.deepEqual(last.matches.map((match) => match.competitionId), ['competition-20', 'competition-21']);
  assert.equal(last.nextAfter, null);
  assert.equal(last.status, 'blocked');
  assert.equal(last.reason, 'incomplete-competition-locator-and-write-fence');
});

test('refuses active, renewable, unknown, conflicting, and ambiguous legacy progress', async () => {
  const {db, pointReads} = fixture([
    {id: 'active', competition: {...TERMINAL, status: 'active'}},
    {id: 'conflict', competition: TERMINAL, progress: {studentId: 'different-account'}},
    {id: 'legacy', competition: {...TERMINAL, cycleId: 'renewed', cycleNumber: 2}, progress: {}},
    {id: 'missing', competition: TERMINAL},
    {id: 'prior', competition: {...TERMINAL, cycleId: 'renewed'}, progress: {cycleId: 'old'}},
    {id: 'renewal', competition: {...TERMINAL, renewalState: {phase: 'participants'}}},
    {id: 'unknown', competition: {...TERMINAL, endDate: 'not-a-timestamp'}},
    {id: 'wrong-roster', competition: {...TERMINAL, participants: []}},
  ]);
  const result = await inspectCurrentCompetitionProgress(db, UID, {now: NOW});
  assert.deepEqual(result.matches.map(({state}) => state), [
    'active-or-renewable', 'unverified-progress-owner', 'unverified-progress-cycle',
    'missing-current-progress', 'prior-cycle-progress', 'active-or-renewable',
    'unknown-competition-state', 'unverified-membership',
  ]);
  assert.deepEqual(pointReads, ['conflict', 'legacy', 'missing', 'prior']);
  await assert.rejects(inspectCurrentCompetitionProgress(db, UID, {after: 'other/a'}), /Invalid/);
});

test('empty current roster leaves historical discovery explicitly blocked', async () => {
  const {db, pointReads} = fixture([]);
  assert.deepEqual(await inspectCurrentCompetitionProgress(db, UID, {now: NOW}), {
    status: 'blocked', reason: 'incomplete-competition-locator-and-write-fence', nextAfter: null, matches: [],
  });
  assert.deepEqual(pointReads, []);
});
