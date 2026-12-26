'use strict';

const {createHash} = require('node:crypto');
const {deletionFenceRef} = require('./account_deletion_fence');

function validSegment(value) {
  return typeof value === 'string' && value.length > 0 && value.isWellFormed() &&
    Buffer.byteLength(value, 'utf8') <= 1500 && value.trim() === value &&
    !/[\/\x00-\x1f\x7f]/.test(value) && !/^__.*__$/.test(value) &&
    value !== '.' && value !== '..';
}

function progressOwnerMatches(uid, progress, competitionId) {
  return validSegment(uid) && [progress?.studentId, progress?.studentUid, progress?.uid]
    .every((owner) => owner === undefined || owner === uid) &&
    (progress?.competitionId === undefined || progress.competitionId === competitionId);
}

async function readFencedProgressOwners(transaction, db, uids) {
  if (!uids.every(validSegment)) throw new Error('Invalid competition progress owner.');
  const fences = await Promise.all(uids.map((uid) =>
    transaction.get(deletionFenceRef(db, uid))));
  return new Set(uids.filter((_, index) => fences[index].exists));
}

// Callers establish ownership and read the fence before staging this write.
// Store identifiers for two exact path types, never an arbitrary path.
function writeCompetitionProgressLocator(transaction, db, uid, progressRef) {
  const segments = progressRef.path.split('/');
  const [, competitionId, cycles, cycleId, progress] = segments;
  const current = segments.length === 4 && cycles === 'progress';
  const archived = segments.length === 6 && cycles === 'cycles' &&
    validSegment(cycleId) && progress === 'progress';
  if (segments[0] !== 'competitions' || !validSegment(competitionId) ||
      !validSegment(uid) || segments.at(-1) !== uid || !(current || archived)) {
    throw new Error('Invalid competition progress locator path.');
  }

  const type = current ? 'competition-progress' : 'competition-archived-progress';
  const key = createHash('sha256').update(type).update('\0').update(progressRef.path).digest('hex');
  const ref = db.collection('accountDeletionLocators').doc(uid).collection('entries').doc(key);
  transaction.set(ref, {type, competitionId, ...(archived ? {cycleId} : {})});
}

module.exports = {progressOwnerMatches, readFencedProgressOwners, writeCompetitionProgressLocator};
