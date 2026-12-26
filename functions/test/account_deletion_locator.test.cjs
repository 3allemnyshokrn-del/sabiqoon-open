'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {progressOwnerMatches, writeCompetitionProgressLocator} = require('../account_deletion_locator');

function ref(path = '') {
  return {
    path,
    collection(name) { return ref(path ? `${path}/${name}` : name); },
    doc(id) { return ref(`${path}/${id}`); },
  };
}

test('locator keys are stable and only valid current and archive paths are represented', () => {
  const writes = new Map();
  const transaction = {set(target, data) { writes.set(target.path, data); }};
  const db = ref();
  const current = ref('competitions/comp/progress/student');
  const archive = ref('competitions/comp/cycles/cycle/progress/student');
  writeCompetitionProgressLocator(transaction, db, 'student', current);
  writeCompetitionProgressLocator(transaction, db, 'student', archive);
  writeCompetitionProgressLocator(transaction, db, 'student', current);
  assert.equal(writes.size, 2);
  assert.deepEqual([...writes.values()], [
    {type: 'competition-progress', competitionId: 'comp'},
    {type: 'competition-archived-progress', competitionId: 'comp', cycleId: 'cycle'},
  ]);
  for (const [uid, path] of [
    ['student', 'competitions/comp/progress/peer'],
    ['student', 'competitions/comp/cycles/../progress/student'],
    ['student', 'competitions/comp/tadabburCycles/cycle/progress/student'],
    ['student', 'other/comp/progress/student'],
    ['student', 'competitions/comp/progress/student/sub/doc'],
  ]) {
    assert.throws(() => writeCompetitionProgressLocator(transaction, db, uid, ref(path)),
      /Invalid competition progress locator path/);
  }
  assert.equal(writes.size, 2);
});

test('supports path-owned legacy progress and rejects conflicting ownership or competition', () => {
  assert.equal(progressOwnerMatches('student', {}, 'comp'), true);
  assert.equal(progressOwnerMatches('student', { studentId: 'student', uid: 'student', competitionId: 'comp' }, 'comp'), true);
  assert.equal(progressOwnerMatches('student', { studentId: 'peer' }, 'comp'), false);
  assert.equal(progressOwnerMatches('student', { studentUid: 'peer' }, 'comp'), false);
  assert.equal(progressOwnerMatches('student', { studentId: 'student', uid: 'peer' }, 'comp'), false);
  assert.equal(progressOwnerMatches('student', { competitionId: 'other' }, 'comp'), false);
});
