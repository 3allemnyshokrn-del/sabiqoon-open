'use strict';

const {FieldPath, Timestamp} = require('firebase-admin/firestore');
const {classifyProgressCycle} = require('./competition_progress_cycle');

const PAGE_SIZE = 20;

function isPathSegment(value) {
  return typeof value === 'string' && value.length > 0 && value !== '.' && value !== '..' &&
    !value.includes('/') && !/^__.*__$/.test(value);
}

async function classifyVisibleProgress(document, uid, now) {
  const competition = document.data();
  if (!Array.isArray(competition.participants) || !competition.participants.includes(uid)) {
    return 'unverified-membership';
  }
  if (!(competition.endDate instanceof Timestamp) ||
      !['active', 'completed'].includes(competition.status)) return 'unknown-competition-state';
  if (competition.status === 'active' || competition.endDate.toMillis() >= now ||
      competition.renewalState != null || competition.autoExtend === true ||
      competition.recurrenceType === 'weekly_friday') return 'active-or-renewable';

  const progress = await document.ref.collection('progress').doc(uid).get();
  if (!progress.exists) return 'missing-current-progress';
  const data = progress.data();
  if ((data.studentId != null && data.studentId !== uid) ||
      (data.uid != null && data.uid !== uid)) return 'unverified-progress-owner';
  const cycle = classifyProgressCycle(competition, document.id, data);
  if (cycle === 'prior') return 'prior-cycle-progress';
  if (cycle === 'ambiguous') return 'unverified-progress-cycle';
  return 'visible-current-progress';
}

// Investigates only the known current roster. Until locator coverage and
// write fencing are established, even its final page is explicitly blocked.
async function inspectCurrentCompetitionProgress(db, uid, {after = null, now = Date.now()} = {}) {
  if (!isPathSegment(uid) || (after !== null && !isPathSegment(after)) || !Number.isFinite(now)) {
    throw new Error('Invalid competition cleanup discovery request.');
  }
  let query = db.collection('competitions').where('participants', 'array-contains', uid)
    .orderBy(FieldPath.documentId()).limit(PAGE_SIZE + 1);
  if (after !== null) query = query.startAfter(after);
  const result = await query.get();
  const page = result.docs.slice(0, PAGE_SIZE);
  const matches = await Promise.all(page.map(async (document) => ({
    competitionId: document.id,
    state: await classifyVisibleProgress(document, uid, now),
  })));
  return {
    status: 'blocked',
    reason: 'incomplete-competition-locator-and-write-fence',
    nextAfter: result.docs.length > PAGE_SIZE ? page.at(-1).id : null,
    matches,
  };
}

module.exports = {inspectCurrentCompetitionProgress};
