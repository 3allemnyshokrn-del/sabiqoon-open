const functions = require('firebase-functions/v1');
const { activeProgressCycleId, classifyProgressCycle, ambiguousCycleDetails } = require('./competition_progress_cycle');
const { deletionFenceRef } = require('./account_deletion_fence');
const { progressOwnerMatches, writeCompetitionProgressLocator } = require('./account_deletion_locator');
const { hasCompleteRanking, RANKING_BACKFILL_REQUIRED } = require('./competition_ranking');

function fail(code, message, details) {
  if (functions.https && typeof functions.https.HttpsError === 'function') {
    return new functions.https.HttpsError(code, message, details);
  }
  const error = new Error(message);
  error.code = code;
  error.details = details;
  return error;
}

function requiredActor(context) {
  const actor = context?.auth?.uid;
  if (!actor) throw fail('unauthenticated', 'تسجيل الدخول مطلوب.');
  return actor;
}

function requiredCompetitionId(data) {
  const id = typeof data?.competitionId === 'string' ? data.competitionId.trim() : '';
  if (!id || id.includes('/') || id.length > 150) {
    throw fail('invalid-argument', 'معرّف المنافسة غير صالح.');
  }
  return id;
}

function millis(value) {
  if (value && typeof value.toMillis === 'function') return value.toMillis();
  if (value && typeof value.toDate === 'function') return value.toDate().getTime();
  if (value instanceof Date) return value.getTime();
  if (typeof value === 'number') return value;
  return Number.NaN;
}

async function endedCycleRef(transaction, competitionRef, priorCycleId, activeCycleId, now) {
  if (typeof priorCycleId !== 'string' || !priorCycleId.trim() ||
      priorCycleId.includes('/') || priorCycleId === activeCycleId) return null;

  const ref = competitionRef.collection('cycles').doc(priorCycleId);
  const snapshot = await transaction.get(ref);
  const cycle = snapshot.data();
  const endAt = millis(cycle?.endDate);
  return cycle?.cycleId === priorCycleId && Number.isFinite(endAt) && endAt < now
    ? ref
    : null;
}

async function handleReactivateCompetition(data, context, deps = {}) {
  const actor = requiredActor(context);
  const competitionId = requiredCompetitionId(data);
  const requestId = typeof data?.requestId === 'string' ? data.requestId.trim() : '';
  if (!/^[A-Za-z0-9_-]{16,100}$/.test(requestId)) {
    throw fail('invalid-argument', 'معرّف طلب إعادة التفعيل غير صالح.');
  }
  const db = deps.db;
  if (!db) throw new Error('Database dependency is not configured.');
  const now = typeof deps.now === 'function' ? deps.now() : (deps.now ?? Date.now());
  const graceMs = deps.graceMs ?? (2 * 60 * 60 * 1000);
  const stamp = deps.timestampFromMillis || ((value) => new Date(value));
  const serverTimestamp = deps.serverTimestamp || (() => new Date(now));
  const fieldValue = deps.FieldValue || { delete: () => '__DELETE_FIELD__' };
  const competitionRef = db.collection('competitions').doc(competitionId);
  const requestRef = competitionRef.collection('reactivationRequests').doc(requestId);
  const profileRef = db.collection('users').doc(actor);

  return db.runTransaction(async (transaction) => {
    const [requestSnapshot, competitionSnapshot] = await Promise.all([
      transaction.get(requestRef),
      transaction.get(competitionRef),
    ]);
    if (requestSnapshot.exists) {
      const prior = requestSnapshot.data() || {};
      if (prior.actor !== actor || prior.competitionId !== competitionId) {
        throw fail('permission-denied', 'معرّف الطلب مستخدم لعملية أخرى.');
      }
      return { success: true, idempotent: true, cycleId: prior.cycleId };
    }
    if (!competitionSnapshot.exists) throw fail('not-found', 'المنافسة غير موجودة.');
    const competition = competitionSnapshot.data() || {};
    const isAdminClaim = context.auth.token?.admin === true;
    const adminProfile = isAdminClaim ? await transaction.get(profileRef) : null;
    const isAdmin = isAdminClaim && adminProfile?.data()?.role === 'admin';
    const isOriginalAssistantOwner = competition.isGlobal === false &&
      competition.creatorId === actor &&
      (competition.creatorRole == null || competition.creatorRole === 'assistant');
    if (!isAdmin && !isOriginalAssistantOwner) {
      throw fail('permission-denied', 'إعادة التفعيل متاحة للمدير أو لمساعد منشئ المنافسة فقط.');
    }
    if (competition.recurrenceType === 'weekly_friday') {
      throw fail('failed-precondition', 'منافسة الجمعة تتجدد في موعدها تلقائيًا.');
    }
    if (competition.type === 'tadabbur') {
      throw fail('failed-precondition', 'إعادة تفعيل منافسات التدبر تحتاج دورة تدبر جديدة.');
    }
    if (!['hifz', 'recitation'].includes(competition.type)) {
      throw fail('failed-precondition', 'نوع المنافسة لا يدعم إعادة التفعيل.');
    }
    if (competition.renewalState || competition.status === 'finalizing') {
      throw fail('failed-precondition', 'المنافسة ما زالت تنهي دورتها الحالية.');
    }
    const endAt = millis(competition.endDate);
    if (!Number.isFinite(endAt) || endAt + graceMs > now) {
      throw fail('failed-precondition', 'لا يمكن إعادة التفعيل قبل انتهاء المنافسة ومدة الإنهاء.');
    }
    if (!Array.isArray(competition.participants)) {
      throw fail('failed-precondition', 'قائمة المتنافسين غير صالحة.');
    }

    const oldCycleId = activeProgressCycleId(competition, competitionId);
    if (!await hasCompleteRanking((query) => transaction.get(query), competitionRef, competition, {
      finalizing: true,
    })) {
      throw fail('failed-precondition', RANKING_BACKFILL_REQUIRED, {
        reason: RANKING_BACKFILL_REQUIRED,
      });
    }
    const progressQuery = competitionRef.collection('progress')
      .where('cycleId', '==', oldCycleId)
      .where('rankScore', '>', 0)
      .orderBy('rankScore', 'desc')
      .orderBy('completedCount', 'desc')
      .orderBy('rankTieAt', 'asc')
      .limit(3);
    const leaders = await transaction.get(progressQuery);
    const winners = leaders.docs.map((document, index) => {
      const progress = document.data() || {};
      return {
        uid: document.id,
        rank: index + 1,
        completedCount: Number(progress.completedCount) || 0,
        rankScore: Number(progress.rankScore) || 0,
        completedPages: Array.isArray(progress.completedPages)
          ? progress.completedPages.slice(0, 604)
          : [],
      };
    });

    const oldStartAt = millis(competition.startDate);
    const durationDays = Math.max(1, Math.min(365, Number(competition.durationDays) ||
      (Number.isFinite(oldStartAt) ? Math.ceil((endAt - oldStartAt) / 86400000) : 7)));
    const cycleNumber = Math.max(1, Number(competition.cycleNumber) || 1) + 1;
    const cycleId = `${competitionId}-manual-${requestId}`;
    const historyRef = competitionRef.collection('history').doc(requestId);
    const archiveRef = competitionRef.collection('cycles').doc(oldCycleId);
    const archiveSnapshot = await transaction.get(archiveRef);
    if (!archiveSnapshot.exists) {
      transaction.set(archiveRef, {
        cycleId: oldCycleId,
        startDate: competition.startDate || null,
        endDate: competition.endDate,
        archivedAt: serverTimestamp(),
      });
    }
    transaction.set(historyRef, {
      archivedAt: serverTimestamp(),
      cycleId: oldCycleId,
      cycleNumber: Number(competition.cycleNumber) || 1,
      oldStartDate: competition.startDate || null,
      oldEndDate: competition.endDate || null,
      participantCount: competition.participants.length,
      winners,
      reactivatedBy: actor,
    });
    transaction.update(competitionRef, {
      startDate: stamp(now),
      endDate: stamp(now + durationDays * 86400000),
      durationDays,
      cycleId,
      cycleNumber,
      status: 'active',
      isRewarded: false,
      autoExtend: false,
      recurrenceType: fieldValue.delete(),
      recurrenceTimeZone: fieldValue.delete(),
      recurrenceCycleKey: fieldValue.delete(),
      lastReactivatedAt: serverTimestamp(),
      lastReactivatedBy: actor,
    });
    transaction.set(requestRef, {
      actor,
      competitionId,
      cycleId,
      createdAt: serverTimestamp(),
    });
    return { success: true, cycleId, cycleNumber };
  });
}

async function handleResetCompetitionCycleProgress(data, context, deps = {}) {
  const actor = requiredActor(context);
  const competitionId = requiredCompetitionId(data);
  const expectedCycleId = typeof data?.expectedCycleId === 'string'
    ? data.expectedCycleId.trim()
    : '';
  const db = deps.db;
  if (!db) throw new Error('Database dependency is not configured.');
  const now = typeof deps.now === 'function' ? deps.now() : (deps.now ?? Date.now());
  const fieldValue = deps.FieldValue || { serverTimestamp: () => new Date(now) };
  const competitionRef = db.collection('competitions').doc(competitionId);
  const progressRef = competitionRef.collection('progress').doc(actor);

  return db.runTransaction(async (transaction) => {
    const [competitionSnapshot, progressSnapshot] = await Promise.all([
      transaction.get(competitionRef),
      transaction.get(progressRef),
    ]);
    if (!competitionSnapshot.exists) throw fail('not-found', 'المنافسة غير موجودة.');
    const competition = competitionSnapshot.data() || {};
    const cycleId = activeProgressCycleId(competition, competitionId);
    if (expectedCycleId && expectedCycleId !== cycleId) {
      return { success: true, reset: false, cycleChanged: true, cycleId };
    }
    if (competition.type !== 'recitation' || competition.status !== 'active' ||
        competition.renewalState || competition.isRewarded === true ||
        !Array.isArray(competition.participants) || !competition.participants.includes(actor)) {
      throw fail('permission-denied', 'لا يمكن بدء تقدم جديد لهذه المنافسة.');
    }
    const endAt = millis(competition.endDate);
    const startAt = millis(competition.startDate);
    if (!Number.isFinite(startAt) || !Number.isFinite(endAt) || now < startAt || now > endAt) {
      throw fail('failed-precondition', 'المنافسة ليست في وقتها الحالي.');
    }
    const prior = progressSnapshot.exists ? progressSnapshot.data() || {} : null;
    const progressCycle = prior ? classifyProgressCycle(competition, competitionId, prior) : null;
    if (progressCycle === 'current') {
      return { success: true, reset: false, alreadyCurrent: true, cycleId };
    }

    const fence = await transaction.get(deletionFenceRef(db, actor));
    if (fence.exists || !progressOwnerMatches(actor, prior, competitionId)) {
      throw fail('failed-precondition', 'تقدم المشارك غير متاح للتحديث.');
    }
    if (prior) {
      const endedCycle = await endedCycleRef(transaction, competitionRef, prior.cycleId, cycleId, now);
      if (!endedCycle) {
        throw fail('failed-precondition', 'ambiguous_progress_cycle', ambiguousCycleDetails);
      }
      const archiveRef = endedCycle.collection('progress').doc(actor);
      const archive = await transaction.get(archiveRef);
      if (!archive.exists) {
        transaction.set(archiveRef, {
          ...prior,
          archivedAt: fieldValue.serverTimestamp(),
        });
        writeCompetitionProgressLocator(transaction, db, actor, archiveRef);
      }
    }
    transaction.set(progressRef, {
      studentId: actor,
      completedPages: [],
      pendingRecitationPages: [],
      progressPercent: 0,
      rankScore: 0,
      completedCount: 0,
      lastUpdated: fieldValue.serverTimestamp(),
      rank: 1,
      rankTieAt: fieldValue.serverTimestamp(),
      qualityScore: 100,
      qualityScoreAccumulated: 0,
      qualitySessionCount: 0,
      severityAccumulated: {},
      pageScores: {},
      cycleId,
    });
    writeCompetitionProgressLocator(transaction, db, actor, progressRef);
    return { success: true, reset: true, cycleId };
  });
}

module.exports = {
  endedCycleRef,
  handleReactivateCompetition,
  handleResetCompetitionCycleProgress,
};
