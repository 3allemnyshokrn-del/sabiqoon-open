'use strict';

const crypto = require('node:crypto');
const functions = require('firebase-functions/v1');
const {
  MAX_QURAN_PAGE,
  MAX_QUESTIONS_PER_PAGE,
  normalizeTadabburPageSubmission,
  requiredCorrectForPassing,
  scoreTadabburAnswers,
} = require('./tadabbur_competition_domain');

function httpsError(code, message) {
  return new functions.https.HttpsError(code, message);
}

function authenticatedUid(context) {
  const uid = context?.auth?.uid;
  if (typeof uid !== 'string' || !uid.trim()) {
    throw httpsError('unauthenticated', 'يجب تسجيل الدخول لمتابعة المنافسة');
  }
  return safeDocumentId(uid, 'معرّف المستخدم');
}

function safeDocumentId(value, label) {
  const id = typeof value === 'string' ? value.trim() : '';
  if (!id || id.length > 128 || id.includes('/')) {
    throw httpsError('invalid-argument', `${label} غير صالح`);
  }
  return id;
}

function stableJson(value) {
  if (Array.isArray(value)) return `[${value.map(stableJson).join(',')}]`;
  if (value && typeof value === 'object') {
    return `{${Object.keys(value).sort().map((key) =>
      `${JSON.stringify(key)}:${stableJson(value[key])}`).join(',')}}`;
  }
  return JSON.stringify(value);
}

function sha256(value) {
  return crypto.createHash('sha256').update(value).digest('hex');
}

function millis(value) {
  if (value && typeof value.toMillis === 'function') return value.toMillis();
  if (value instanceof Date) return value.getTime();
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  return null;
}

function verifyPublicPage(page, pageNumber) {
  if (!page || page.schemaVersion !== 1 || page.pageNumber !== pageNumber ||
      typeof page.contentHash !== 'string' || !/^[a-f0-9]{64}$/.test(page.contentHash) ||
      !['questions', 'tadabburQuestions'].includes(page.questionCategory) ||
      typeof page.boardDocId !== 'string' || !page.boardDocId.trim() || page.boardDocId.includes('/') ||
      !Array.isArray(page.questions) || page.questions.length === 0 ||
      page.questions.length > MAX_QUESTIONS_PER_PAGE) {
    throw httpsError('failed-precondition', 'بيانات صفحة التدبر المجمدة غير صالحة');
  }
  const actualRequiredCount = page.questions.filter((question) =>
    question && question.isMandatory !== false).length;
  if (actualRequiredCount === 0 || page.requiredQuestionCount !== actualRequiredCount ||
      page.requiredCorrectCount !== requiredCorrectForPassing(actualRequiredCount)) {
    throw httpsError('failed-precondition', 'عدد أسئلة صفحة التدبر لا يطابق manifest المنافسة');
  }
  for (const question of page.questions) {
    if (!question || typeof question.question !== 'string' || !question.question.trim() ||
        !Array.isArray(question.options) || question.options.length < 2 ||
        question.options.some((option) => typeof option !== 'string' || !option.trim())) {
      throw httpsError('failed-precondition', 'محتوى أسئلة صفحة التدبر غير مكتمل');
    }
  }
  const hasReadableText = typeof page.tadabburText === 'string' && page.tadabburText.trim().length > 0;
  const hasExplanationAudio = typeof page.explanationAudioUrl === 'string' &&
    page.explanationAudioUrl.startsWith('https://');
  if (!hasReadableText && !hasExplanationAudio) {
    throw httpsError('failed-precondition', 'صفحة التدبر لا تحتوي نصًا أو صوتًا معتمدًا');
  }
  const publicContent = { ...page };
  delete publicContent.contentHash;
  if (sha256(stableJson(publicContent)) !== page.contentHash) {
    throw httpsError('failed-precondition', 'بصمة صفحة التدبر لا تطابق محتواها');
  }
}

function verifyPrivateAnswerKeys(keys, page) {
  if (!keys || keys.schemaVersion !== 1 || keys.contentHash !== page.contentHash ||
      keys.questionCategory !== page.questionCategory || !Array.isArray(keys.correctIndexes) ||
      keys.correctIndexes.length !== page.questions.length ||
      keys.correctIndexes.some((index, questionIndex) =>
        !Number.isInteger(index) || index < 0 || index >= page.questions[questionIndex].options.length)) {
    throw httpsError('failed-precondition', 'مفتاح إجابة الصفحة لا يطابق المحتوى المعتمد');
  }
  const unsignedKeys = { ...keys };
  delete unsignedKeys.answerKeyHash;
  if (typeof keys.answerKeyHash !== 'string' ||
      sha256(stableJson(unsignedKeys)) !== keys.answerKeyHash) {
    throw httpsError('failed-precondition', 'تعذر التحقق من مفتاح إجابة الصفحة');
  }
  return keys.correctIndexes;
}

function verifyParticipantState({ uid, competition, cycle, progress, nowMillis }) {
  if (!competition || competition.type !== 'tadabbur' || competition.status !== 'active' ||
      competition.manifestState !== 'ready' || competition.renewalState != null ||
      competition.isRewarded === true || competition.cycleId !== cycle.cycleId ||
      !Array.isArray(competition.participants) || !competition.participants.includes(uid)) {
    throw httpsError('permission-denied', 'لا تملك عضوية فعالة في دورة هذه المنافسة');
  }
  const start = millis(competition.startDate);
  const end = millis(competition.endDate);
  if (start === null || end === null || nowMillis < start || nowMillis >= end) {
    throw httpsError('failed-precondition', 'المنافسة خارج فترة النشاط الحالية');
  }
  if (!cycle || cycle.status !== 'ready' || cycle.cycleId !== competition.cycleId ||
      !Number.isInteger(cycle.totalEligiblePages) || cycle.totalEligiblePages < 1 ||
      !Number.isInteger(cycle.startPage) || !Number.isInteger(cycle.endPage) ||
      cycle.startPage < 1 || cycle.endPage > MAX_QURAN_PAGE || cycle.startPage > cycle.endPage ||
      competition.startPage !== cycle.startPage || competition.endPage !== cycle.endPage ||
      competition.manifestCount !== cycle.totalEligiblePages ||
      typeof cycle.manifestHash !== 'string' || !/^[a-f0-9]{64}$/.test(cycle.manifestHash) ||
      cycle.manifestHash !== competition.manifestHash) {
    throw httpsError('failed-precondition', 'دورة المنافسة أو manifest غير جاهز');
  }
  if (!progress || progress.cycleId !== cycle.cycleId || !Array.isArray(progress.completedPages) ||
      progress.completedPages.some((page) => !Number.isInteger(page) ||
        page < cycle.startPage || page > cycle.endPage) ||
      new Set(progress.completedPages).size !== progress.completedPages.length ||
      progress.completedPages.length > cycle.totalEligiblePages ||
      progress.completedCount !== progress.completedPages.length ||
      typeof progress.rankScore !== 'number' || typeof progress.progressPercent !== 'number') {
    throw httpsError('failed-precondition', 'تقدمك في هذه الدورة غير مكتمل أو غير متطابق');
  }
  const expectedProgress = Number((progress.completedPages.length * 100 /
    cycle.totalEligiblePages).toFixed(2));
  if (Math.abs(progress.rankScore - expectedProgress) > 0.000001 ||
      Math.abs(progress.progressPercent - expectedProgress) > 0.000001) {
    throw httpsError('failed-precondition', 'مؤشرات تقدمك لا تطابق الصفحات المسجلة');
  }
}

function inputBase(data) {
  return {
    competitionId: safeDocumentId(data?.competitionId, 'معرّف المنافسة'),
    cycleId: safeDocumentId(data?.cycleId, 'معرّف الدورة'),
    pageNumber: data?.pageNumber,
  };
}

function validatePageNumber(pageNumber) {
  if (!Number.isInteger(pageNumber) || pageNumber < 1 || pageNumber > MAX_QURAN_PAGE) {
    throw httpsError('invalid-argument', 'رقم صفحة المصحف غير صالح');
  }
}

function makeRefs({ db }, uid, input) {
  const competitionRef = db.collection('competitions').doc(input.competitionId);
  const cycleRef = competitionRef.collection('tadabburCycles').doc(input.cycleId);
  return {
    competitionRef,
    cycleRef,
    manifestRef: cycleRef.collection('manifest').doc(String(input.pageNumber)),
    keysRef: cycleRef.collection('answerKeys').doc(String(input.pageNumber)),
    progressRef: competitionRef.collection('progress').doc(uid),
    attemptRef: cycleRef.collection('attempts').doc(uid)
      .collection('pages').doc(String(input.pageNumber)),
  };
}

async function readBase(transaction, refs, includeKeys = false) {
  const readRefs = [refs.competitionRef, refs.cycleRef, refs.manifestRef];
  if (includeKeys) readRefs.push(refs.keysRef);
  readRefs.push(refs.progressRef, refs.attemptRef);
  const snapshots = await transaction.getAll(...readRefs);
  let index = 0;
  return {
    competitionSnapshot: snapshots[index++],
    cycleSnapshot: snapshots[index++],
    pageSnapshot: snapshots[index++],
    ...(includeKeys ? { keysSnapshot: snapshots[index++] } : {}),
    progressSnapshot: snapshots[index++],
    attemptSnapshot: snapshots[index++],
  };
}

function validateBaseSnapshots({ uid, input, snapshots, nowMillis }) {
  const competition = snapshots.competitionSnapshot.exists
    ? snapshots.competitionSnapshot.data() : null;
  const cycle = snapshots.cycleSnapshot.exists ? snapshots.cycleSnapshot.data() : null;
  const progress = snapshots.progressSnapshot.exists ? snapshots.progressSnapshot.data() : null;
  if (!competition || !cycle) {
    throw httpsError('not-found', 'المنافسة أو الدورة غير موجودة');
  }
  verifyParticipantState({ uid, competition, cycle, progress, nowMillis });
  if (!snapshots.pageSnapshot.exists) {
    throw httpsError('not-found', 'هذه الصفحة غير مدرجة في منافسة التدبر');
  }
  const page = snapshots.pageSnapshot.data();
  verifyPublicPage(page, input.pageNumber);
  return { competition, cycle, page, progress };
}

function makeNewAttempt({ input, page, uid, attemptNumber, deps }) {
  return {
    schemaVersion: 1,
    competitionId: input.competitionId,
    cycleId: input.cycleId,
    uid,
    pageNumber: input.pageNumber,
    contentHash: page.contentHash,
    attemptId: crypto.randomBytes(16).toString('hex'),
    attemptNumber,
    status: 'in_progress',
    answers: {},
    requiredQuestionCount: page.requiredQuestionCount,
    requiredCorrectCount: page.requiredCorrectCount,
    startedAt: deps.serverTimestamp(),
    updatedAt: deps.serverTimestamp(),
  };
}

async function handleBeginTadabburCompetitionPage(data, context, deps) {
  const uid = authenticatedUid(context);
  const input = inputBase(data);
  validatePageNumber(input.pageNumber);
  const refs = makeRefs(deps, uid, input);
  return deps.db.runTransaction(async (transaction) => {
    const nowMillis = deps.now();
    const snapshots = await readBase(transaction, refs);
    const { cycle, page, progress } = validateBaseSnapshots({ uid, input, snapshots, nowMillis });
    if (input.pageNumber < cycle.startPage || input.pageNumber > cycle.endPage) {
      throw httpsError('failed-precondition', 'الصفحة خارج نطاق دورة المنافسة');
    }
    if (progress.completedPages.includes(input.pageNumber)) {
      return {
        success: true,
        status: 'completed',
        completedCount: progress.completedPages.length,
        totalEligiblePages: cycle.totalEligiblePages,
      };
    }

    const existing = snapshots.attemptSnapshot.exists ? snapshots.attemptSnapshot.data() : null;
    if (existing && (existing.cycleId !== input.cycleId ||
        existing.competitionId !== input.competitionId || existing.uid !== uid ||
        existing.pageNumber !== input.pageNumber || existing.contentHash !== page.contentHash)) {
      throw httpsError('failed-precondition', 'محاولة الصفحة لا تطابق محتوى الدورة الحالية');
    }
    if (existing?.status === 'passed') {
      throw httpsError('failed-precondition', 'المحاولة مكتملة لكن الصفحة غير موجودة في تقدمك');
    }
    if (existing?.status === 'in_progress') {
      if (typeof existing.attemptId !== 'string' || !existing.attemptId ||
          !existing.answers || typeof existing.answers !== 'object') {
        throw httpsError('failed-precondition', 'بيانات محاولة الصفحة غير مكتملة');
      }
      return {
        success: true,
        status: 'in_progress',
        attemptId: existing.attemptId,
        attemptNumber: existing.attemptNumber,
        requiredQuestionCount: page.requiredQuestionCount,
        requiredCorrectCount: page.requiredCorrectCount,
        // Older attempts stored isCorrect per answer; never echo them.
        answers: {},
      };
    }
    if (existing && existing.status !== 'failed') {
      throw httpsError('failed-precondition', 'حالة محاولة الصفحة غير معروفة');
    }

    const attemptNumber = existing ? Number(existing.attemptNumber) + 1 : 1;
    if (!Number.isSafeInteger(attemptNumber) || attemptNumber < 1) {
      throw httpsError('failed-precondition', 'رقم محاولة الصفحة غير صالح');
    }
    const attempt = makeNewAttempt({ input, page, uid, attemptNumber, deps });
    transaction.set(refs.attemptRef, attempt);
    return {
      success: true,
      status: 'in_progress',
      attemptId: attempt.attemptId,
      attemptNumber,
      requiredQuestionCount: page.requiredQuestionCount,
      requiredCorrectCount: page.requiredCorrectCount,
      answers: {},
    };
  }, { maxAttempts: 5 });
}

/**
 * Retired per-answer grading (B2-04). Old clients still call it after the
 * deploy; it refuses without reading or writing, so it cannot leak correctness.
 */
async function handleSubmitTadabburCompetitionAnswer(_data, context) {
  authenticatedUid(context);
  throw httpsError('failed-precondition',
    'يلزم تحديث التطبيق: تُصحَّح أسئلة التدبر في المنافسة عند تسليم الصفحة كاملة');
}

/**
 * Grades a whole page in one transaction. Per-answer correctness is never
 * returned or stored on failure: participants can read their own attempt doc.
 */
async function handleSubmitTadabburCompetitionPage(data, context, deps) {
  const uid = authenticatedUid(context);
  const input = inputBase(data);
  validatePageNumber(input.pageNumber);
  const attemptId = typeof data?.attemptId === 'string' ? data.attemptId.trim() : '';
  const submitted = data?.answers;
  if (!/^[a-f0-9]{32}$/.test(attemptId) || !submitted || typeof submitted !== 'object' ||
      Array.isArray(submitted) || Object.keys(submitted).length > MAX_QUESTIONS_PER_PAGE) {
    throw httpsError('invalid-argument', 'بيانات إجابات صفحة التدبر غير صالحة');
  }
  const refs = makeRefs(deps, uid, input);
  return deps.db.runTransaction(async (transaction) => {
    const nowMillis = deps.now();
    const snapshots = await readBase(transaction, refs, true);
    const { cycle, page, progress } = validateBaseSnapshots({ uid, input, snapshots, nowMillis });
    if (input.pageNumber < cycle.startPage || input.pageNumber > cycle.endPage) {
      throw httpsError('failed-precondition', 'الصفحة خارج نطاق دورة المنافسة');
    }
    let selections;
    try {
      selections = normalizeTadabburPageSubmission(page.questions, submitted);
    } catch (_) {
      throw httpsError('invalid-argument', 'أجب عن جميع الأسئلة الإلزامية بخيارات صحيحة قبل التسليم');
    }
    if (progress.completedPages.includes(input.pageNumber)) {
      return {
        success: true,
        status: 'completed',
        alreadyCompleted: true,
        completedCount: progress.completedPages.length,
        totalEligiblePages: cycle.totalEligiblePages,
      };
    }
    const keys = snapshots.keysSnapshot.exists ? snapshots.keysSnapshot.data() : null;
    if (!keys) throw httpsError('failed-precondition', 'مفتاح إجابة الصفحة غير موجود');
    const correctIndexes = verifyPrivateAnswerKeys(keys, page);
    const attempt = snapshots.attemptSnapshot.exists ? snapshots.attemptSnapshot.data() : null;
    if (!attempt || attempt.status !== 'in_progress' || attempt.attemptId !== attemptId ||
        attempt.competitionId !== input.competitionId || attempt.cycleId !== input.cycleId ||
        attempt.uid !== uid || attempt.pageNumber !== input.pageNumber ||
        attempt.contentHash !== page.contentHash) {
      throw httpsError('failed-precondition', 'ابدأ محاولة الصفحة الحالية قبل تسليم الإجابات');
    }
    const score = scoreTadabburAnswers({
      questions: page.questions,
      correctIndexes,
      answers: selections,
    });
    const requiredCorrectCount = requiredCorrectForPassing(score.requiredCount);
    const answers = Object.fromEntries(Object.entries(selections)
      .map(([index, selectedIndex]) => [index, { selectedIndex }]));
    const now = deps.serverTimestamp();
    if (!score.passed) {
      transaction.update(refs.attemptRef, {
        answers,
        status: 'failed',
        failedAt: now,
        updatedAt: now,
      });
      return {
        success: true,
        status: 'failed',
        retryAvailable: true,
        requiredQuestionCount: score.requiredCount,
        requiredCorrectCount,
      };
    }

    const completedPages = [...new Set([...progress.completedPages, input.pageNumber])]
      .sort((a, b) => a - b);
    if (completedPages.length > cycle.totalEligiblePages) {
      throw httpsError('failed-precondition', 'تقدم الصفحة تجاوز عدد صفحات المنافسة');
    }
    const progressPercent = Number((completedPages.length * 100 / cycle.totalEligiblePages).toFixed(2));
    transaction.update(refs.attemptRef, {
      answers,
      status: 'passed',
      // G-03: participants can read this doc; keep the score server-side only.
      completedAt: now,
      updatedAt: now,
    });
    transaction.update(refs.progressRef, {
      completedPages,
      completedCount: completedPages.length,
      progressPercent,
      rankScore: progressPercent,
      rankTieAt: now,
      lastUpdated: now,
    });
    return {
      success: true,
      status: 'completed',
      completedCount: completedPages.length,
      totalEligiblePages: cycle.totalEligiblePages,
      progressPercent,
      requiredQuestionCount: score.requiredCount,
      requiredCorrectCount,
    };
  }, { maxAttempts: 5 });
}

module.exports = {
  handleBeginTadabburCompetitionPage,
  handleSubmitTadabburCompetitionAnswer,
  handleSubmitTadabburCompetitionPage,
};
