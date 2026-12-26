'use strict';

const { HttpsError } = require('firebase-functions/v1').https;

const BOARD_ID_FIELDS = [
  'boardIds',
  'reviewBoardIds',
  'nearReviewBoardIds',
  'reinforcementBoardIds',
  'extraNewBoardIds',
  'extraReviewBoardIds',
  'extraReadingBoardIds',
];

function toMillis(value) {
  if (typeof value === 'number') {
    return Number.isFinite(value) ? value : null;
  }
  if (value instanceof Date) {
    const millis = value.getTime();
    return Number.isFinite(millis) ? millis : null;
  }
  if (value && typeof value.toMillis === 'function') {
    const millis = value.toMillis();
    return Number.isFinite(millis) ? millis : null;
  }
  if (value && typeof value.toDate === 'function') {
    return toMillis(value.toDate());
  }
  return null;
}

function deriveSessionQuality(session, minPerBoardSeconds) {
  const startedMs = toMillis(session?.startedAt);
  const endedMs = toMillis(session?.endedAt);
  if (startedMs === null || endedMs === null || endedMs < startedMs) return null;

  const boardKeys = new Set();
  const segments = Array.isArray(session?.segments) ? session.segments : [];
  for (const seg of segments) {
    if (!seg || typeof seg !== 'object') continue;
    for (const field of BOARD_ID_FIELDS) {
      const ids = seg[field];
      if (!Array.isArray(ids)) continue;
      for (const id of ids) boardKeys.add(`${seg.partId}:${id}`);
    }
  }

  const totalBoards = Math.max(1, boardKeys.size);
  const minSeconds = totalBoards * minPerBoardSeconds;
  const durationSeconds = (endedMs - startedMs) / 1000;
  const isRushed = durationSeconds < minSeconds;
  const isPerfect = !isRushed && typeof session.totalMistakes === 'number' &&
    session.totalMistakes === 0;

  return { isRushed, isPerfect, durationSeconds, minSeconds, totalBoards };
}

function applySessionQuality(current, flags, requiredPerfect) {
  let rushedSessionsCount = current.rushedSessionsCount ?? 0;
  let redemptionProgress = current.redemptionProgress ?? 0;

  if (flags.isRushed) {
    rushedSessionsCount += 1;
    redemptionProgress = 0;
  } else if (flags.isPerfect) {
    redemptionProgress += 1;
    if (redemptionProgress >= requiredPerfect) {
      if (rushedSessionsCount > 0) rushedSessionsCount -= 1;
      redemptionProgress = 0;
    }
  }

  return { rushedSessionsCount, redemptionProgress };
}

function invalidArgument() {
  throw new HttpsError('invalid-argument', 'Invalid session quality input.');
}

function validateId(value) {
  return typeof value === 'string' && value.length >= 1 && value.length <= 128 &&
    !value.includes('/');
}

function validateRequest(data, context) {
  if (!context?.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      !validateId(data.sessionId) || !validateId(data.studentUid)) {
    invalidArgument();
  }
  return context.auth.uid;
}

function validateSessionActor(session, studentUid, actorUid) {
  if (session.status !== 'completed' || session.studentUid !== studentUid) {
    throw new HttpsError('failed-precondition', 'Session is not eligible.');
  }
  if (actorUid !== session.studentUid && actorUid !== session.assistantUid) {
    throw new HttpsError('permission-denied', 'Caller is not a session participant.');
  }
}

// The once-per-session marker lives in a server-only collection. No Firestore rule
// matches it, so clients can neither read nor write it.
async function handleRecordSessionQuality(data, context, deps) {
  const actorUid = validateRequest(data, context);
  const sessionRef = deps.db.collection('sessions').doc(data.sessionId);
  const recordRef = deps.db.collection('sessionQualityRecords').doc(data.sessionId);
  const studentRef = deps.db.collection('users').doc(data.studentUid);
  const settingsRef = deps.db.collection('settings').doc('general');

  // App Check enforcement is intentionally deferred until the web key is configured.
  return deps.db.runTransaction(async (transaction) => {
    const sessionSnapshot = await transaction.get(sessionRef);
    if (!sessionSnapshot.exists) {
      throw new HttpsError('not-found', 'Session does not exist.');
    }
    const session = sessionSnapshot.data() || {};
    validateSessionActor(session, data.studentUid, actorUid);

    const recordSnapshot = await transaction.get(recordRef);
    if (recordSnapshot.exists) {
      return { success: true, alreadyRecorded: true };
    }

    const studentSnapshot = await transaction.get(studentRef);
    const settingsSnapshot = await transaction.get(settingsRef);
    if (!studentSnapshot.exists) return { success: true, skipped: true };

    const student = studentSnapshot.data() || {};
    const settings = settingsSnapshot.exists ? settingsSnapshot.data() || {} : {};
    const configuredRequired = settings.redemptionPerfectSessionsRequired;
    const requiredPerfect = Number.isSafeInteger(configuredRequired) && configuredRequired > 0
      ? configuredRequired
      : 2;
    const configuredMinPerBoard = settings.minRecitationTimePerBoard;
    const minPerBoard = Number.isSafeInteger(configuredMinPerBoard) && configuredMinPerBoard >= 0
      ? configuredMinPerBoard
      : 35;
    const quality = deriveSessionQuality(session, minPerBoard);
    if (quality === null) {
      return { success: true, skipped: true, reason: 'missing-timing' };
    }
    const counters = applySessionQuality(student, quality, requiredPerfect);

    transaction.set(studentRef, counters, { merge: true });
    transaction.set(recordRef, {
      studentUid: data.studentUid,
      recordedBy: actorUid,
      recordedAt: deps.serverTimestamp(),
      isRushed: quality.isRushed,
      isPerfect: quality.isPerfect,
      durationSeconds: quality.durationSeconds,
      minSeconds: quality.minSeconds,
    });
    return {
      success: true,
      ...counters,
      isRushed: quality.isRushed,
      isPerfect: quality.isPerfect,
    };
  });
}

module.exports = { applySessionQuality, deriveSessionQuality, handleRecordSessionQuality };
