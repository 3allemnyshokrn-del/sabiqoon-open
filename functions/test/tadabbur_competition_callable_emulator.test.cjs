'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const project = 'demo-alsheikh-hifz';
const host = process.env.FIRESTORE_EMULATOR_HOST || '';
const active = /^127\.0\.0\.1:\d+$/.test(host) &&
  process.env.GCLOUD_PROJECT === project;

if (!active) {
  describe('Tadabbur answer callables emulator integration', () => {
    it('SKIPPED: only runs against the local demo Firestore emulator', (t) => {
      t.skip(`Set FIRESTORE_EMULATOR_HOST to loopback and GCLOUD_PROJECT=${project}.`);
    });
  });
} else {
  const functions = require('../index');
  const admin = require('../firebase_admin_compat');
  const db = admin.firestore();
  const uniqueId = (prefix) => `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
  const context = (uid, token = {}) => ({ auth: { uid, token } });
  const question = (answer) => ({
    question: 'أي اختيار صحيح؟',
    options: ['الأول', 'الثاني', 'الثالث'],
    second: 0,
    isMandatory: true,
    correctIndex: answer,
  });

  describe('Tadabbur answer callables emulator integration', () => {
    it('verifies answers using private keys and returns no answer index', async (t) => {
      const boardId = uniqueId('answer_board');
      const boardRef = db.collection('boards').doc(boardId);
      const keysRef = db.collection('tadabburAnswerKeys').doc(boardId);
      t.after(() => Promise.all([boardRef.delete(), keysRef.delete()]));

      await boardRef.set({
        questions: [question(0)],
        tadabburQuestions: [{
          question: 'أي اختيار صحيح؟',
          options: ['الأول', 'الثاني', 'الثالث'],
        }],
      });
      await keysRef.set({
        schemaVersion: 1,
        tadabburQuestions: [2],
      });

      const correct = await functions.checkBoardQuestionAnswer.run({
        boardDocId: boardId,
        category: 'tadabburQuestions',
        questionIndex: 0,
        selectedIndex: 2,
      }, context('student'));
      const wrong = await functions.checkBoardQuestionAnswer.run({
        boardDocId: boardId,
        category: 'tadabburQuestions',
        questionIndex: 0,
        selectedIndex: 1,
      }, context('student'));
      const legacyCategoryCorrect = await functions.checkBoardQuestionAnswer.run({
        boardDocId: boardId,
        category: 'questions',
        questionIndex: 0,
        selectedIndex: 0,
      }, context('student'));

      assert.equal(correct.isCorrect, true);
      assert.equal(wrong.isCorrect, false);
      assert.equal(legacyCategoryCorrect.isCorrect, true);
      assert.equal('correctIndex' in correct, false);
      await assert.rejects(
        functions.checkBoardQuestionAnswer.run({
          boardDocId: boardId,
          category: 'questions',
          questionIndex: null,
          selectedIndex: 0,
        }, context('student')),
        (error) => error.code === 'invalid-argument',
      );
    });

    it('refuses board checks on pages of the caller\'s active tadabbur competition only', async (t) => {
      const boardId = uniqueId('oracle_board');
      const outsideBoardId = uniqueId('oracle_outside_board');
      const legacyBoardId = uniqueId('oracle_legacy_board');
      const participant = uniqueId('oracle_participant');
      const stranger = uniqueId('oracle_stranger');
      const activeId = uniqueId('oracle_active');
      const endedId = uniqueId('oracle_ended');
      const hifzId = uniqueId('oracle_hifz');
      const refs = [
        db.collection('boards').doc(boardId),
        db.collection('tadabburAnswerKeys').doc(boardId),
        db.collection('boards').doc(outsideBoardId),
        db.collection('tadabburAnswerKeys').doc(outsideBoardId),
        db.collection('competitions').doc(activeId),
        db.collection('competitions').doc(endedId),
        db.collection('competitions').doc(hifzId),
        db.collection('boards').doc(legacyBoardId),
        db.collection('tadabburAnswerKeys').doc(legacyBoardId),
      ];
      t.after(() => Promise.all(refs.map((ref) => ref.delete())));
      const ts = admin.firestore.Timestamp;
      const now = Date.now();
      for (const [id, pageNumber] of [[boardId, 40], [outsideBoardId, 90]]) {
        await db.collection('boards').doc(id).set({
          pageNumber,
          tadabburQuestions: [{ question: 'أي اختيار صحيح؟', options: ['الأول', 'الثاني'] }],
        });
        await db.collection('tadabburAnswerKeys').doc(id).set({
          schemaVersion: 1, tadabburQuestions: [1],
        });
      }
      const base = {
        participants: [participant],
        startDate: ts.fromMillis(now - 60_000),
        endDate: ts.fromMillis(now + 3_600_000),
        status: 'active',
      };
      await refs[4].set({ ...base, type: 'tadabbur', startPage: 30, endPage: 50 });
      await refs[5].set({
        ...base, type: 'tadabbur', startPage: 80, endPage: 100,
        endDate: ts.fromMillis(now - 1_000),
      });
      await refs[6].set({ ...base, type: 'hifz', startPage: 85, endPage: 95 });
      const check = (uid, id) => functions.checkBoardQuestionAnswer.run({
        boardDocId: id, category: 'tadabburQuestions', questionIndex: 0, selectedIndex: 1,
      }, context(uid));

      for (const selectedIndex of [0, 1]) {
        await assert.rejects(
          functions.checkBoardQuestionAnswer.run({
            boardDocId: boardId, category: 'tadabburQuestions', questionIndex: 0, selectedIndex,
          }, context(participant)),
          (error) => error.code === 'permission-denied' && !String(error.details ?? '').includes('isCorrect'),
        );
      }
      // G-04: a legacy board identified only by `boardId` is the same page.
      await db.collection('boards').doc(legacyBoardId).set({
        boardId: 45,
        tadabburQuestions: [{ question: 'أي اختيار صحيح؟', options: ['الأول', 'الثاني'] }],
      });
      await db.collection('tadabburAnswerKeys').doc(legacyBoardId).set({
        schemaVersion: 1, tadabburQuestions: [1],
      });
      await assert.rejects(check(participant, legacyBoardId),
        (error) => error.code === 'permission-denied');
      assert.deepEqual(await check(stranger, legacyBoardId), { success: true, isCorrect: true });
      // Outside the active range (ended tadabbur, hifz on the same page): allowed.
      assert.deepEqual(await check(participant, outsideBoardId), { success: true, isCorrect: true });
      // Non-participants keep standalone practice on the same board.
      assert.deepEqual(await check(stranger, boardId), { success: true, isCorrect: true });
      // Once the competition ends the participant may practice the page again.
      await refs[4].update({ endDate: ts.fromMillis(Date.now() - 1_000) });
      assert.deepEqual(await check(participant, boardId), { success: true, isCorrect: true });
    });

    it('rejects anonymous checks and non-admin answer-key migration', async () => {
      await assert.rejects(
        functions.checkBoardQuestionAnswer.run({}, {}),
        (error) => error.code === 'unauthenticated',
      );
      await assert.rejects(
        functions.migrateBoardAnswerKeys.run({ pageSize: 1 }, context('student')),
        (error) => error.code === 'permission-denied',
      );
    });

    it('migrates a legacy board and private keys in a bounded idempotent page', async (t) => {
      const adminUid = uniqueId('admin');
      const boardId = `migration_${Date.now()}`;
      const partialBoardId = `migration_partial_${Date.now()}`;
      const emptyBoardId = `migration_empty_${Date.now()}`;
      const fixtureRefs = [db.collection('users').doc(adminUid)];
      for (const id of [boardId, partialBoardId, emptyBoardId]) {
        fixtureRefs.push(db.collection('boards').doc(id), db.collection('tadabburAnswerKeys').doc(id));
      }
      t.after(() => Promise.all(fixtureRefs.map((ref) => ref.delete())));

      await db.collection('users').doc(adminUid).set({ role: 'admin' });
      await db.collection('boards').doc(boardId).set({
        pageNumber: 1,
        questions: [question(2)],
        tadabburQuestions: [question(1)],
        preQuestions: [question(0)],
      });
      const partiallyMigratedQuestion = question(undefined);
      delete partiallyMigratedQuestion.correctIndex;
      await db.collection('boards').doc(partialBoardId).set({
        pageNumber: 2,
        questions: [question(2)],
        tadabburQuestions: [partiallyMigratedQuestion],
      });
      await db.collection('tadabburAnswerKeys').doc(partialBoardId).set({
        schemaVersion: 1,
        tadabburQuestions: [1],
      });
      await db.collection('boards').doc(emptyBoardId).set({
        pageNumber: 3,
        questions: [],
      });

      const result = await functions.migrateBoardAnswerKeys.run({ pageSize: 20 }, context(adminUid, { admin: true }));
      const board = (await db.collection('boards').doc(boardId).get()).data();
      const keys = (await db.collection('tadabburAnswerKeys').doc(boardId).get()).data();
      const partialBoard = (await db.collection('boards').doc(partialBoardId).get()).data();
      const partialKeys = (await db.collection('tadabburAnswerKeys').doc(partialBoardId).get()).data();

      assert.equal(result.success, true);
      assert.equal(result.migrated, 2);
      assert.equal(result.skipped, 1);
      assert.deepEqual(result.invalidBoardIds, []);
      assert.equal(board.answerKeysVersion, 1);
      assert.equal('correctIndex' in board.questions[0], false);
      assert.deepEqual(keys.questions, [2]);
      assert.deepEqual(keys.tadabburQuestions, [1]);
      assert.deepEqual(keys.preQuestions, [0]);
      assert.equal('correctIndex' in partialBoard.questions[0], false);
      assert.equal('correctIndex' in partialBoard.tadabburQuestions[0], false);
      assert.deepEqual(partialKeys.questions, [2]);
      assert.deepEqual(partialKeys.tadabburQuestions, [1]);

      const repeated = await functions.migrateBoardAnswerKeys.run(
        { pageSize: 20 },
        context(adminUid, { admin: true }),
      );
      assert.equal(repeated.migrated, 0);
      assert.equal(repeated.alreadyMigrated, 2);
      assert.equal(repeated.skipped, 1);

    });
  });
}
