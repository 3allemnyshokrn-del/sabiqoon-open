/**
 * competition_commands.js
 *
 * Server-side competition creation and completion commands.
 * Authoritative transactional execution for completeSession.
 * Preserves all-reads-first, idempotency, stale cycle audit, and atomic
 * union semantics. Adapted from the reviewed P1 module
 * (.codex-finalizer/competitions-launch-20261119/functions/competition_commands.js)
 * with self-reading removed so only completion is exposed.
 */

const crypto = require('node:crypto');
const functions = require('firebase-functions/v1');
const admin = require('./firebase_admin_compat');
const { FieldValue: AdminFieldValue, Timestamp } = require('firebase-admin/firestore');
const { activeProgressCycleId, classifyProgressCycle, ambiguousCycleDetails } = require('./competition_progress_cycle');
const { endedCycleRef } = require('./competition_cycle_commands');
const { deletionFenceRef } = require('./account_deletion_fence');
const { progressOwnerMatches, writeCompetitionProgressLocator } = require('./account_deletion_locator');

const {
  validateCompleteSessionInput,
  validateStoredCompRange,
  validateStoredSessionRequestedPages,
  cleanUndefined,
  parseTime,
  evaluateApprovedPages,
  isSessionCycleStale,
  computeCompleteSessionProgress,
} = require('./competition_domain');

function createHttpsError(code, message, details) {
  if (functions.https && typeof functions.https.HttpsError === 'function') {
    return new functions.https.HttpsError(code, message, details);
  }
  const err = new Error(message);
  err.code = code;
  err.details = details;
  return err;
}

function isStudentParticipant(compData, studentId) {
  if (!compData || !studentId) return false;
  const p = compData.participants;
  return Array.isArray(p) && p.includes(studentId);
}

const MAX_PRIVATE_COMPETITION_PARTICIPANTS = 400;

function validCompetitionUid(uid) {
  return typeof uid === 'string' && uid.length > 0 && uid.length <= 128 &&
    uid.trim() === uid && !uid.includes('/') && uid !== '.' && uid !== '..' &&
    !/^__.*__$/.test(uid);
}

function normalizePrivateCompetition(data, actor) {
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      Object.keys(data).some((key) => ![
        'title', 'type', 'verificationType', 'defaultVerificationRoute', 'designatedAssistantId',
        'startPage', 'endPage', 'startDateMillis', 'endDateMillis', 'durationDays',
        'participantIds', 'requestId',
      ].includes(key))) {
    throw createHttpsError('invalid-argument', 'بيانات إنشاء المنافسة غير صالحة');
  }
  const title = typeof data.title === 'string' ? data.title.trim() : '';
  if (!title || title.length > 100 || !['recitation', 'hifz'].includes(data.type)) {
    throw createHttpsError('invalid-argument', 'اختر نوعًا وعنوانًا صالحين للمنافسة');
  }
  try {
    validateStoredCompRange(data);
  } catch (_) {
    throw createHttpsError('invalid-argument', 'مدى صفحات المنافسة غير صالح');
  }
  const { startDateMillis, endDateMillis, durationDays, requestId, type, startPage, endPage } = data;
  if (!Number.isSafeInteger(startDateMillis) || !Number.isSafeInteger(endDateMillis) ||
      startDateMillis < 0 || endDateMillis <= startDateMillis || endDateMillis > 253402300799999 ||
      !Number.isInteger(durationDays) || durationDays < 1 || durationDays > 3660) {
    throw createHttpsError('invalid-argument', 'موعدا بداية ونهاية المنافسة أو مدتها غير صالحة');
  }
  const verificationType = data.verificationType === 'peers' ? 'peer' : data.verificationType;
  const defaultVerificationRoute = data.defaultVerificationRoute ?? null;
  const designatedAssistantId = data.designatedAssistantId ?? null;
  if (!['none', 'peer', 'assistants', 'designated'].includes(verificationType) ||
      ![null, 'assistants', 'peers'].includes(defaultVerificationRoute) ||
      (designatedAssistantId !== null && !validCompetitionUid(designatedAssistantId))) {
    throw createHttpsError('invalid-argument', 'طريقة التسميع في المنافسة غير صالحة');
  }
  const roster = data.participantIds ?? [];
  if (!Array.isArray(roster) || roster.length > MAX_PRIVATE_COMPETITION_PARTICIPANTS ||
      !roster.every(validCompetitionUid) ||
      typeof requestId !== 'string' || !/^[A-Za-z0-9_-]{16,128}$/.test(requestId)) {
    throw createHttpsError('invalid-argument', 'معرّف الطلب أو قائمة الطلاب غير صالحين');
  }
  const participantIds = [...new Set(roster.filter((uid) => uid !== actor))];
  if (participantIds.length >= MAX_PRIVATE_COMPETITION_PARTICIPANTS) {
    throw createHttpsError('invalid-argument', 'الحد الأقصى 400 مشارك بما فيهم منشئ المنافسة');
  }
  return {
    title, type, verificationType, defaultVerificationRoute, designatedAssistantId,
    startPage, endPage, startDateMillis, endDateMillis, durationDays, participantIds, requestId,
  };
}

async function handleCreatePrivateCompetition(data, context, deps = {}) {
  const actor = context?.auth?.uid;
  if (!validCompetitionUid(actor)) {
    throw createHttpsError('unauthenticated', 'يجب تسجيل الدخول لإنشاء المنافسة');
  }
  const input = normalizePrivateCompetition(data, actor);
  const db = deps.db || admin.firestore();
  const now = deps.now ?? Date.now();
  const fieldValue = deps.FieldValue || AdminFieldValue;
  const ownerRef = db.collection('users').doc(actor);
  const receiptRef = ownerRef.collection('privateCompetitionRequests').doc(input.requestId);
  const competitionRef = db.collection('competitions').doc();
  const payloadHash = crypto.createHash('sha256').update(JSON.stringify(input)).digest('hex');
  return db.runTransaction(async (transaction) => {
    const [receipt, owner, fence] = await transaction.getAll(receiptRef, ownerRef, deletionFenceRef(db, actor));
    if (fence.exists || !owner.exists || owner.data()?.isSuspended === true) {
      throw createHttpsError('permission-denied', 'يتعذر إنشاء منافسة من هذا الحساب');
    }
    const ownerData = owner.data();
    const isAdmin = context.auth.token?.admin === true && ownerData.role === 'admin';
    if (receipt.exists) {
      const previous = receipt.data();
      if (previous.payloadHash !== payloadHash) {
        throw createHttpsError('already-exists', 'معرّف الطلب مستخدم لإنشاء منافسة ببيانات مختلفة');
      }
      return { success: true, competitionId: previous.competitionId, excludedCount: previous.excludedCount };
    }
    if (input.endDateMillis <= now) {
      throw createHttpsError('invalid-argument', 'يجب أن تكون نهاية المنافسة في المستقبل');
    }
    // The link is authoritative on each student's assistants list (same source
    // the app shows as "طلابي"). The creator's students mirror is not consulted.
    // "Has linked students" = at least one user lists the creator as assistant.
    const linkedStudentProbe = await transaction.get(
      db.collection('users').where('assistants', 'array-contains', actor).limit(1),
    );
    if (linkedStudentProbe.empty) {
      throw createHttpsError('permission-denied', 'إنشاء المنافسة متاح لمن لديه طلاب مرتبطون به');
    }
    if (input.participantIds.length > 0) {
      const studentRefs = input.participantIds.map((uid) => db.collection('users').doc(uid));
      const studentProfiles = await transaction.getAll(...studentRefs, { fieldMask: ['assistants'] });
      if (studentProfiles.some((student) => {
        const assistants = student.data()?.assistants;
        return !Array.isArray(assistants) || !assistants.includes(actor);
      })) {
        throw createHttpsError('permission-denied', 'يمكنك إضافة طلابك المرتبطين بك فقط');
      }
    }
    const participants = [actor, ...input.participantIds];
    if (!isAdmin) {
      const active = await transaction.get(db.collection('competitions')
        .where('creatorId', '==', actor).where('status', '==', 'active').limit(3));
      if (active.size >= 3) {
        throw createHttpsError('resource-exhausted', 'لا يمكنك إنشاء أكثر من 3 منافسات نشطة');
      }
    }

    const cycleId = competitionRef.id;
    const timestamp = fieldValue.serverTimestamp();
    transaction.create(competitionRef, {
      title: input.title, creatorId: actor, creatorRole: isAdmin ? 'admin' : 'assistant',
      type: input.type, verificationType: input.verificationType,
      defaultVerificationRoute: input.defaultVerificationRoute, designatedAssistantId: input.designatedAssistantId,
      startPage: input.startPage, endPage: input.endPage,
      startDate: Timestamp.fromMillis(input.startDateMillis), endDate: Timestamp.fromMillis(input.endDateMillis),
      participants, participantsCount: participants.length, status: 'active',
      isGlobal: false, autoExtend: false, durationDays: input.durationDays, cycleId, cycleNumber: 1,
    });
    participants.forEach((uid, index) => {
      transaction.create(competitionRef.collection('progress').doc(uid), {
        completedPages: [], progressPercent: 0, rankScore: 0, completedCount: 0,
        rank: index + 1, lastUpdated: timestamp, rankTieAt: timestamp, cycleId,
        vocalPagesCount: 0, visualPagesCount: 0,
      });
    });
    const excludedCount = 0;
    transaction.create(receiptRef, { payloadHash, competitionId: competitionRef.id, excludedCount, createdAt: timestamp });
    return { success: true, competitionId: competitionRef.id, excludedCount };
  }, { maxAttempts: 5 });
}

/**
 * Internal command handler with dependency injection for unit testing.
 * Only the completeSession action is accepted.
 */
async function handleCompetitionCommand(data, context, deps = {}) {
  const db = deps.db || admin.firestore();
  const FieldValue = deps.FieldValue || AdminFieldValue;
  const now = deps.now !== undefined ? deps.now : Date.now();

  const actor = context && context.auth ? context.auth.uid : null;
  if (!actor) {
    throw createHttpsError('unauthenticated', 'User must be authenticated to execute competition commands');
  }

  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw createHttpsError('invalid-argument', 'Payload must be a non-empty object');
  }

  if (data.action !== undefined && data.action !== 'completeSession') {
    throw createHttpsError('invalid-argument', 'Only completeSession is supported by this endpoint');
  }

  return executeCompleteSession({ data, actor, db, FieldValue, now });
}

async function executeCompleteSession({ data, actor, db, FieldValue, now }) {
  try {
    validateCompleteSessionInput(data);
  } catch (err) {
    throw createHttpsError('invalid-argument', err.message);
  }

  const {
    competitionId,
    sessionId,
    studentId,
    completedPages = [],
    recitedPages = [],
    pageScores = {},
    mistakes = {},
    severityCounts = {},
  } = data;

  const compRef = db.collection('competitions').doc(competitionId);
  const sessionRef = compRef.collection('sessions').doc(sessionId);
  const progressRef = compRef.collection('progress').doc(studentId);

  return db.runTransaction(async (transaction) => {
    // ── ALL READS FIRST ──
    const compSnapshot = await transaction.get(compRef);
    if (!compSnapshot.exists) {
      throw createHttpsError('not-found', `Competition ${competitionId} not found`);
    }

    const sessionSnapshot = await transaction.get(sessionRef);
    if (!sessionSnapshot.exists) {
      throw createHttpsError('not-found', `Session ${sessionId} not found`);
    }

    const progressSnapshot = await transaction.get(progressRef);

    const compData = compSnapshot.data() || {};
    const sessionData = sessionSnapshot.data() || {};
    const progressData = progressSnapshot.exists ? progressSnapshot.data() : null;

    // ── ACTOR & SESSION CONTRACT VERIFICATION ──
    const verifierId = sessionData.verifierId;
    const sessionStudentId = sessionData.studentId;

    if (!verifierId || verifierId !== actor) {
      throw createHttpsError(
        'permission-denied',
        'Actor is not authorized as the session verifier'
      );
    }

    if (actor === studentId || sessionStudentId !== studentId) {
      throw createHttpsError(
        'permission-denied',
        'Session student cannot verify own session, or studentId mismatch'
      );
    }

    // ── IDEMPOTENCY CHECK ──
    if (sessionData.status === 'completed') {
      return {
        success: true,
        idempotent: true,
        alreadyCompleted: true,
        status: 'completed',
        ...(sessionData.authoritativeResult || {}),
      };
    }

    // ── SESSION STATUS CHECK ──
    if (sessionData.status !== 'active') {
      throw createHttpsError(
        'failed-precondition',
        `Cannot complete session with status '${sessionData.status}'. Session must be active.`
      );
    }

    if (compData.renewalState) {
      throw createHttpsError(
        'failed-precondition',
        'Competition cycle renewal is in progress; retry session completion shortly',
      );
    }

    // ── STALE CYCLE AUDIT ──
    const activeCycleId = activeProgressCycleId(compData, competitionId);
    const sessionCycleId = (sessionData.cycleId || '').trim();
    const isStale = isSessionCycleStale({
      activeCycleId,
      sessionCycleId,
      compId: competitionId,
    });

    if (isStale) {
      const staleResult = {
        staleCycle: true,
        updatedProgress: false,
        accreditedCount: 0,
        completedPages: [],
        qualityScore: null,
        progressPercent: progressData?.progressPercent || 0.0,
      };

      const sessionUpdate = cleanUndefined({
        status: 'completed',
        endedAt: FieldValue.serverTimestamp(),
        staleCycle: true,
        mistakes: mistakes || {},
        completedPages: [],
        recitedPages: recitedPages || [],
        authoritativeResult: staleResult,
      });

      transaction.update(sessionRef, sessionUpdate);

      return {
        success: true,
        ...staleResult,
      };
    }

    // ── CURRENT CYCLE VALIDATIONS ──
    if (compData.type !== 'hifz') {
      throw createHttpsError('failed-precondition', 'completeSession is only supported for hifz competitions');
    }
    const fence = await transaction.get(deletionFenceRef(db, studentId));
    if (fence.exists || !progressOwnerMatches(studentId, progressData, competitionId)) {
      throw createHttpsError('failed-precondition', 'Participant progress is unavailable');
    }

    if (compData.status !== undefined && compData.status !== null) {
      if (compData.status !== 'active') {
        throw createHttpsError('failed-precondition', `Competition status is '${compData.status}'; must be 'active' to complete sessions`);
      }
    }

    let startPage, endPage;
    try {
      const range = validateStoredCompRange(compData);
      startPage = range.startPage;
      endPage = range.endPage;
    } catch (err) {
      throw createHttpsError('failed-precondition', err.message);
    }

    let requestedPages;
    try {
      requestedPages = validateStoredSessionRequestedPages(sessionData, startPage, endPage);
    } catch (err) {
      throw createHttpsError('failed-precondition', err.message);
    }

    const startTime = parseTime(compData.startDate);
    const endTime = parseTime(compData.endDate);

    if (startTime === null || endTime === null || startTime > endTime) {
      throw createHttpsError('failed-precondition', 'Competition must have valid startDate and endDate');
    }

    if (now < startTime) {
      throw createHttpsError('failed-precondition', 'Competition has not started yet');
    }

    const GRACE_PERIOD_MS = 2 * 60 * 60 * 1000;
    if (now > endTime) {
      if (now > endTime + GRACE_PERIOD_MS) {
        throw createHttpsError('failed-precondition', 'Competition has ended and the 2-hour completion grace period has expired');
      }
      if (compData.status === 'finalized' || compData.status === 'completed') {
        throw createHttpsError('failed-precondition', 'Competition cycle is finalized; sessions cannot be completed');
      }
      const sessionStartedAt = parseTime(sessionData.startedAt);
      if (sessionStartedAt !== null) {
        if (sessionStartedAt > endTime) {
          throw createHttpsError('failed-precondition', 'Session started after competition end date cannot be completed');
        }
      } else {
        throw createHttpsError('failed-precondition', 'Missing session start timestamp is not permitted after competition end date');
      }
    }

    if (!isStudentParticipant(compData, studentId)) {
      throw createHttpsError('permission-denied', 'Student is not an active participant in this competition roster');
    }

    // ── EVALUATION OF REQUESTED & RECITED PAGES ──
    let evalResult;
    try {
      evalResult = evaluateApprovedPages({
        requestedPages,
        recitedPages,
        completedPages,
        pageScores,
      });
    } catch (err) {
      throw createHttpsError('invalid-argument', err.message);
    }

    const finalRecitedCount = evalResult.recitedCount;

    // ── PROGRESS COMPUTATION ──
    const serverTimestamp = FieldValue.serverTimestamp();
    const progressCycle = progressSnapshot.exists
      ? classifyProgressCycle(compData, competitionId, progressData)
      : null;
    if (progressCycle === 'ambiguous') {
      throw createHttpsError('failed-precondition', 'ambiguous_progress_cycle', ambiguousCycleDetails);
    }
    const progressComputation = computeCompleteSessionProgress({
      compData: { ...compData, id: competitionId },
      sessionData,
      progressData,
      progressDocExists: progressSnapshot.exists,
      competitionId,
      approvedPages: evalResult.approvedPages,
      approvedPageScores: evalResult.approvedPageScores,
      sessionQualityScore: evalResult.sessionQualityScore,
      severityCounts,
      studentId,
      serverTimestamp,
    });

    const authoritativeResult = {
      requestedCount: evalResult.requestedCount,
      recitedCount: finalRecitedCount,
      accreditedCount: evalResult.accreditedCount,
      completedPages: evalResult.approvedPages,
      repeatPages: progressComputation.repeatPages || [],
      qualityScore: evalResult.sessionQualityScore,
      progressPercent: progressComputation.progressPercent,
      rankScore: progressComputation.rankScore,
      completedCount: progressComputation.completedCount,
    };

    // ── SESSION UPDATE ──
    const sessionUpdate = cleanUndefined({
      status: 'completed',
      endedAt: serverTimestamp,
      mistakes: mistakes || {},
      qualityPassed: evalResult.qualityPassed,
      qualityScore: evalResult.sessionQualityScore,
      completedPages: evalResult.approvedPages,
      recitedPages,
      recitedCount: finalRecitedCount,
      authoritativeResult,
      pageScores: Object.keys(evalResult.approvedPageScores).length > 0 ? evalResult.approvedPageScores : undefined,
    });

    let archiveRef;
    let archiveExists;
    if (progressComputation.isCycleReset) {
      const endedCycle = await endedCycleRef(transaction, compRef, progressData.cycleId, activeCycleId, now);
      if (!endedCycle) {
        throw createHttpsError('failed-precondition', 'Previous competition cycle has no verified end', ambiguousCycleDetails);
      }
      archiveRef = endedCycle.collection('progress').doc(studentId);
      archiveExists = (await transaction.get(archiveRef)).exists;
    }

    // ── ALL WRITES AFTER ALL READS ──
    transaction.update(sessionRef, sessionUpdate);

    if (progressComputation.isNewDoc) {
      transaction.set(progressRef, progressComputation.progressData);
      writeCompetitionProgressLocator(transaction, db, studentId, progressRef);
    } else if (progressComputation.shouldWriteProgress) {
      if (archiveRef && !archiveExists) {
        transaction.set(archiveRef, {
          ...progressData,
          archivedAt: serverTimestamp,
        });
        writeCompetitionProgressLocator(transaction, db, studentId, archiveRef);
      }
      transaction.update(progressRef, progressComputation.progressData);
      writeCompetitionProgressLocator(transaction, db, studentId, progressRef);
    }

    return {
      success: true,
      ...authoritativeResult,
    };
  });
}

/**
 * Callable endpoint. Forces the completeSession action so this endpoint can
 * never be used for self-reading or any other command.
 */
const completeCompetitionSession = functions
  .region('us-central1')
  .https.onCall(async (data, context) => {
    if (!data || typeof data !== 'object' || Array.isArray(data)) {
      throw createHttpsError('invalid-argument', 'Payload must be a non-empty object');
    }
    if (data.action !== undefined && data.action !== 'completeSession') {
      throw createHttpsError('invalid-argument', 'Only completeSession is supported by this endpoint');
    }
    return handleCompetitionCommand({ ...data, action: 'completeSession' }, context);
  });

module.exports = {
  completeCompetitionSession,
  handleCreatePrivateCompetition,
  handleCompetitionCommand,
  executeCompleteSession,
  isStudentParticipant,
};
