'use strict';

const functions = require('firebase-functions/v1');
const admin = require('./firebase_admin_compat');
const { FieldValue: AdminFieldValue } = require('firebase-admin/firestore');

const { activeProgressCycleId, classifyProgressCycle, ambiguousCycleDetails } = require('./competition_progress_cycle');
const { deletionFenceRef } = require('./account_deletion_fence');
const { progressOwnerMatches, writeCompetitionProgressLocator } = require('./account_deletion_locator');

function createHttpsError(code, message, details) {
  if (functions.https && typeof functions.https.HttpsError === 'function') {
    return new functions.https.HttpsError(code, message, details);
  }
  const error = new Error(message);
  error.code = code;
  error.details = details;
  return error;
}

function timestampMillis(value) {
  let millis;
  if (value instanceof Date) {
    millis = value.getTime();
  } else if (typeof value?.toMillis === 'function') {
    millis = value.toMillis();
  }
  return Number.isFinite(millis) ? millis : null;
}

function validateInput(data) {
  const allowed = new Set([
    'competitionId',
    'page',
    'isVocalRead',
    'expectedCycleId',
  ]);
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw createHttpsError('invalid-argument', 'Payload must be an object');
  }
  if (Object.keys(data).some((key) => !allowed.has(key))) {
    throw createHttpsError('invalid-argument', 'Payload contains unsupported fields');
  }
  if (
    typeof data.competitionId !== 'string' ||
    data.competitionId.length < 1 ||
    data.competitionId.length > 128 ||
    data.competitionId.includes('/')
  ) {
    throw createHttpsError('invalid-argument', 'competitionId is invalid');
  }
  if (!Number.isSafeInteger(data.page)) {
    throw createHttpsError('invalid-argument', 'page must be an integer');
  }
  if (typeof data.isVocalRead !== 'boolean') {
    throw createHttpsError('invalid-argument', 'isVocalRead must be a boolean');
  }
  if (
    !Object.prototype.hasOwnProperty.call(data, 'expectedCycleId') ||
    (data.expectedCycleId !== null && typeof data.expectedCycleId !== 'string')
  ) {
    throw createHttpsError('invalid-argument', 'expectedCycleId must be a string or null');
  }
}

async function handleRecordCompetitionReading(data, context, deps = {}) {
  const actor = context && context.auth ? context.auth.uid : null;
  if (!actor) {
    throw createHttpsError('unauthenticated', 'User must be authenticated');
  }
  validateInput(data);

  const db = deps.db || admin.firestore();
  const FieldValue = deps.FieldValue || AdminFieldValue;
  const serverTimestamp = deps.serverTimestamp || (() => FieldValue.serverTimestamp());
  const competitionRef = db.collection('competitions').doc(data.competitionId);
  const progressRef = competitionRef.collection('progress').doc(actor);

  return db.runTransaction(async (transaction) => {
    // All transaction reads precede every write.
    const competitionSnapshot = await transaction.get(competitionRef);
    if (!competitionSnapshot.exists) {
      throw createHttpsError('not-found', 'Competition was not found');
    }
    const competition = competitionSnapshot.data() || {};
    if (competition.type !== 'recitation') {
      throw createHttpsError('failed-precondition', 'Competition is not recitation');
    }
    if (
      competition.status !== 'active' ||
      competition.renewalState != null ||
      competition.isRewarded === true
    ) {
      throw createHttpsError('failed-precondition', 'Competition is not accepting readings');
    }

    const startMillis = timestampMillis(competition.startDate);
    const endMillis = timestampMillis(competition.endDate);
    const nowValue = typeof deps.now === 'function' ? deps.now() : Date.now();
    const nowMillis = nowValue instanceof Date ? nowValue.getTime() : nowValue;
    if (
      startMillis == null ||
      endMillis == null ||
      !Number.isFinite(nowMillis) ||
      startMillis > endMillis ||
      nowMillis < startMillis ||
      nowMillis > endMillis
    ) {
      throw createHttpsError('failed-precondition', 'Competition is outside its active window');
    }

    const startPage = competition.startPage;
    const endPage = competition.endPage;
    if (
      !Number.isSafeInteger(startPage) ||
      !Number.isSafeInteger(endPage) ||
      startPage < 1 ||
      endPage < startPage ||
      data.page < startPage ||
      data.page > endPage
    ) {
      throw createHttpsError('invalid-argument', 'page is outside the competition range');
    }

    if (!Array.isArray(competition.participants) || !competition.participants.includes(actor)) {
      throw createHttpsError('permission-denied', 'User is not a competition participant');
    }

    const progressSnapshot = await transaction.get(progressRef);
    if (!progressSnapshot.exists) {
      throw createHttpsError('failed-precondition', 'Participant progress is missing');
    }
    const progress = progressSnapshot.data() || {};
    const activeCycleId = activeProgressCycleId(competition, data.competitionId);
    if (
      data.expectedCycleId !== null &&
      data.expectedCycleId.length > 0 &&
      data.expectedCycleId !== activeCycleId
    ) {
      return { credited: false };
    }
    const progressCycle = classifyProgressCycle(competition, data.competitionId, progress);
    if (progressCycle === 'ambiguous') {
      throw createHttpsError('failed-precondition', 'ambiguous_progress_cycle', ambiguousCycleDetails);
    }
    if (progressCycle === 'prior') {
      throw createHttpsError('failed-precondition', 'cycle_mismatch', {
        cycleId: activeCycleId,
      });
    }

    const currentPages = Array.isArray(progress.completedPages)
      ? progress.completedPages.filter(
        (page) => Number.isSafeInteger(page) && page >= startPage && page <= endPage,
      )
      : [];
    const completedSet = new Set(currentPages);
    const credited = !completedSet.has(data.page);
    const needsRankingFields = progress.cycleId !== activeCycleId ||
      !Number.isFinite(progress.rankScore) || !Number.isSafeInteger(progress.completedCount) ||
      !Number.isFinite(timestampMillis(progress.rankTieAt));
    if (!credited && !needsRankingFields) {
      return { credited: false };
    }

    const fence = await transaction.get(deletionFenceRef(db, actor));
    if (fence.exists || !progressOwnerMatches(actor, progress, data.competitionId)) {
      throw createHttpsError('failed-precondition', 'Participant progress is unavailable');
    }

    const totalPages = endPage - startPage + 1;
    const oldPercent = (completedSet.size / totalPages) * 100;
    completedSet.add(data.page);
    const completedPages = [...completedSet].sort((a, b) => a - b);
    const completedCount = completedPages.length;
    const newPercent = (completedCount / totalPages) * 100;
    const currentVocal = typeof progress.vocalPagesCount === 'number' &&
      Number.isFinite(progress.vocalPagesCount)
      ? Math.trunc(progress.vocalPagesCount)
      : 0;
    const currentVisual = typeof progress.visualPagesCount === 'number' &&
      Number.isFinite(progress.visualPagesCount)
      ? Math.trunc(progress.visualPagesCount)
      : 0;

    const rankingUpdate = {
      completedPages,
      progressPercent: newPercent,
      rankScore: newPercent,
      completedCount,
      cycleId: activeCycleId,
    };
    writeCompetitionProgressLocator(transaction, db, actor, progressRef);
    if (!credited) {
      const priorTie = [progress.rankTieAt, progress.lastUpdated]
        .find((value) => Number.isFinite(timestampMillis(value)));
      transaction.update(progressRef, {
        ...rankingUpdate,
        rankTieAt: priorTie || serverTimestamp(),
      });
      return { credited: false };
    }

    transaction.update(progressRef, {
      ...rankingUpdate,
      rankTieAt: serverTimestamp(),
      lastUpdated: serverTimestamp(),
      lastReadingType: data.isVocalRead ? 'vocal' : 'visual',
      vocalPagesCount: data.isVocalRead ? currentVocal + 1 : currentVocal,
      visualPagesCount: data.isVocalRead ? currentVisual : currentVisual + 1,
    });
    return {
      credited: true,
      didBecomeComplete: oldPercent < 100 && newPercent >= 100,
      newPercent,
      completedCount,
    };
  });
}

const recordCompetitionReading = functions
  .region('us-central1')
  .https.onCall((data, context) => handleRecordCompetitionReading(data, context));

module.exports = {
  recordCompetitionReading,
  handleRecordCompetitionReading,
};
