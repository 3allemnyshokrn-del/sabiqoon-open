'use strict';

const functions = require('firebase-functions/v1');
const {
  hasQuestionContent,
  hasValidPrivateQuestionKeys,
  MAX_QURAN_PAGE,
  MAX_QUESTIONS_PER_PAGE,
  migrateBoardQuestionSecrets,
  QUESTION_CATEGORIES,
  splitBoardQuestionSecrets,
  tadabburBoardPageNumber,
} = require('./tadabbur_competition_domain');

function createHttpsError(code, message) {
  return new functions.https.HttpsError(code, message);
}

function requireAuthenticated(context) {
  const uid = context?.auth?.uid;
  if (typeof uid !== 'string' || !uid.trim()) {
    throw createHttpsError('unauthenticated', 'يجب تسجيل الدخول للإجابة عن السؤال');
  }
  return uid.trim();
}

async function requireAdmin(context, db, transaction) {
  const uid = requireAuthenticated(context);
  if (context.auth.token?.admin !== true) {
    throw createHttpsError('permission-denied', 'هذه العملية متاحة للمدير فقط');
  }
  const userRef = db.collection('users').doc(uid);
  const user = transaction ? await transaction.get(userRef) : await userRef.get();
  if (!user.exists || user.data()?.role !== 'admin') {
    throw createHttpsError('permission-denied', 'تعذر التحقق من صلاحية المدير');
  }
  return uid;
}

function prepareTadabburContent(data) {
  const allowedFields = ['pageNumber', 'tadabburText', 'tadabburTeaser',
    'tadabburQuestions', 'preQuestions'];
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      Object.keys(data).some((field) => !allowedFields.includes(field))) {
    throw createHttpsError('invalid-argument', 'بيانات محتوى التدبر غير صالحة');
  }
  const { pageNumber } = data;
  if (!Number.isInteger(pageNumber) || pageNumber < 1 || pageNumber > MAX_QURAN_PAGE) {
    throw createHttpsError('invalid-argument', 'اختر رقم صفحة صحيحًا');
  }

  const boardData = {};
  for (const [field, maxLength] of [['tadabburText', 30000], ['tadabburTeaser', 3000]]) {
    if (!Object.hasOwn(data, field)) continue;
    if (typeof data[field] !== 'string' || data[field].length > maxLength ||
        (field === 'tadabburText' && !data[field].trim())) {
      throw createHttpsError('invalid-argument', 'راجع طول نص التدبر والفقرة التشويقية');
    }
    boardData[field] = data[field].trim();
  }

  for (const category of ['tadabburQuestions', 'preQuestions']) {
    if (!Object.hasOwn(data, category)) continue;
    if (!Array.isArray(data[category]) || data[category].length > MAX_QUESTIONS_PER_PAGE) {
      throw createHttpsError('invalid-argument', 'قائمة أسئلة التدبر غير صالحة');
    }
    boardData[category] = data[category].map((item) => {
      if (!item || typeof item.question !== 'string' || !item.question.trim() ||
          item.question.length > 1500 || !Array.isArray(item.options) ||
          item.options.length < 2 || item.options.length > 10 ||
          item.options.some((option) => typeof option !== 'string' ||
            !option.trim() || option.length > 400)) {
        throw createHttpsError('invalid-argument', 'راجع نص السؤال وخيارات الإجابة');
      }
      return {
        question: item.question.trim(),
        options: item.options.map((option) => option.trim()),
        correctIndex: item.correctIndex,
        second: Number.isInteger(item.second) && item.second >= 0 ? item.second : 0,
        isMandatory: category === 'tadabburQuestions',
      };
    });
  }
  if (!boardData.tadabburText && !boardData.tadabburTeaser &&
      !boardData.tadabburQuestions?.length && !boardData.preQuestions?.length) {
    throw createHttpsError('invalid-argument', 'أضف نصًا أو أسئلة قبل الحفظ');
  }
  try {
    return { pageNumber, ...splitBoardQuestionSecrets(boardData) };
  } catch (error) {
    if (!(error instanceof TypeError)) throw error;
    throw createHttpsError('invalid-argument', 'حدّد إجابة صحيحة صالحة لكل سؤال');
  }
}

/** Saves content for one physical page, keeping the web client's legacy questions intact. */
async function handleSaveTadabburContent(data, context, deps) {
  requireAuthenticated(context);
  if (context.auth.token?.admin !== true) {
    throw createHttpsError('permission-denied', 'هذه العملية متاحة للمدير فقط');
  }
  const { pageNumber, publicBoard, answerKeys } = prepareTadabburContent(data);
  const boards = deps.db.collection('boards');
  return deps.db.runTransaction(async (transaction) => {
    await requireAdmin(context, deps.db, transaction);
    const matches = await Promise.all(['pageNumber', 'boardId'].map((field) =>
      transaction.get(boards.where(field, '==', pageNumber).limit(2)),
    ));
    const found = new Map(matches.flatMap((result) => result.docs.map((doc) => [doc.id, doc])));
    if (found.size > 1) {
      throw createHttpsError('failed-precondition', 'توجد أكثر من لوحة لهذا الرقم. راجع الصفحة قبل الحفظ.');
    }
    const existing = found.values().next().value;
    const boardRef = existing?.ref ?? boards.doc(`page-${pageNumber}`);
    if (!existing && (await transaction.get(boardRef)).exists) {
      throw createHttpsError('failed-precondition', 'توجد لوحة أخرى بهذا المعرّف. راجع الصفحة قبل الحفظ.');
    }
    const current = existing?.data();
    if (current && (current.pageNumber ?? current.boardId) !== pageNumber) {
      throw createHttpsError('failed-precondition', 'رقم الصفحة المخزّن غير مطابق. راجع الصفحة قبل الحفظ.');
    }
    const now = deps.serverTimestamp();
    transaction.set(boardRef, {
      ...(!existing && {
        pageNumber,
        boardId: pageNumber,
        partId: Math.min(30, Math.max(1, Math.floor((pageNumber - 2) / 20) + 1)),
        title: `صفحة ${pageNumber}`,
        createdAt: now,
      }),
      ...publicBoard,
      hasTadabbur: true,
      updatedAt: now,
    }, { merge: true });
    if (Object.hasOwn(answerKeys, 'tadabburQuestions') || Object.hasOwn(answerKeys, 'preQuestions')) {
      transaction.set(deps.db.collection('tadabburAnswerKeys').doc(boardRef.id), {
        ...answerKeys,
        updatedAt: now,
      }, { merge: true });
    }
    return { success: true, boardDocId: boardRef.id };
  });
}

function normalizeQuestionCategory(value) {
  if (!QUESTION_CATEGORIES.includes(value)) {
    throw createHttpsError('invalid-argument', 'نوع السؤال غير صالح');
  }
  return value;
}

function validateQuestionContent(question, selectedIndex) {
  if (!question || typeof question !== 'object' || !Array.isArray(question.options) ||
      question.options.length < 2 || !Number.isInteger(selectedIndex) ||
      selectedIndex < 0 || selectedIndex >= question.options.length) {
    throw createHttpsError('invalid-argument', 'بيانات السؤال أو الإجابة غير صالحة');
  }
}

function hasPrivateAnswerKeys(answerKeys) {
  return answerKeys && answerKeys.schemaVersion === 1;
}

const ACTIVE_MEMBERSHIP_SCAN_LIMIT = 50;

function timeMillis(value) {
  if (value && typeof value.toMillis === 'function') return value.toMillis();
  if (value instanceof Date) return value.getTime();
  return null;
}

function isPageInActiveTadabburCompetition(pageNumber, competitionDocs, nowMillis) {
  if (!Number.isInteger(pageNumber)) return false;
  return competitionDocs.some((doc) => {
    const competition = doc.data() || {};
    const start = timeMillis(competition.startDate);
    const end = timeMillis(competition.endDate);
    return competition.type === 'tadabbur' && competition.status === 'active' &&
      start !== null && end !== null && start <= nowMillis && nowMillis < end &&
      Number.isInteger(competition.startPage) && Number.isInteger(competition.endPage) &&
      competition.startPage <= pageNumber && pageNumber <= competition.endPage;
  });
}

/** Verifies an answer without returning the correct option to the client. */
async function handleCheckBoardQuestionAnswer(data, context, deps) {
  const uid = requireAuthenticated(context);
  const boardDocId = typeof data?.boardDocId === 'string' ? data.boardDocId.trim() : '';
  if (!boardDocId || boardDocId.includes('/')) {
    throw createHttpsError('invalid-argument', 'معرّف الصفحة غير صالح');
  }
  const category = normalizeQuestionCategory(data?.category);
  const questionIndex = data?.questionIndex;
  const selectedIndex = data?.selectedIndex;
  if (!Number.isInteger(questionIndex) || questionIndex < 0 ||
      !Number.isInteger(selectedIndex) || selectedIndex < 0) {
    throw createHttpsError('invalid-argument', 'رقم السؤال أو الاختيار غير صالح');
  }

  const boardRef = deps.db.collection('boards').doc(boardDocId);
  const keysRef = deps.db.collection('tadabburAnswerKeys').doc(boardDocId);
  const nowMillis = typeof deps.now === 'function' ? deps.now() : Date.now();
  // Bounded: the caller's own active memberships (existing participants+endDate index).
  const activeMemberships = deps.db.collection('competitions')
    .where('participants', 'array-contains', uid)
    .where('endDate', '>', new Date(nowMillis))
    .orderBy('endDate')
    .limit(ACTIVE_MEMBERSHIP_SCAN_LIMIT)
    .get();
  const [boardSnapshot, membershipsSnapshot] = await Promise.all([boardRef.get(), activeMemberships]);
  if (!boardSnapshot.exists) throw createHttpsError('not-found', 'الصفحة غير موجودة');
  const board = boardSnapshot.data() || {};
  if (isPageInActiveTadabburCompetition(tadabburBoardPageNumber(board), membershipsSnapshot.docs, nowMillis)) {
    // B2-05: competition pages are graded only as a whole page; this check
    // must not become an answer oracle for the caller's own competition.
    throw createHttpsError('permission-denied',
      'أسئلة هذه الصفحة ضمن منافسة تدبر تشارك فيها، وتُصحَّح عند تسليم الصفحة كاملة في المنافسة');
  }
  const keysSnapshot = await keysRef.get();
  const questions = board[category];
  const question = Array.isArray(questions) ? questions[questionIndex] : null;
  validateQuestionContent(question, selectedIndex);

  let correctIndex;
  if (keysSnapshot.exists) {
    const keys = keysSnapshot.data() || {};
    if (!hasPrivateAnswerKeys(keys)) {
      throw createHttpsError('failed-precondition', 'مفاتيح إجابات الصفحة تحتاج إلى تحديث إداري');
    }
    const categoryKeys = keys[category];
    if (Array.isArray(categoryKeys)) {
      if (categoryKeys.length !== questions.length) {
        throw createHttpsError('failed-precondition', 'مفتاح إجابة هذا السؤال غير مكتمل');
      }
      correctIndex = categoryKeys[questionIndex];
    } else if (Object.prototype.hasOwnProperty.call(question, 'correctIndex')) {
      // Category-level fallback supports boards whose other question categories
      // have been migrated or edited at different times.
      correctIndex = question.correctIndex;
    } else {
      throw createHttpsError('failed-precondition', 'مفتاح إجابة هذا السؤال غير مكتمل');
    }
  } else {
    // Backward-compatible read while older boards are migrated in bounded pages.
    correctIndex = question.correctIndex;
  }
  if (!Number.isInteger(correctIndex) || correctIndex < 0 || correctIndex >= question.options.length) {
    throw createHttpsError('failed-precondition', 'مفتاح إجابة هذا السؤال غير صالح');
  }
  return { success: true, isCorrect: selectedIndex === correctIndex };
}

function containsPublicAnswerKeys(board) {
  return QUESTION_CATEGORIES.some((category) =>
    Array.isArray(board?.[category]) && board[category].some((question) =>
      question && Object.prototype.hasOwnProperty.call(question, 'correctIndex')),
  );
}

/** Migrates a bounded, cursor-paged set of boards atomically per board. */
async function handleMigrateBoardAnswerKeys(data, context, deps) {
  await requireAdmin(context, deps.db);
  const requestedPageSize = Number(data?.pageSize ?? 20);
  if (!Number.isInteger(requestedPageSize) || requestedPageSize < 1 || requestedPageSize > 20) {
    throw createHttpsError('invalid-argument', 'حجم دفعة الترحيل يجب أن يكون بين 1 و20');
  }
  const cursor = typeof data?.cursor === 'string' ? data.cursor.trim() : '';
  if (cursor.includes('/')) {
    throw createHttpsError('invalid-argument', 'مؤشر الترحيل غير صالح');
  }
  const boards = deps.db.collection('boards');
  let query = boards.orderBy(deps.documentIdField).limit(requestedPageSize);
  if (cursor) {
    const cursorSnapshot = await boards.doc(cursor).get();
    if (!cursorSnapshot.exists) {
      throw createHttpsError('invalid-argument', 'مؤشر الترحيل غير موجود');
    }
    query = query.startAfter(cursorSnapshot);
  }
  const page = await query.get();
  let migrated = 0;
  let alreadyMigrated = 0;
  let skipped = 0;
  const invalidBoardIds = [];

  for (const candidate of page.docs) {
    const boardRef = candidate.ref;
    const keysRef = deps.db.collection('tadabburAnswerKeys').doc(candidate.id);
    try {
      const outcome = await deps.db.runTransaction(async (transaction) => {
        const [boardSnapshot, keysSnapshot] = await Promise.all([
          transaction.get(boardRef),
          transaction.get(keysRef),
        ]);
        if (!boardSnapshot.exists) return 'missing';
        const board = boardSnapshot.data() || {};
        if (!containsPublicAnswerKeys(board)) {
          const keys = keysSnapshot.data() || {};
          if (hasValidPrivateQuestionKeys(board, keys)) return 'already';
          if (!keysSnapshot.exists && !hasQuestionContent(board)) return 'skipped';
          return 'invalid';
        }
        const { publicBoard, answerKeys } = migrateBoardQuestionSecrets(
          board,
          keysSnapshot.data() || {},
        );
        transaction.set(boardRef, {
          ...publicBoard,
          answerKeysVersion: 1,
          updatedAt: deps.serverTimestamp(),
        }, { merge: true });
        transaction.set(keysRef, {
          ...answerKeys,
          migratedAt: deps.serverTimestamp(),
        }, { merge: true });
        return 'migrated';
      });
      if (outcome === 'migrated') migrated++;
      else if (outcome === 'already') alreadyMigrated++;
      else if (outcome === 'skipped') skipped++;
      else invalidBoardIds.push(candidate.id);
    } catch (_) {
      // Keep the cursor moving while making malformed records visible for review.
      invalidBoardIds.push(candidate.id);
    }
  }

  return {
    success: true,
    scanned: page.size,
    migrated,
    alreadyMigrated,
    skipped,
    invalidBoardIds,
    nextCursor: page.docs.length ? page.docs[page.docs.length - 1].id : cursor || null,
    hasMore: page.docs.length === requestedPageSize,
  };
}

module.exports = {
  handleCheckBoardQuestionAnswer,
  handleMigrateBoardAnswerKeys,
  handleSaveTadabburContent,
};
