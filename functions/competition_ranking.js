const { calculateRankScore } = require('./competition_domain');
const {
  progressOwnerMatches, readFencedProgressOwners, writeCompetitionProgressLocator,
} = require('./account_deletion_locator');
const {
  activeProgressCycleId,
  acceptsCyclelessProgress,
  classifyProgressCycle,
} = require('./competition_progress_cycle');

const RANKING_BACKFILL_REQUIRED = 'ranking-backfill-required';
const COMPETITION_COMPLETION_GRACE_MS = 2 * 60 * 60 * 1000;

function error(code, message) {
  const result = new Error(message);
  result.code = code;
  return result;
}

function countFrom(snapshot) {
  return Number(snapshot.data().count) || 0;
}

function orderedCompetitionProgress(inCycle) {
  return inCycle
    .orderBy('rankScore', 'desc')
    .orderBy('completedCount', 'desc')
    .orderBy('rankTieAt', 'asc');
}

async function hasCompleteRanking(read, competitionRef, competition, { finalizing = false } = {}) {
  const collection = competitionRef.collection('progress');
  const cycleId = activeProgressCycleId(competition, competitionRef.id);
  const inCycle = collection.where('cycleId', '==', cycleId);
  const originalCycle = acceptsCyclelessProgress(competition, competitionRef.id);
  // First-cycle rows can have a missing marker and still be eligible.
  const eligible = originalCycle ? collection : inCycle;
  const counts = [read(eligible.count()), read(orderedCompetitionProgress(inCycle).count())];
  if (finalizing && !originalCycle) {
    // A string inequality excludes absent, null and empty markers. Count
    // explicit prior cycles as known history without making them eligible.
    counts.push(read(collection.count()), read(collection.where('cycleId', '>', '').count()));
  }
  const [total, ranked, stored, marked] = await Promise.all(counts);
  return countFrom(total) === countFrom(ranked) &&
    (stored === undefined || countFrom(stored) === countFrom(marked));
}

function isWeeklyFridayCompetition(competition) {
  return competition?.recurrenceType === 'weekly_friday';
}

function requireInput(data, context) {
  const actor = context?.auth?.uid;
  if (!actor) throw error('unauthenticated', 'تسجيل الدخول مطلوب.');
  const competitionId = typeof data?.competitionId === 'string'
    ? data.competitionId.trim()
    : '';
  if (!competitionId || competitionId.includes('/')) {
    throw error('invalid-argument', 'معرّف المنافسة غير صالح.');
  }
  return { actor, competitionId };
}

async function handleGetCompetitionStanding(data, context, deps = {}) {
  const { actor, competitionId } = requireInput(data, context);
  const db = deps.db;
  if (!db) throw new Error('Database dependency is not configured.');

  const competitionRef = db.collection('competitions').doc(competitionId);
  const competitionSnapshot = await competitionRef.get();
  if (!competitionSnapshot.exists) throw error('not-found', 'المنافسة غير موجودة.');
  const competition = competitionSnapshot.data() || {};
  if (!Array.isArray(competition.participants) || !competition.participants.includes(actor)) {
    throw error('permission-denied', 'يجب أن تكون متنافسًا لعرض ترتيبك.');
  }
  if (competition.renewalState) {
    return { success: true, ready: false, rank: null, reason: 'competition-renewing' };
  }

  const cycleId = activeProgressCycleId(competition, competitionId);
  const progress = await competitionRef.collection('progress').doc(actor).get();
  if (!progress.exists) return { success: true, ready: false, rank: null };
  const participant = progress.data() || {};
  const progressCycle = classifyProgressCycle(competition, competitionId, participant);
  if (progressCycle === 'ambiguous') {
    return { success: true, ready: false, rank: null, reason: 'ambiguous_progress_cycle' };
  }
  if (participant.cycleId !== cycleId ||
      typeof participant.rankScore !== 'number' ||
      typeof participant.completedCount !== 'number' ||
      !participant.rankTieAt) {
    return { success: true, ready: false, rank: null, reason: RANKING_BACKFILL_REQUIRED };
  }
  if (!await hasCompleteRanking((query) => query.get(), competitionRef, competition)) {
    return { success: true, ready: false, rank: null, reason: RANKING_BACKFILL_REQUIRED };
  }

  const collection = competitionRef.collection('progress');
  const inCycle = collection.where('cycleId', '==', cycleId);
  const score = participant.rankScore;
  const completedCount = participant.completedCount;
  const tieAt = participant.rankTieAt;
  const documentIdField = deps.documentIdField || '__name__';
  const [aheadByScore, aheadByPages, aheadByTime, aheadById] = await Promise.all([
    inCycle.where('rankScore', '>', score).count().get(),
    inCycle.where('rankScore', '==', score)
      .where('completedCount', '>', completedCount).count().get(),
    inCycle.where('rankScore', '==', score)
      .where('completedCount', '==', completedCount)
      .where('rankTieAt', '<', tieAt).count().get(),
    inCycle.where('rankScore', '==', score)
      .where('completedCount', '==', completedCount)
      .where('rankTieAt', '==', tieAt)
      .where(documentIdField, '<', actor).count().get(),
  ]);

  return {
    success: true,
    ready: true,
    rank: countFrom(aheadByScore) + countFrom(aheadByPages) +
      countFrom(aheadByTime) + countFrom(aheadById) + 1,
  };
}

async function handleRewardCompetition(data, context, deps = {}) {
  const { actor, competitionId } = requireInput(data, context);
  const db = deps.db;
  const now = deps.now === undefined ? Date.now() : deps.now;
  const timestampNow = deps.timestampNow || (() => new Date(now));
  if (!db) throw new Error('Database dependency is not configured.');

  const competitionRef = db.collection('competitions').doc(competitionId);
  const initialSnapshot = await competitionRef.get();
  if (!initialSnapshot.exists) throw error('not-found', 'المنافسة غير موجودة.');
  const initial = initialSnapshot.data() || {};
  const adminClaim = context.auth.token?.admin === true;
  const actorProfileRef = db.collection('users').doc(actor);
  const actorProfile = adminClaim ? await actorProfileRef.get() : null;
  const isAdmin = adminClaim && actorProfile?.data()?.role === 'admin';
  if (initial.creatorId !== actor && !isAdmin) {
    throw error('permission-denied', 'تكريم الفائزين متاح لمنشئ المنافسة أو المدير.');
  }
  if (isWeeklyFridayCompetition(initial)) {
    return { success: true, rewarded: false, reason: 'weekly-friday' };
  }
  if (initial.renewalState) {
    return { success: true, rewarded: false, reason: 'competition-renewing' };
  }
  if (initial.isRewarded === true) {
    return { success: true, rewarded: true, idempotent: true };
  }

  const lockResult = await db.runTransaction(async (transaction) => {
    const currentSnapshot = await transaction.get(competitionRef);
    const current = currentSnapshot.data() || {};
    if (!currentSnapshot.exists) throw error('not-found', 'المنافسة غير موجودة.');
    if (current.isRewarded === true) return 'done';
    if (current.renewalState) return 'renewing';
    if (isWeeklyFridayCompetition(current)) return 'weekly-friday';
    const currentAdminProfile = adminClaim ? await transaction.get(actorProfileRef) : null;
    const stillAdmin = adminClaim && currentAdminProfile?.data()?.role === 'admin';
    if (current.creatorId !== actor && !stillAdmin) {
      throw error('permission-denied', 'تغيّرت صلاحية تكريم هذه المنافسة.');
    }
    const endTime = current.endDate?.toMillis?.() ?? new Date(current.endDate).getTime();
    if (Number.isFinite(endTime) && endTime > now) return 'active';
    if (Number.isFinite(endTime) &&
        endTime + COMPETITION_COMPLETION_GRACE_MS > now) return 'completion-grace';
    if (current.status !== 'finalizing') {
      transaction.update(competitionRef, {
        status: 'finalizing',
        rewardStartedAt: deps.serverTimestamp?.() || timestampNow(),
      });
    }
    return 'ready';
  });
  if (lockResult === 'done') return { success: true, rewarded: true, idempotent: true };
  if (lockResult === 'active') {
    return { success: true, rewarded: false, reason: 'competition-active' };
  }
  if (lockResult === 'completion-grace') {
    return { success: true, rewarded: false, reason: 'completion-grace' };
  }
  if (lockResult === 'renewing') {
    return { success: true, rewarded: false, reason: 'competition-renewing' };
  }
  if (lockResult === 'weekly-friday') {
    return { success: true, rewarded: false, reason: 'weekly-friday' };
  }

  return db.runTransaction(async (transaction) => {
    const currentSnapshot = await transaction.get(competitionRef);
    if (!currentSnapshot.exists) throw error('not-found', 'المنافسة غير موجودة.');
    const current = currentSnapshot.data() || {};
    if (current.isRewarded === true) {
      return { success: true, rewarded: true, idempotent: true };
    }
    const currentAdminProfile = adminClaim ? await transaction.get(actorProfileRef) : null;
    const stillAdmin = adminClaim && currentAdminProfile?.data()?.role === 'admin';
    if (current.creatorId !== actor && !stillAdmin) {
      throw error('permission-denied', 'تغيّرت صلاحية تكريم هذه المنافسة.');
    }
    const endTime = current.endDate?.toMillis?.() ?? new Date(current.endDate).getTime();
    if (isWeeklyFridayCompetition(current) || current.renewalState || current.status !== 'finalizing' ||
        (Number.isFinite(endTime) &&
          endTime + COMPETITION_COMPLETION_GRACE_MS > now)) {
      throw error('failed-precondition', 'تعذر تثبيت قائمة الفائزين للمنافسة.');
    }

    if (!await hasCompleteRanking((query) => transaction.get(query), competitionRef, current, {
      finalizing: true,
    })) {
      return { success: true, rewarded: false, reason: RANKING_BACKFILL_REQUIRED };
    }
    const cycleId = activeProgressCycleId(current, competitionId);
    const contenders = competitionRef.collection('progress')
      .where('cycleId', '==', cycleId)
      .where('rankScore', '>', 0);
    const leaders = await transaction.get(orderedCompetitionProgress(contenders).limit(3));
    const winners = leaders.docs.map((document, index) => ({
      uid: document.id,
      rank: index + 1,
    }));
    const userRefs = winners.map(({ uid }) => db.collection('users').doc(uid));
    const profiles = await Promise.all(userRefs.map((ref) => transaction.get(ref)));
    const awardWrites = [];
    profiles.forEach((profile, index) => {
      if (!profile.exists) return;
      const winner = winners[index];
      const user = profile.data() || {};
      const badges = Array.isArray(user.badges) ? user.badges : [];
      if (badges.some((badge) => badge?.competitionId === competitionId)) return;
      const type = winner.rank === 1 ? 'gold' : winner.rank === 2 ? 'silver' : 'bronze';
      awardWrites.push({ ref: userRefs[index], badges: [
        ...badges,
        {
          competitionId,
          competitionTitle: current.title || 'المنافسة',
          dateEarned: timestampNow(),
          type,
          details: `المركز ${winner.rank}`,
        },
      ] });
    });

    for (const award of awardWrites) {
      transaction.update(award.ref, {
        badges: award.badges,
        badgesCount: award.badges.length,
      });
    }
    transaction.update(competitionRef, { isRewarded: true, status: 'completed' });
    return { success: true, rewarded: true, winners: winners.map((winner) => winner.uid) };
  });
}

function calculateProgressRank({ competition, progress }) {
  const startPage = Number(competition.startPage) || 1;
  const endPage = Number(competition.endPage) || 604;
  const pages = Array.isArray(progress.completedPages)
    ? [...new Set(progress.completedPages.map(Number).filter((page) =>
      Number.isInteger(page) && page >= startPage && page <= endPage))]
    : [];
  const totalPages = Math.max(1, endPage - startPage + 1);
  if (competition.type === 'recitation') {
    return { rankScore: Number((pages.length * 100 / totalPages).toFixed(2)), completedCount: pages.length };
  }
  const result = calculateRankScore({
    compType: 'hifz',
    completedPages: pages,
    pageScores: progress.pageScores || {},
    totalPages,
    progressPercent: Number(progress.progressPercent) || 0,
    startPage,
    endPage,
  });
  return { rankScore: result.rankScore, completedCount: pages.length };
}

function timestampMillis(value) {
  return value instanceof Date ? value.getTime() : value?.toMillis?.();
}

function rankingRepair(competition, competitionId, progress) {
  if (classifyProgressCycle(competition, competitionId, progress) !== 'current') return null;
  const cycleId = activeProgressCycleId(competition, competitionId);
  const hasRankingFields = Number.isFinite(progress.rankScore) &&
    Number.isSafeInteger(progress.completedCount) &&
    Number.isFinite(timestampMillis(progress.rankTieAt));
  if (hasRankingFields && progress.cycleId === cycleId) return null;
  // Tadabbur has a distinct scoring contract. Preserve its existing score.
  if (competition.type === 'tadabbur' && !hasRankingFields) return null;
  const rankTieAt = [progress.rankTieAt, progress.lastUpdated, competition.startDate]
    .find((value) => Number.isFinite(timestampMillis(value))) || new Date(0);
  const rank = hasRankingFields ? {} : calculateProgressRank({ competition, progress });
  return { ...rank, rankTieAt, cycleId };
}

async function handleBackfillCompetitionRanking(data, context, deps = {}) {
  const { actor, competitionId } = requireInput(data, context);
  const db = deps.db;
  if (!db) throw new Error('Database dependency is not configured.');
  if (context.auth.token?.admin !== true) {
    throw error('permission-denied', 'ترحيل الترتيب متاح للمدير فقط.');
  }
  const actorProfile = await db.collection('users').doc(actor).get();
  if (!actorProfile.exists || actorProfile.data()?.role !== 'admin') {
    throw error('permission-denied', 'لم يتم التحقق من صلاحية المدير.');
  }

  if (data?.dryRun !== undefined && typeof data.dryRun !== 'boolean') {
    throw error('invalid-argument', 'يجب أن تكون dryRun قيمة منطقية.');
  }
  const dryRun = data?.dryRun !== false;
  const competitionRef = db.collection('competitions').doc(competitionId);
  const pageSize = 200;
  const cursor = typeof data.cursor === 'string' ? data.cursor.trim() : '';
  const queryForPage = () => {
    let query = competitionRef.collection('progress')
      .orderBy(deps.documentIdField || '__name__')
      .limit(pageSize);
    if (cursor) query = query.startAfter(cursor);
    return query;
  };

  if (dryRun) {
    const competitionSnapshot = await competitionRef.get();
    if (!competitionSnapshot.exists) throw error('not-found', 'المنافسة غير موجودة.');
    const competition = competitionSnapshot.data() || {};
    if (competition.renewalState) {
      throw error('failed-precondition', 'لا يمكن ترحيل الترتيب أثناء تجديد دورة المنافسة.');
    }
    const cycleId = activeProgressCycleId(competition, competitionId);
    const page = await queryForPage().get();
    const planned = page.docs.filter((document) => {
      const progress = document.data() || {};
      return rankingRepair(competition, competitionId, progress) !== null;
    }).length;
    return {
      success: true,
      dryRun: true,
      competitionId,
      cycleId,
      scanned: page.docs.length,
      planned,
      ambiguous: page.docs.filter((document) =>
        classifyProgressCycle(competition, competitionId, document.data() || {}) === 'ambiguous').length,
      cursor: page.docs.at(-1)?.id || null,
      done: page.docs.length < pageSize,
    };
  }

  return db.runTransaction(async (transaction) => {
    const competitionSnapshot = await transaction.get(competitionRef);
    if (!competitionSnapshot.exists) throw error('not-found', 'المنافسة غير موجودة.');
    const competition = competitionSnapshot.data() || {};
    if (competition.renewalState) {
      throw error('failed-precondition', 'لا يمكن ترحيل الترتيب أثناء تجديد دورة المنافسة.');
    }
    const cycleId = activeProgressCycleId(competition, competitionId);
    const page = await transaction.get(queryForPage());
    const tracksProgressLocators = competition.type !== 'tadabbur';
    const repairs = [];
    let ambiguous = 0;
    for (const document of page.docs) {
      const progress = document.data() || {};
      if (classifyProgressCycle(competition, competitionId, progress) === 'ambiguous') {
        ambiguous += 1;
        continue;
      }
      const repair = rankingRepair(competition, competitionId, progress);
      if (!repair) continue;
      if (tracksProgressLocators && !progressOwnerMatches(document.id, progress, competitionId)) {
        ambiguous += 1;
        continue;
      }
      repairs.push({document, repair});
    }
    const fenced = tracksProgressLocators
      ? await readFencedProgressOwners(transaction, db, repairs.map(({document}) => document.id))
      : new Set();
    let updated = 0;
    for (const {document, repair} of repairs) {
      if (fenced.has(document.id)) continue;
      transaction.update(document.ref, repair);
      if (tracksProgressLocators) {
        writeCompetitionProgressLocator(transaction, db, document.id, document.ref);
      }
      updated += 1;
    }
    return {
      success: true,
      dryRun: false,
      competitionId,
      cycleId,
      scanned: page.docs.length,
      updated,
      ambiguous,
      cursor: page.docs.at(-1)?.id || null,
      done: page.docs.length < pageSize,
    };
  });
}

module.exports = {
  RANKING_BACKFILL_REQUIRED,
  hasCompleteRanking,
  handleGetCompetitionStanding,
  handleRewardCompetition,
  handleBackfillCompetitionRanking,
  calculateProgressRank,
};
