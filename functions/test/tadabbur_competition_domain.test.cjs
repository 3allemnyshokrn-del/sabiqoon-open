'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const {
  MAX_QUESTIONS_PER_PAGE,
  buildTadabburManifestSnapshot,
  buildTadabburPageManifest,
  expectedExplanationAudioUrl,
  isEligibleTadabburBoard,
  migrateBoardQuestionSecrets,
  normalizeTadabburPageSubmission,
  requiredCorrectForPassing,
  scoreTadabburAnswers,
  splitBoardQuestionSecrets,
} = require('../tadabbur_competition_domain');

const question = (correctIndex, isMandatory = true) => ({
  second: 0,
  question: 'ما المعنى؟',
  options: ['المعنى الأول', 'المعنى الثاني', 'المعنى الثالث'],
  correctIndex,
  isMandatory,
});

describe('Tadabbur competition foundation', () => {
  it('matches the app audio URL builder including Archive details URLs and versions', () => {
    assert.equal(expectedExplanationAudioUrl(2, {
      explanationBaseUrl: 'https://archive.org/details/example',
      explanationVersions: { '2': 4 },
    }), 'https://archive.org/download/example/002.mp3?v=4');
    assert.equal(expectedExplanationAudioUrl(604, {}),
      'https://archive.org/download/qurankalemny/604.mp3');
    assert.equal(expectedExplanationAudioUrl(2, {
      explanationBaseUrl: '',
      explanationVersions: { '2': 4.9 },
    }), '/002.mp3?v=4');
    assert.throws(() => expectedExplanationAudioUrl(2, {
      explanationVersions: { '2': '4' },
    }), /must be numeric/);
  });

  it('builds an immutable public snapshot and separates the aligned answer keys', () => {
    const board = {
      pageNumber: 2,
      tadabburText: 'نص تدبر ثابت',
      tadabburQuestions: [question(2), question(1), question(0, false), question(0)],
    };
    const page = buildTadabburPageManifest({
      boardDocId: 'board-2',
      board,
      answerKeys: { schemaVersion: 1, tadabburQuestions: [2, 1, 0, 0] },
    });
    assert.equal(page.documentId, '2');
    assert.equal(page.publicPage.requiredQuestionCount, 3);
    assert.equal(page.publicPage.requiredCorrectCount, 3);
    assert.equal(page.privateAnswerKeys.contentHash, page.publicPage.contentHash);
    assert.deepEqual(page.privateAnswerKeys.correctIndexes, [2, 1, 0, 0]);
    assert.ok(page.publicPage.questions.every((item) => !('correctIndex' in item)));
    assert.equal('answerKeyHash' in page.publicPage, false);
    assert.ok(Object.isFrozen(page));
    assert.ok(Object.isFrozen(page.publicPage.questions[0].options));
    assert.throws(() => {
      page.publicPage.questions[0].options[0] = 'تعديل بعد البناء';
    }, TypeError);
    const alternateKeySnapshot = buildTadabburPageManifest({
      boardDocId: 'board-2',
      board,
      answerKeys: { schemaVersion: 1, tadabburQuestions: [1, 1, 0, 0] },
    });
    assert.equal(alternateKeySnapshot.publicPage.contentHash, page.publicPage.contentHash);
    assert.notEqual(alternateKeySnapshot.privateAnswerKeys.answerKeyHash,
      page.privateAnswerKeys.answerKeyHash);
    const rebuilt = buildTadabburPageManifest({
      boardDocId: 'board-2',
      board,
      answerKeys: { schemaVersion: 1, tadabburQuestions: [2, 1, 0, 0] },
    });
    assert.equal(rebuilt.publicPage.contentHash, page.publicPage.contentHash);
    board.tadabburQuestions[0].options[0] = 'تغير بعد البناء';
    assert.equal(page.publicPage.questions[0].options[0], 'المعنى الأول');
    const changed = buildTadabburPageManifest({
      boardDocId: 'board-2',
      board,
      answerKeys: { schemaVersion: 1, tadabburQuestions: [2, 1, 0, 0] },
    });
    assert.notEqual(changed.publicPage.contentHash, page.publicPage.contentHash);
  });

  it('requires current config match for audio-only pages and rejects duplicate eligible page numbers', () => {
    const board = {
      pageNumber: 15,
      tadabburQuestions: [question(1)],
      tadabburAudioAvailability: {
        status: 'verified',
        url: 'https://audio.example/015.mp3',
        contentVersion: 'https://audio.example/015.mp3',
      },
    };
    assert.equal(buildTadabburPageManifest({
      boardDocId: 'audio-15',
      board,
      answerKeys: { schemaVersion: 1, tadabburQuestions: [1] },
      expectedAudioUrl: 'https://audio.example/changed.mp3',
    }), null);
    const entry = {
      boardDocId: 'audio-15',
      board,
      answerKeys: { schemaVersion: 1, tadabburQuestions: [1] },
      expectedAudioUrl: 'https://audio.example/015.mp3',
    };
    const audioPage = buildTadabburPageManifest(entry);
    assert.equal(audioPage.publicPage.explanationAudioUrl, 'https://audio.example/015.mp3');
    assert.throws(() => buildTadabburManifestSnapshot({
      entries: [entry, { ...entry, boardDocId: 'duplicate-15' }],
      startPage: 10,
      endPage: 20,
      cycleId: 'cycle-1',
    }), /Duplicate board documents/);
    assert.throws(() => buildTadabburManifestSnapshot({
      entries: [
        entry,
        { ...entry, board: { ...board, pageNumber: 16 } },
      ],
      startPage: 10,
      endPage: 20,
      cycleId: 'cycle-1',
    }), /Duplicate board document audio-15/);
  });

  it('sorts and freezes eligible pages by page number and rejects an empty manifest', () => {
    const makeEntry = (pageNumber) => ({
      boardDocId: `board-${pageNumber}`,
      board: { pageNumber, tadabburText: `نص ${pageNumber}`, tadabburQuestions: [question(0)] },
      answerKeys: { schemaVersion: 1, tadabburQuestions: [0] },
    });
    const snapshot = buildTadabburManifestSnapshot({
      entries: [makeEntry(4), makeEntry(2), makeEntry(1)],
      startPage: 2,
      endPage: 4,
      cycleId: 'cycle-2',
    });
    assert.equal(snapshot.cycleId, 'cycle-2');
    assert.deepEqual(snapshot.pages.map((page) => page.publicPage.pageNumber), [2, 4]);
    assert.equal(snapshot.totalEligiblePages, 2);
    assert.ok(Object.isFrozen(snapshot.pages));
    assert.throws(() => snapshot.pages.push(makeEntry(5)), TypeError);
    const noExplanation = makeEntry(1);
    noExplanation.board = {
      pageNumber: 1,
      tadabburQuestions: [question(0)],
    };
    assert.throws(() => buildTadabburManifestSnapshot({
      entries: [noExplanation],
      startPage: 1,
      endPage: 1,
      cycleId: 'cycle-3',
    }), /No eligible Tadabbur pages/);
    assert.throws(() => buildTadabburManifestSnapshot({
      entries: [makeEntry(2)],
      startPage: 2,
      endPage: 2,
      cycleId: `${'x'.repeat(129)}`,
    }), /valid cycle id/);
  });

  it('keeps answer indexes out of public board questions', () => {
    const { publicBoard, answerKeys } = splitBoardQuestionSecrets({
      tadabburText: 'تدبر مقروء',
      questions: [question(2)],
      tadabburQuestions: [question(1)],
      preQuestions: [question(0, false)],
    });
    assert.equal('correctIndex' in publicBoard.tadabburQuestions[0], false);
    assert.equal('correctIndex' in publicBoard.questions[0], false);
    assert.deepEqual(answerKeys, {
      schemaVersion: 1,
      questions: [2],
      tadabburQuestions: [1],
      preQuestions: [0],
    });
  });

  it('preserves unrelated question metadata and display text during migration', () => {
    const { publicBoard } = splitBoardQuestionSecrets({
      questions: [{
        ...question(1),
        question: '  نص السؤال  ',
        options: [' اختيار أ ', 'اختيار ب', 'اختيار ج'],
        customDisplayData: { source: 'legacy' },
      }],
    });
    assert.equal(publicBoard.questions[0].question, '  نص السؤال  ');
    assert.deepEqual(publicBoard.questions[0].options, [' اختيار أ ', 'اختيار ب', 'اختيار ج']);
    assert.deepEqual(publicBoard.questions[0].customDisplayData, { source: 'legacy' });
    assert.equal('correctIndex' in publicBoard.questions[0], false);
  });

  it('rejects malformed answer keys instead of silently defaulting to option zero', () => {
    assert.throws(() => splitBoardQuestionSecrets({ questions: [question(undefined)] }), /invalid answer key/);
  });

  it('migrates mixed public/private categories without losing private keys', () => {
    const board = {
      questions: [question(2)],
      tadabburQuestions: [{ ...question(undefined), correctIndex: undefined }],
      preQuestions: [],
    };
    delete board.tadabburQuestions[0].correctIndex;
    const migrated = migrateBoardQuestionSecrets(board, {
      schemaVersion: 1,
      tadabburQuestions: [1],
    });
    assert.equal('correctIndex' in migrated.publicBoard.questions[0], false);
    assert.equal('correctIndex' in migrated.publicBoard.tadabburQuestions[0], false);
    assert.deepEqual(migrated.answerKeys.questions, [2]);
    assert.deepEqual(migrated.answerKeys.tadabburQuestions, [1]);
  });

  it('requires readable text or explicitly verified versioned HTTPS audio plus required questions', () => {
    const board = {
      pageNumber: 15,
      tadabburQuestions: [{ ...question(undefined), isMandatory: true }],
    };
    const keys = { schemaVersion: 1, tadabburQuestions: [1] };
    assert.equal(isEligibleTadabburBoard(board, keys), false);
    assert.equal(isEligibleTadabburBoard({ ...board, tadabburText: 'نص' }, keys), true);
    assert.equal(isEligibleTadabburBoard({
      ...board,
      tadabburAudioAvailability: {
        status: 'verified',
        url: 'https://audio.example/page.mp3',
        contentVersion: 'https://audio.example/page.mp3',
      },
    }, keys), true);
    assert.equal(isEligibleTadabburBoard({
      ...board,
      tadabburText: 'نص',
      tadabburQuestions: [{ ...question(0), options: ['اختيار', '  '] }],
    }, { schemaVersion: 1, tadabburQuestions: [0] }), false);
    assert.equal(isEligibleTadabburBoard({
      ...board,
      tadabburAudioAvailability: {
        status: 'verified',
        url: 'http://audio.example/page.mp3',
        contentVersion: 'http://audio.example/page.mp3',
      },
    }, keys), false);
    assert.equal(isEligibleTadabburBoard({
      ...board,
      pageNumber: 605,
      tadabburText: 'نص',
    }, keys), false);
    assert.equal(isEligibleTadabburBoard({
      ...board,
      tadabburAudioAvailability: {
        status: 'verified',
        url: 'https://audio.example/page.mp3',
        contentVersion: 'https://audio.example/page.mp3',
      },
    }, keys, 'https://audio.example/changed-page.mp3'), false);
    assert.equal(isEligibleTadabburBoard({
      pageNumber: 16,
      tadabburText: 'نص',
      tadabburQuestions: Array.from({ length: MAX_QUESTIONS_PER_PAGE + 1 }, () => question(0)),
    }, {
      schemaVersion: 1,
      tadabburQuestions: Array.from({ length: MAX_QUESTIONS_PER_PAGE + 1 }, () => 0),
    }), false);
  });

  it('uses 70 percent rounded up and requires every mandatory question answered', () => {
    assert.equal(requiredCorrectForPassing(3), 3);
    assert.equal(requiredCorrectForPassing(4), 3);
    assert.equal(requiredCorrectForPassing(5), 4);
    const questions = [question(0), question(1), question(2), question(0, false)];
    assert.deepEqual(scoreTadabburAnswers({
      questions,
      correctIndexes: [0, 1, 2, 0],
      answers: { '0': 0, '1': 1 },
    }), {
      requiredCount: 3,
      answeredCount: 2,
      correctCount: 2,
      percent: 200 / 3,
      complete: false,
      passed: false,
    });
    assert.equal(scoreTadabburAnswers({
      questions,
      correctIndexes: [0, 1, 2, 0],
      answers: { '0': 0, '1': 1, '2': 2, '3': 0 },
    }).passed, true);
  });

  it('accepts a whole page only: every mandatory answer, valid indexes, optional may be omitted', () => {
    const questions = [question(0), question(1), question(2), question(0, false)];
    assert.deepEqual(
      normalizeTadabburPageSubmission(questions, { '0': 2, '1': 1, '2': 0 }),
      { '0': 2, '1': 1, '2': 0 },
    );
    assert.deepEqual(
      normalizeTadabburPageSubmission(questions, { '0': 0, '1': 0, '2': 0, '3': 1 }),
      { '0': 0, '1': 0, '2': 0, '3': 1 },
    );
    for (const submitted of [
      { '0': 0, '1': 1 },
      { '0': 0, '1': 1, '2': 3 },
      { '0': 0, '1': 1, '2': -1 },
      { '0': 0, '1': 1, '2': 0, '4': 0 },
      { '0': 0, '1': 1, '2': 0, '01': 0 },
      { '0': 0, '1': 1, '2': '0' },
      [0, 1, 2],
      null,
    ]) {
      assert.throws(() => normalizeTadabburPageSubmission(questions, submitted), TypeError);
    }
  });

  // Recorded contract change (B2-04, owner decision 2026-12-11): the old
  // "locks correct choices, allows correction of a wrong choice" test asserted
  // per-answer feedback. Correctness is now hidden until the page is graded.
  it('exposes no per-answer grading or correction helper', () => {
    const domain = require('../tadabbur_competition_domain');
    assert.equal('applyTadabburCompetitionAnswer' in domain, false);
    const selections = normalizeTadabburPageSubmission([question(0), question(1)], { '0': 2, '1': 1 });
    assert.deepEqual(selections, { '0': 2, '1': 1 });
    assert.equal(JSON.stringify(selections).includes('isCorrect'), false);
  });
});
