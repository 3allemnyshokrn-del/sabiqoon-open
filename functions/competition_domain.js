/**
 * competition_domain.js
 *
 * Authoritative domain logic for competition sessions, self-reading,
 * grading policies, cycle state transitions, and rank calculations.
 * Pure functions: zero external side effects, 100% unit-testable.
 *
 * Derived from the reviewed P1 module
 * (.codex-finalizer/competitions-launch-20261119/functions/competition_domain.js).
 * The completion helpers are unchanged; self-reading helpers were omitted
 * because this endpoint exposes completeSession only.
 */

function isValidId(id) {
  if (typeof id !== 'string') return false;
  const trimmed = id.trim();
  if (!trimmed || trimmed !== id) return false;
  if (id.length > 128) return false;
  if (id.includes('/') || id.includes('\\')) return false;
  return true;
}

function parseTime(val) {
  if (val === undefined || val === null) return null;
  if (typeof val.toMillis === 'function') {
    const ms = val.toMillis();
    return typeof ms === 'number' && Number.isFinite(ms) && !isNaN(ms) ? ms : null;
  }
  if (typeof val === 'number') {
    return Number.isFinite(val) && !isNaN(val) ? val : null;
  }
  if (typeof val === 'string') {
    const ms = new Date(val).getTime();
    return Number.isFinite(ms) && !isNaN(ms) ? ms : null;
  }
  return null;
}

function validateCompleteSessionInput(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new Error('Payload must be a non-empty object');
  }

  const serialized = JSON.stringify(data);
  if (Buffer.byteLength(serialized, 'utf8') > 131072) {
    throw new Error('Payload exceeds maximum allowed size (128 KiB)');
  }

  const {
    competitionId,
    sessionId,
    studentId,
    completedPages,
    recitedPages,
    pageScores,
    mistakes,
    severityCounts,
    recitedCount,
  } = data;

  if (!isValidId(competitionId)) {
    throw new Error('competitionId must be a valid ID (1..128 chars, no slashes, trimmed)');
  }
  if (!isValidId(sessionId)) {
    throw new Error('sessionId must be a valid ID (1..128 chars, no slashes, trimmed)');
  }
  if (!isValidId(studentId)) {
    throw new Error('studentId must be a valid ID (1..128 chars, no slashes, trimmed)');
  }

  if (completedPages !== undefined) {
    validateUniqueIntList(completedPages, 'completedPages', 1, 604);
  }

  if (recitedPages !== undefined) {
    validateUniqueIntList(recitedPages, 'recitedPages', 1, 604);
  }

  if (pageScores !== undefined) {
    if (typeof pageScores !== 'object' || pageScores === null || Array.isArray(pageScores)) {
      throw new Error('pageScores must be a key-value map');
    }
    const keys = Object.keys(pageScores);
    if (keys.length > 604) {
      throw new Error('pageScores entries exceed maximum allowed size (604)');
    }
    for (const k of keys) {
      const pageNum = Number(k);
      if (!Number.isInteger(pageNum) || pageNum < 1 || pageNum > 604 || String(pageNum) !== k) {
        throw new Error(`Invalid or non-canonical page key in pageScores: ${k}`);
      }
      const score = pageScores[k];
      if (typeof score !== 'number' || !Number.isFinite(score) || isNaN(score) || score < 0 || score > 100) {
        throw new Error(`Invalid score value for page ${k}: ${score}`);
      }
    }
  }

  if (mistakes !== undefined && mistakes !== null) {
    if (typeof mistakes !== 'object' || Array.isArray(mistakes)) {
      throw new Error('mistakes must be an object');
    }
    if (Array.isArray(mistakes.list)) {
      if (mistakes.list.length > 1000) {
        throw new Error('mistakes.list exceeds maximum allowed count (1000)');
      }
      for (const m of mistakes.list) {
        if (!m || typeof m !== 'object' || Array.isArray(m)) {
          throw new Error('Each mistake in mistakes.list must be an object');
        }
      }
    }
  }

  if (severityCounts !== undefined && severityCounts !== null) {
    if (typeof severityCounts !== 'object' || Array.isArray(severityCounts)) {
      throw new Error('severityCounts must be an object');
    }
    const validKeys = new Set(['0', '1', '2', '3']);
    for (const [k, v] of Object.entries(severityCounts)) {
      if (!validKeys.has(k)) {
        throw new Error(`Invalid severityCounts key: ${k}`);
      }
      if (typeof v !== 'number' || !Number.isInteger(v) || v < 0 || v > 1000) {
        throw new Error(`Invalid severity count for severity ${k}: ${v}`);
      }
    }
  }

  if (recitedCount !== undefined && recitedCount !== null) {
    if (typeof recitedCount !== 'number' || !Number.isInteger(recitedCount) || recitedCount < 0) {
      throw new Error('recitedCount must be a non-negative integer');
    }
    const actualRecitedLen = Array.isArray(recitedPages) ? recitedPages.length : 0;
    if (recitedCount !== actualRecitedLen) {
      throw new Error(`recitedCount (${recitedCount}) must exactly equal recitedPages.length (${actualRecitedLen})`);
    }
  }
}

function validateStoredCompRange(compData) {
  const s = compData.startPage;
  const e = compData.endPage;
  if (typeof s !== 'number' || !Number.isInteger(s) || s < 1 || s > 604) {
    throw new Error('Competition has invalid or missing startPage; must be strict integer 1..604');
  }
  if (typeof e !== 'number' || !Number.isInteger(e) || e < 1 || e > 604 || s > e) {
    throw new Error('Competition has invalid or missing endPage; must be strict integer 1..604 and >= startPage');
  }
  return { startPage: s, endPage: e };
}

function validateStoredSessionRequestedPages(sessionData, startPage, endPage) {
  if (sessionData.requiredPages !== undefined) {
    if (!Array.isArray(sessionData.requiredPages) || sessionData.requiredPages.length === 0) {
      throw new Error('Session requiredPages must be a non-empty array of integers');
    }
    const seen = new Set();
    for (const p of sessionData.requiredPages) {
      if (typeof p !== 'number' || !Number.isInteger(p) || p < startPage || p > endPage) {
        throw new Error(`Session requiredPages contains invalid or out-of-range page: ${p}`);
      }
      if (seen.has(p)) {
        throw new Error(`Session requiredPages contains duplicate page: ${p}`);
      }
      seen.add(p);
    }
    return sessionData.requiredPages.slice().sort((a, b) => a - b);
  }

  const s = sessionData.startPage;
  const e = sessionData.endPage;
  if (typeof s !== 'number' || !Number.isInteger(s) || s < startPage || s > endPage) {
    throw new Error('Legacy session missing requiredPages must have valid integer startPage bounded to competition range');
  }
  if (typeof e !== 'number' || !Number.isInteger(e) || e < startPage || e > endPage || s > e) {
    throw new Error('Legacy session missing requiredPages must have valid integer endPage bounded to competition range');
  }
  return generateRange(s, e);
}

function sanitizeCompletedPages(pages, startPage, endPage) {
  if (!Array.isArray(pages)) return [];
  const seen = new Set();
  const valid = [];
  for (const p of pages) {
    if (typeof p === 'number' && Number.isInteger(p) && p >= startPage && p <= endPage) {
      if (!seen.has(p)) {
        seen.add(p);
        valid.push(p);
      }
    }
  }
  return valid.sort((a, b) => a - b);
}

function cleanUndefined(obj) {
  const clean = {};
  for (const [k, v] of Object.entries(obj)) {
    if (v !== undefined) {
      clean[k] = v;
    }
  }
  return clean;
}

function validateUniqueIntList(arr, name, min = 1, max = 604) {
  if (!Array.isArray(arr)) {
    throw new Error(`${name} must be an array of integers`);
  }
  if (arr.length > (max - min + 1)) {
    throw new Error(`${name} exceeds maximum allowed size (${max - min + 1})`);
  }
  const seen = new Set();
  for (const item of arr) {
    if (typeof item !== 'number' || !Number.isInteger(item) || item < min || item > max) {
      throw new Error(`Invalid page number in ${name}: ${item}`);
    }
    if (seen.has(item)) {
      throw new Error(`Duplicate page number in ${name}: ${item}`);
    }
    seen.add(item);
  }
}

function generateRange(start, end) {
  const s = Math.max(1, Number(start) || 1);
  const e = Math.min(604, Number(end) || 604);
  const list = [];
  for (let p = s; p <= e; p++) {
    list.push(p);
  }
  return list;
}

function evaluateApprovedPages({ requestedPages = [], recitedPages = [], completedPages = [], pageScores = {} }) {
  const reqSet = new Set(requestedPages);
  const recSet = new Set(recitedPages);

  for (const p of recitedPages) {
    if (!reqSet.has(p)) {
      throw new Error(`Recited page ${p} is not in requested pages`);
    }
  }

  const approvedPages = [];
  const approvedPageScores = {};

  for (const p of completedPages) {
    if (!recSet.has(p)) {
      throw new Error(`Selected page ${p} was not recited in this session`);
    }
    const scoreKey = String(p);
    const scoreVal = pageScores[scoreKey];
    if (scoreVal === undefined || typeof scoreVal !== 'number' || !Number.isFinite(scoreVal) || isNaN(scoreVal)) {
      throw new Error(`Selected page ${p} is missing a valid score in pageScores`);
    }
    if (scoreVal < 70.0 || scoreVal > 100.0) {
      throw new Error(`Selected page ${p} score ${scoreVal} does not meet passing criteria [70.0, 100.0]`);
    }
    approvedPages.push(p);
    approvedPageScores[scoreKey] = scoreVal;
  }

  if (pageScores && typeof pageScores === 'object') {
    for (const k of Object.keys(pageScores)) {
      const pageNum = Number(k);
      if (!recSet.has(pageNum)) {
        throw new Error(`Extraneous score key ${k} is not in recited pages`);
      }
    }
  }

  approvedPages.sort((a, b) => a - b);

  let sessionQualityScore = null;
  if (approvedPages.length > 0) {
    const sum = approvedPages.reduce((acc, p) => acc + approvedPageScores[String(p)], 0);
    sessionQualityScore = Number((sum / approvedPages.length).toFixed(2));
  }

  const qualityPassed = approvedPages.length > 0 && sessionQualityScore !== null && sessionQualityScore >= 70.0;

  return {
    approvedPages,
    approvedPageScores,
    sessionQualityScore,
    qualityPassed,
    requestedCount: requestedPages.length,
    recitedCount: recitedPages.length,
    accreditedCount: approvedPages.length,
  };
}

function mergePageScores(existingScores = {}, newApprovedScores = {}) {
  const merged = {};
  if (existingScores && typeof existingScores === 'object') {
    for (const [k, v] of Object.entries(existingScores)) {
      if (typeof v === 'number' && Number.isFinite(v) && !isNaN(v) && v >= 70.0 && v <= 100.0) {
        merged[k] = v;
      }
    }
  }

  if (newApprovedScores && typeof newApprovedScores === 'object') {
    for (const [k, v] of Object.entries(newApprovedScores)) {
      const numVal = Number(v);
      if (typeof numVal === 'number' && Number.isFinite(numVal) && !isNaN(numVal) && numVal >= 70.0 && numVal <= 100.0) {
        if (merged[k] !== undefined) {
          merged[k] = Math.max(merged[k], numVal);
        } else {
          merged[k] = numVal;
        }
      }
    }
  }

  return merged;
}

function calculateQualityCoverage(completedPages = [], pageScores = {}, startPage, endPage) {
  const inRange = (completedPages || []).filter(p => {
    if (startPage !== undefined && p < startPage) return false;
    if (endPage !== undefined && p > endPage) return false;
    return true;
  });

  const completedCount = inRange.length;
  let knownCount = 0;
  if (pageScores && typeof pageScores === 'object') {
    for (const p of inRange) {
      const s = pageScores[String(p)];
      if (typeof s === 'number' && Number.isFinite(s) && !isNaN(s) && s >= 70.0 && s <= 100.0) {
        knownCount++;
      }
    }
  }

  const unknownCount = completedCount - knownCount;
  const ratio = completedCount > 0 ? Number((knownCount / completedCount).toFixed(4)) : 1.0;
  const rankProvisional = unknownCount > 0;

  return {
    knownCount,
    completedCount,
    unknownCount,
    ratio,
    isFullyCovered: unknownCount === 0,
    rankProvisional,
  };
}

function calculateQualityScoreAccumulated(completedPages = [], pageScores = {}) {
  if (!completedPages || completedPages.length === 0) {
    return null;
  }

  const validScores = [];
  if (pageScores && typeof pageScores === 'object') {
    for (const p of completedPages) {
      const s = pageScores[String(p)];
      if (typeof s === 'number' && Number.isFinite(s) && !isNaN(s) && s >= 70.0 && s <= 100.0) {
        validScores.push(s);
      }
    }
  }

  if (validScores.length > 0) {
    const sum = validScores.reduce((a, b) => a + b, 0);
    return Number((sum / validScores.length).toFixed(2));
  }

  return null;
}

function calculateRankScore({
  compType = 'hifz',
  completedPages = [],
  pageScores = {},
  totalPages = 604,
  progressPercent = 0.0,
  startPage,
  endPage,
}) {
  if (compType === 'recitation') {
    return {
      rankScore: progressPercent,
      isProvisional: false,
      knownCount: completedPages.length,
      unknownCount: 0,
    };
  }

  const inRange = (completedPages || []).filter(p => {
    if (startPage !== undefined && p < startPage) return false;
    if (endPage !== undefined && p > endPage) return false;
    return true;
  });

  const knownScores = [];
  let unknownCount = 0;

  for (const p of inRange) {
    const s = pageScores ? pageScores[String(p)] : undefined;
    if (typeof s === 'number' && Number.isFinite(s) && !isNaN(s) && s >= 70.0 && s <= 100.0) {
      knownScores.push(s);
    } else {
      unknownCount++;
    }
  }

  const sumKnown = knownScores.reduce((a, b) => a + b, 0);
  const totalScoreSum = sumKnown + (70.0 * unknownCount);
  const denom = totalPages && totalPages > 0 ? totalPages : (endPage && startPage ? endPage - startPage + 1 : 1);
  const rankScore = Number((totalScoreSum / denom).toFixed(4));
  const isProvisional = unknownCount > 0;

  return {
    rankScore,
    isProvisional,
    knownCount: knownScores.length,
    unknownCount,
  };
}

function isSessionCycleStale({ activeCycleId, sessionCycleId, compId }) {
  const active = (activeCycleId || '').trim();
  if (!active) {
    return false;
  }

  const sessionCycle = (sessionCycleId || '').trim() || (compId || '').trim();
  return sessionCycle !== active;
}

function resolveProgressCycleStatus({ activeCycleId, progressCycleId, progressDocExists }) {
  if (!progressDocExists) {
    return { isNewDoc: true, isCycleReset: false, isSameCycle: false };
  }

  const active = (activeCycleId || '').trim();
  if (!active) {
    return { isNewDoc: false, isCycleReset: false, isSameCycle: true };
  }

  const progCycle = typeof progressCycleId === 'string' ? progressCycleId.trim() : '';
  if (progCycle && progCycle !== active) {
    return { isNewDoc: false, isCycleReset: true, isSameCycle: false };
  }

  return { isNewDoc: false, isCycleReset: false, isSameCycle: true };
}

function computeCompleteSessionProgress({
  competitionId,
  compData = {},
  sessionData = {},
  progressData = null,
  progressDocExists = false,
  approvedPages = [],
  approvedPageScores = {},
  sessionQualityScore = null,
  severityCounts = {},
  studentId,
  serverTimestamp,
}) {
  const activeCycleId = compData.cycleId || competitionId || '';
  const { startPage, endPage } = validateStoredCompRange(compData);
  const totalPages = Math.max(1, endPage - startPage + 1);
  const currentRange = new Set(generateRange(startPage, endPage));

  const sessionRequiredPages = validateStoredSessionRequestedPages(sessionData, startPage, endPage);

  const { isNewDoc, isCycleReset, isSameCycle } = resolveProgressCycleStatus({
    activeCycleId,
    progressCycleId: progressData?.cycleId,
    progressDocExists,
  });

  const hasAccredited = approvedPages.length > 0;

  if (isSameCycle) {
    const currentCompleted = sanitizeCompletedPages(progressData?.completedPages, startPage, endPage);
    const currentPending = sanitizeCompletedPages(progressData?.pendingRecitationPages, startPage, endPage);

    if (hasAccredited) {
      const updatedCompleted = Array.from(new Set([...currentCompleted, ...approvedPages])).sort((a, b) => a - b);
      const updatedCompletedSet = new Set(updatedCompleted);

      const repeatPages = sessionRequiredPages.filter(p => !updatedCompletedSet.has(p)).sort((a, b) => a - b);

      const combinedPending = new Set([...currentPending, ...sessionRequiredPages]);
      const updatedPending = Array.from(combinedPending)
        .filter(p => !updatedCompletedSet.has(p) && currentRange.has(p))
        .sort((a, b) => a - b);

      const inRangeCompleted = updatedCompleted.filter(p => currentRange.has(p));
      const newPercent = Number(((inRangeCompleted.length / totalPages) * 100.0).toFixed(2));

      const prevPageScores = progressData?.pageScores || {};
      const mergedPageScores = mergePageScores(prevPageScores, approvedPageScores);

      const coverage = calculateQualityCoverage(updatedCompleted, mergedPageScores, startPage, endPage);
      const newAccumulated = calculateQualityScoreAccumulated(updatedCompleted, mergedPageScores);

      const prevSev = progressData?.severityAccumulated || {};
      const mergedSev = {};
      for (let s = 0; s <= 3; s++) {
        const prevVal = Number(prevSev[String(s)] || 0);
        const curVal = Number((severityCounts && severityCounts[s] !== undefined ? severityCounts[s] : severityCounts?.[String(s)]) || 0);
        if (prevVal + curVal > 0) {
          mergedSev[String(s)] = prevVal + curVal;
        }
      }

      const compType = compData.type || 'hifz';
      const rankResult = calculateRankScore({
        compType,
        completedPages: updatedCompleted,
        pageScores: mergedPageScores,
        totalPages,
        progressPercent: newPercent,
        startPage,
        endPage,
      });

      const prevPercent = Number(progressData?.progressPercent) || 0;
      const prevRankScore = Number(progressData?.rankScore) || 0;
      const hasImprovement = newPercent > prevPercent || rankResult.rankScore > prevRankScore || updatedCompleted.length > currentCompleted.length;

      let rankTieAt = progressData?.rankTieAt;
      if (!rankTieAt || hasImprovement) {
        rankTieAt = serverTimestamp;
      }

      const progressUpdate = {
        completedPages: updatedCompleted,
        pendingRecitationPages: updatedPending,
        progressPercent: newPercent,
        lastUpdated: serverTimestamp,
        qualityScore: sessionQualityScore,
        qualityScoreAccumulated: newAccumulated,
        qualitySessionCount: (Number(progressData?.qualitySessionCount) || 0) + 1,
        severityAccumulated: mergedSev,
        pageScores: mergedPageScores,
        qualityCoverage: {
          knownCount: coverage.knownCount,
          completedCount: coverage.completedCount,
          unknownCount: coverage.unknownCount,
          ratio: coverage.ratio,
          isFullyCovered: coverage.isFullyCovered,
          rankProvisional: coverage.rankProvisional,
        },
        rankScore: rankResult.rankScore,
        rankProvisional: rankResult.isProvisional,
        rankTieAt,
        completedCount: updatedCompleted.length,
      };

      if (activeCycleId) {
        progressUpdate.cycleId = activeCycleId;
      }

      return {
        isNewDoc: false,
        isCycleReset: false,
        shouldWriteProgress: true,
        progressData: cleanUndefined(progressUpdate),
        progressPercent: newPercent,
        rankScore: rankResult.rankScore,
        rankTieAt,
        completedCount: updatedCompleted.length,
        repeatPages,
        accreditedCount: approvedPages.length,
      };
    } else {
      const currentCompletedSet = new Set(currentCompleted);
      const repeatPages = sessionRequiredPages.filter(p => !currentCompletedSet.has(p)).sort((a, b) => a - b);

      const combinedPending = new Set([...currentPending, ...sessionRequiredPages]);
      const updatedPending = Array.from(combinedPending)
        .filter(p => !currentCompletedSet.has(p) && currentRange.has(p))
        .sort((a, b) => a - b);

      const progressUpdate = {
        pendingRecitationPages: updatedPending,
        pendingUpdatedAt: serverTimestamp,
      };

      return {
        isNewDoc: false,
        isCycleReset: false,
        shouldWriteProgress: true,
        progressData: cleanUndefined(progressUpdate),
        progressPercent: Number(progressData?.progressPercent) || 0,
        rankScore: Number(progressData?.rankScore) || 0,
        rankTieAt: progressData?.rankTieAt || null,
        completedCount: currentCompleted.length,
        repeatPages,
        accreditedCount: 0,
      };
    }
  }

  const updatedCompleted = hasAccredited ? Array.from(new Set(approvedPages)).sort((a, b) => a - b) : [];
  const updatedCompletedSet = new Set(updatedCompleted);
  const repeatPages = sessionRequiredPages.filter(p => !updatedCompletedSet.has(p)).sort((a, b) => a - b);

  const updatedPending = sessionRequiredPages
    .filter(p => !updatedCompletedSet.has(p) && currentRange.has(p))
    .sort((a, b) => a - b);

  const inRangeCompleted = updatedCompleted.filter(p => currentRange.has(p));
  const newPercent = hasAccredited ? Number(((inRangeCompleted.length / totalPages) * 100.0).toFixed(2)) : 0.0;
  const newPageScores = hasAccredited ? { ...approvedPageScores } : {};

  const coverage = calculateQualityCoverage(updatedCompleted, newPageScores, startPage, endPage);
  const initialAccumulated = hasAccredited ? calculateQualityScoreAccumulated(updatedCompleted, newPageScores) : null;

  const initialSev = {};
  if (hasAccredited) {
    for (let s = 0; s <= 3; s++) {
      const curVal = Number((severityCounts && severityCounts[s] !== undefined ? severityCounts[s] : severityCounts?.[String(s)]) || 0);
      if (curVal > 0) initialSev[String(s)] = curVal;
    }
  }

  const compType = compData.type || 'hifz';
  const rankResult = calculateRankScore({
    compType,
    completedPages: updatedCompleted,
    pageScores: newPageScores,
    totalPages,
    progressPercent: newPercent,
    startPage,
    endPage,
  });

  const rankTieAt = serverTimestamp;

  const fullProgressDoc = {
    studentId,
    completedPages: updatedCompleted,
    pendingRecitationPages: updatedPending,
    progressPercent: newPercent,
    qualityScore: hasAccredited ? sessionQualityScore : null,
    qualityScoreAccumulated: initialAccumulated,
    qualitySessionCount: hasAccredited ? 1 : 0,
    severityAccumulated: initialSev,
    pageScores: newPageScores,
    qualityCoverage: {
      knownCount: coverage.knownCount,
      completedCount: coverage.completedCount,
      unknownCount: coverage.unknownCount,
      ratio: coverage.ratio,
      isFullyCovered: coverage.isFullyCovered,
      rankProvisional: coverage.rankProvisional,
    },
    rankScore: rankResult.rankScore,
    rankProvisional: rankResult.isProvisional,
    rankTieAt,
    completedCount: updatedCompleted.length,
    lastUpdated: serverTimestamp,
  };

  if (activeCycleId) {
    fullProgressDoc.cycleId = activeCycleId;
  }
  if (!hasAccredited) {
    fullProgressDoc.pendingUpdatedAt = serverTimestamp;
  }

  return {
    isNewDoc,
    isCycleReset,
    shouldWriteProgress: true,
    progressData: cleanUndefined(fullProgressDoc),
    progressPercent: newPercent,
    rankScore: rankResult.rankScore,
    rankTieAt,
    completedCount: updatedCompleted.length,
    repeatPages,
    accreditedCount: approvedPages.length,
  };
}

module.exports = {
  isValidId,
  parseTime,
  validateCompleteSessionInput,
  validateStoredCompRange,
  validateStoredSessionRequestedPages,
  sanitizeCompletedPages,
  cleanUndefined,
  validateUniqueIntList,
  generateRange,
  evaluateApprovedPages,
  mergePageScores,
  calculateQualityCoverage,
  calculateQualityScoreAccumulated,
  calculateRankScore,
  isSessionCycleStale,
  resolveProgressCycleStatus,
  computeCompleteSessionProgress,
};
