'use strict';

const crypto = require('node:crypto');

const MINIMUM_PASS_PERCENT = 70;
const MAX_QURAN_PAGE = 604;
const MAX_QUESTIONS_PER_PAGE = 100;
const QUESTION_CATEGORIES = Object.freeze([
  'questions',
  'tadabburQuestions',
  'preQuestions',
]);

function questionList(value, category) {
  if (value == null) return [];
  if (!Array.isArray(value)) {
    throw new TypeError(`${category} must be an array`);
  }
  return value.map((item, index) => {
    if (!item || typeof item !== 'object' || Array.isArray(item)) {
      throw new TypeError(`${category}[${index}] must be an object`);
    }
    const prompt = typeof item.question === 'string' ? item.question : '';
    const options = Array.isArray(item.options)
      ? item.options.map((option) => typeof option === 'string' ? option : '')
      : [];
    const correctIndex = item.correctIndex;
    if (!prompt || options.length < 2 || options.some((option) => !option)) {
      throw new TypeError(`${category}[${index}] has incomplete question content`);
    }
    if (!Number.isInteger(correctIndex) || correctIndex < 0 || correctIndex >= options.length) {
      throw new TypeError(`${category}[${index}] has an invalid answer key`);
    }
    const publicQuestion = { ...item };
    delete publicQuestion.correctIndex;
    return {
      publicQuestion: {
        ...publicQuestion,
        second: Number.isInteger(item.second) ? item.second : 0,
        question: prompt,
        options,
        isMandatory: item.isMandatory !== false,
      },
      correctIndex,
    };
  });
}

/** Splits admin-authored board questions into public content and private keys. */
function splitBoardQuestionSecrets(boardData) {
  if (!boardData || typeof boardData !== 'object' || Array.isArray(boardData)) {
    throw new TypeError('boardData must be an object');
  }
  const publicBoard = { ...boardData };
  const answerKeys = { schemaVersion: 1 };
  for (const category of QUESTION_CATEGORIES) {
    const parsed = questionList(boardData[category], category);
    if (Object.prototype.hasOwnProperty.call(boardData, category)) {
      publicBoard[category] = parsed.map((item) => item.publicQuestion);
      answerKeys[category] = parsed.map((item) => item.correctIndex);
    }
  }
  return { publicBoard, answerKeys };
}

/**
 * Completes a migration from legacy public indexes and/or already-private
 * indexes, allowing safe recovery when categories were migrated separately.
 */
function migrateBoardQuestionSecrets(boardData, existingAnswerKeys = {}) {
  if (!boardData || typeof boardData !== 'object' || Array.isArray(boardData)) {
    throw new TypeError('boardData must be an object');
  }
  const normalizedBoard = { ...boardData };
  for (const category of QUESTION_CATEGORIES) {
    if (!Object.prototype.hasOwnProperty.call(boardData, category)) continue;
    const rawQuestions = boardData[category];
    if (rawQuestions == null) {
      normalizedBoard[category] = [];
      continue;
    }
    if (!Array.isArray(rawQuestions)) {
      throw new TypeError(`${category} must be an array`);
    }
    const oldKeys = Array.isArray(existingAnswerKeys[category])
      ? existingAnswerKeys[category]
      : [];
    normalizedBoard[category] = rawQuestions.map((question, index) => {
      if (!question || typeof question !== 'object' || Array.isArray(question)) {
        throw new TypeError(`${category}[${index}] must be an object`);
      }
      const options = question.options;
      const hasPublicKey = Object.prototype.hasOwnProperty.call(question, 'correctIndex');
      const correctIndex = hasPublicKey ? question.correctIndex : oldKeys[index];
      if (!Array.isArray(options) || !Number.isInteger(correctIndex) ||
          correctIndex < 0 || correctIndex >= options.length) {
        throw new TypeError(`${category}[${index}] has no valid migratable answer key`);
      }
      return { ...question, correctIndex };
    });
  }
  return splitBoardQuestionSecrets(normalizedBoard);
}

function hasValidPrivateQuestionKeys(board, answerKeys) {
  if (!answerKeys || answerKeys.schemaVersion !== 1) return false;
  for (const category of QUESTION_CATEGORIES) {
    const questions = board?.[category];
    if (!Array.isArray(questions) || questions.length === 0) continue;
    const keys = answerKeys[category];
    if (!Array.isArray(keys) || keys.length !== questions.length) return false;
    for (let index = 0; index < questions.length; index++) {
      const options = questions[index]?.options;
      const key = keys[index];
      if (!Array.isArray(options) || !Number.isInteger(key) || key < 0 || key >= options.length) {
        return false;
      }
    }
  }
  return true;
}

function hasQuestionContent(board) {
  return QUESTION_CATEGORIES.some((category) => {
    if (!Object.prototype.hasOwnProperty.call(board || {}, category)) return false;
    const value = board[category];
    return value != null && (!Array.isArray(value) || value.length > 0);
  });
}

function isHttpsUrl(value) {
  if (typeof value !== 'string' || !value.trim()) return false;
  try {
    return new URL(value).protocol === 'https:';
  } catch (_) {
    return false;
  }
}

/** Mirrors QuranLibrary.getExplanationUrl using the server's current config. */
function expectedExplanationAudioUrl(pageNumber, appConfig = {}) {
  if (!Number.isInteger(pageNumber) || pageNumber < 1 || pageNumber > MAX_QURAN_PAGE) {
    throw new TypeError('pageNumber must be between 1 and 604');
  }
  let baseUrl = typeof appConfig.explanationBaseUrl === 'string'
    ? appConfig.explanationBaseUrl.trim()
    : 'https://archive.org/download/qurankalemny';
  if (baseUrl.includes('archive.org/details/')) {
    baseUrl = baseUrl.replaceAll('archive.org/details/', 'archive.org/download/');
  }
  let url = `${baseUrl}/${String(pageNumber).padStart(3, '0')}.mp3`;
  const version = appConfig.explanationVersions?.[String(pageNumber)];
  if (version !== undefined && version !== null) {
    if (typeof version !== 'number' || !Number.isFinite(version)) {
      throw new TypeError('Explanation versions must be numeric');
    }
    url += `?v=${Math.trunc(version)}`;
  }
  return url;
}

function stableJson(value) {
  if (Array.isArray(value)) return `[${value.map(stableJson).join(',')}]`;
  if (value && typeof value === 'object') {
    return `{${Object.keys(value).sort().map((key) =>
      `${JSON.stringify(key)}:${stableJson(value[key])}`).join(',')}}`;
  }
  return JSON.stringify(value);
}

function deepFreeze(value) {
  if (!value || typeof value !== 'object' || Object.isFrozen(value)) return value;
  Object.freeze(value);
  for (const child of Object.values(value)) deepFreeze(child);
  return value;
}

/** Builds a public page snapshot and its server-only aligned answer keys. */
function buildTadabburPageManifest({
  boardDocId,
  board,
  answerKeys,
  appConfig = {},
  expectedAudioUrl = null,
}) {
  const pageNumber = board?.pageNumber ?? board?.boardId;
  const currentExpectedAudioUrl = expectedAudioUrl ??
    expectedExplanationAudioUrl(pageNumber, appConfig);
  if (!isEligibleTadabburBoard(board, answerKeys, currentExpectedAudioUrl)) return null;
  if (typeof boardDocId !== 'string' || !boardDocId.trim() || boardDocId.length > 128 ||
      boardDocId.includes('/')) {
    throw new TypeError('boardDocId must be a valid document id');
  }

  const questions = Array.isArray(board.tadabburQuestions) && board.tadabburQuestions.length
    ? board.tadabburQuestions
    : board.questions;
  const questionCategory = questions === board.tadabburQuestions && questions.length
    ? 'tadabburQuestions'
    : 'questions';
  const indexes = answerKeys[questionCategory];
  const publicQuestions = questions.map((question) => ({
    second: Number.isInteger(question.second) ? question.second : 0,
    question: question.question,
    options: [...question.options],
    isMandatory: question.isMandatory !== false,
  }));
  const requiredQuestionCount = publicQuestions.filter((question) => question.isMandatory).length;
  const audio = board.tadabburAudioAvailability;
  const audioUrl = audio?.status === 'verified' && audio.url === currentExpectedAudioUrl
    ? audio.url
    : null;
  const publicContent = {
    schemaVersion: 1,
    pageNumber,
    boardDocId: boardDocId.trim(),
    questionCategory,
    tadabburText: typeof board.tadabburText === 'string' && board.tadabburText.trim()
      ? board.tadabburText
      : null,
    explanationAudioUrl: audioUrl,
    questions: publicQuestions,
    requiredQuestionCount,
    requiredCorrectCount: requiredCorrectForPassing(requiredQuestionCount),
  };
  const contentHash = crypto.createHash('sha256').update(stableJson(publicContent)).digest('hex');
  const privateAnswerKeys = {
    schemaVersion: 1,
    contentHash,
    questionCategory,
    correctIndexes: [...indexes],
  };
  privateAnswerKeys.answerKeyHash = crypto.createHash('sha256')
    .update(stableJson(privateAnswerKeys))
    .digest('hex');
  return deepFreeze({
    documentId: String(pageNumber),
    publicPage: { ...publicContent, contentHash },
    privateAnswerKeys,
  });
}

/** Builds a bounded sorted snapshot; it does not persist the whole list as one document. */
function buildTadabburManifestSnapshot({
  entries,
  startPage,
  endPage,
  cycleId,
  appConfig = {},
}) {
  if (!Array.isArray(entries) || typeof cycleId !== 'string' || !cycleId.trim() ||
      cycleId.length > 128 || cycleId.includes('/') || !Number.isInteger(startPage) ||
      !Number.isInteger(endPage) || startPage < 1 || endPage > MAX_QURAN_PAGE ||
      startPage > endPage) {
    throw new TypeError('A valid cycle id, page range, and entry list are required');
  }
  const seenPages = new Set();
  const seenBoardDocIds = new Set();
  const pages = [];
  for (const entry of entries) {
    const pageNumber = entry?.board?.pageNumber ?? entry?.board?.boardId;
    if (!Number.isInteger(pageNumber) || pageNumber < startPage || pageNumber > endPage) continue;
    if (seenPages.has(pageNumber)) {
      throw new TypeError(`Duplicate board documents for page ${pageNumber}`);
    }
    if (typeof entry?.boardDocId === 'string' && seenBoardDocIds.has(entry.boardDocId)) {
      throw new TypeError(`Duplicate board document ${entry.boardDocId}`);
    }
    seenPages.add(pageNumber);
    if (typeof entry?.boardDocId === 'string') seenBoardDocIds.add(entry.boardDocId);
    const page = buildTadabburPageManifest({ ...entry, appConfig });
    if (!page) continue;
    pages.push(page);
  }
  pages.sort((left, right) => left.publicPage.pageNumber - right.publicPage.pageNumber);
  if (pages.length === 0) {
    throw new TypeError('No eligible Tadabbur pages exist in the selected range');
  }
  return deepFreeze({
    schemaVersion: 1,
    cycleId: cycleId.trim(),
    startPage,
    endPage,
    totalEligiblePages: pages.length,
    pages,
  });
}

/** The page a board covers: `pageNumber`, or legacy `boardId` when absent. */
function tadabburBoardPageNumber(board) {
  return board?.pageNumber ?? board?.boardId;
}

/** A page is eligible only when both explanation and required questions exist. */
function isEligibleTadabburBoard(board, answerKeys, expectedExplanationUrl = null) {
  if (!board || !answerKeys || answerKeys.schemaVersion !== 1) return false;
  const pageNumber = tadabburBoardPageNumber(board);
  if (!Number.isInteger(pageNumber) || pageNumber < 1 || pageNumber > MAX_QURAN_PAGE) {
    return false;
  }
  const questions = Array.isArray(board.tadabburQuestions) && board.tadabburQuestions.length
    ? board.tadabburQuestions
    : Array.isArray(board.questions) ? board.questions : [];
  if (questions.length > MAX_QUESTIONS_PER_PAGE) return false;
  const keyCategory = questions === board.tadabburQuestions && questions.length
    ? 'tadabburQuestions'
    : 'questions';
  const keys = answerKeys[keyCategory];
  if (!Array.isArray(keys) || keys.length !== questions.length) return false;
  const hasReadableText = typeof board.tadabburText === 'string' && board.tadabburText.trim().length > 0;
  const audio = board.tadabburAudioAvailability;
  const hasVerifiedAudio = audio && audio.status === 'verified' && isHttpsUrl(audio.url) &&
    typeof audio.contentVersion === 'string' && audio.contentVersion === audio.url &&
    (expectedExplanationUrl == null || audio.url === expectedExplanationUrl);
  if (!hasReadableText && !hasVerifiedAudio) return false;
  const requiredIndexes = [];
  for (let index = 0; index < questions.length; index++) {
    const question = questions[index];
    if (!question || typeof question.question !== 'string' || !question.question.trim() ||
        !Array.isArray(question.options) || question.options.length < 2 ||
        question.options.some((option) => typeof option !== 'string' || !option.trim()) ||
        !Number.isInteger(keys[index]) || keys[index] < 0 || keys[index] >= question.options.length) {
      return false;
    }
    if (question.isMandatory !== false) requiredIndexes.push(index);
  }
  return requiredIndexes.length > 0;
}

function requiredCorrectForPassing(requiredCount) {
  if (!Number.isInteger(requiredCount) || requiredCount < 0) {
    throw new TypeError('requiredCount must be a non-negative integer');
  }
  return Math.ceil(requiredCount * MINIMUM_PASS_PERCENT / 100);
}

/** Scores the submitted choice for every mandatory question against private keys. */
function scoreTadabburAnswers({ questions, correctIndexes, answers }) {
  if (!Array.isArray(questions) || !Array.isArray(correctIndexes) ||
      correctIndexes.length !== questions.length) {
    throw new TypeError('Question content and private answer keys must align');
  }
  const submittedAnswers = answers && typeof answers === 'object' ? answers : {};
  let requiredCount = 0;
  let answeredCount = 0;
  let correctCount = 0;
  for (let index = 0; index < questions.length; index++) {
    if (questions[index]?.isMandatory === false) continue;
    requiredCount++;
    const selected = submittedAnswers[String(index)];
    if (!Number.isInteger(selected) || selected < 0 || selected >= questions[index].options.length) continue;
    answeredCount++;
    if (selected === correctIndexes[index]) correctCount++;
  }
  const complete = requiredCount > 0 && answeredCount === requiredCount;
  const percent = requiredCount === 0 ? 0 : (correctCount * 100) / requiredCount;
  return {
    requiredCount,
    answeredCount,
    correctCount,
    percent,
    complete,
    passed: complete && correctCount >= requiredCorrectForPassing(requiredCount),
  };
}

/**
 * Validates a whole-page submission `{ "<questionIndex>": selectedIndex }`.
 * Every mandatory question must be answered; optional ones may be omitted.
 * Returns a clean selection map; throws TypeError on any invalid entry.
 */
function normalizeTadabburPageSubmission(questions, submitted) {
  if (!Array.isArray(questions) || questions.length === 0 ||
      !submitted || typeof submitted !== 'object' || Array.isArray(submitted)) {
    throw new TypeError('Invalid Tadabbur page submission');
  }
  const entries = Object.entries(submitted);
  if (entries.length > questions.length) {
    throw new TypeError('Too many Tadabbur answers');
  }
  const selections = {};
  for (const [key, selectedIndex] of entries) {
    const index = Number(key);
    const question = questions[index];
    if (!Number.isInteger(index) || String(index) !== key || !question ||
        !Array.isArray(question.options) || !Number.isInteger(selectedIndex) ||
        selectedIndex < 0 || selectedIndex >= question.options.length) {
      throw new TypeError('Invalid Tadabbur answer entry');
    }
    selections[key] = selectedIndex;
  }
  questions.forEach((question, index) => {
    if (question?.isMandatory !== false && !Object.hasOwn(selections, String(index))) {
      throw new TypeError('Mandatory Tadabbur question unanswered');
    }
  });
  return selections;
}

module.exports = {
  MAX_QURAN_PAGE,
  MAX_QUESTIONS_PER_PAGE,
  MINIMUM_PASS_PERCENT,
  QUESTION_CATEGORIES,
  buildTadabburManifestSnapshot,
  buildTadabburPageManifest,
  expectedExplanationAudioUrl,
  hasQuestionContent,
  hasValidPrivateQuestionKeys,
  isEligibleTadabburBoard,
  migrateBoardQuestionSecrets,
  normalizeTadabburPageSubmission,
  requiredCorrectForPassing,
  scoreTadabburAnswers,
  splitBoardQuestionSecrets,
  tadabburBoardPageNumber,
};
