'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

const project = 'demo-alsheikh-hifz';
const host = process.env.FIRESTORE_EMULATOR_HOST || '';
const active = /^127\.0\.0\.1:\d+$/.test(host) && process.env.GCLOUD_PROJECT === project;

if (!active) {
  it('Tadabbur content save requires the loopback demo Firestore emulator', (t) => {
    t.skip(`Set FIRESTORE_EMULATOR_HOST to loopback and GCLOUD_PROJECT=${project}.`);
  });
} else {
  const { saveTadabburContent, checkBoardQuestionAnswer } = require('../index');
  const { buildTadabburPageManifest } = require('../tadabbur_competition_domain');
  const db = require('../firebase_admin_compat').firestore();
  const boards = db.collection('boards');
  const keys = db.collection('tadabburAnswerKeys');

  function question(correctIndex, prompt = 'ما الإجابة الصحيحة؟') {
    return {
      question: prompt,
      options: ['الأول', 'الثاني', 'الثالث'],
      second: 0,
      isMandatory: true,
      correctIndex,
    };
  }

  function context(uid, token = {}) {
    return { auth: { uid, token } };
  }

  async function actor(t, role, token) {
    const ref = db.collection('users').doc(randomUUID());
    t.after(() => ref.delete());
    await ref.set({ role });
    return context(ref.id, token);
  }

  async function pageDocs(pageNumber) {
    const matches = await Promise.all([
      boards.where('pageNumber', '==', pageNumber).get(),
      boards.where('boardId', '==', pageNumber).get(),
    ]);
    return [...new Map(matches.flatMap((snap) => snap.docs.map((doc) => [doc.id, doc]))).values()];
  }

  async function preparePage(t, pageNumber) {
    assert.equal((await pageDocs(pageNumber)).length, 0, 'Use an isolated demo database');
    t.after(async () => {
      for (const doc of await pageDocs(pageNumber)) {
        await db.batch().delete(doc.ref).delete(keys.doc(doc.id)).commit();
      }
    });
  }

  function save(data, auth) {
    return saveTadabburContent.run(data, auth);
  }

  describe('Admin Tadabbur content saving against Firestore', () => {
    it('requires both the protected profile role and a signed admin claim', async (t) => {
      const pageNumber = 582;
      await preparePage(t, pageNumber);
      const ordinary = await actor(t, 'student', {});
      const onlyRole = await actor(t, 'admin', {});
      const onlyClaim = await actor(t, 'student', { admin: true });
      const payload = { pageNumber, tadabburText: 'نص لا يجوز لهذا الحساب تعديله' };

      await assert.rejects(save(payload, {}), { code: 'unauthenticated' });
      for (const auth of [ordinary, onlyRole, onlyClaim]) {
        await assert.rejects(save(payload, auth), { code: 'permission-denied' });
      }
      assert.equal((await pageDocs(pageNumber)).length, 0);
    });

    it('updates a legacy board by boardId using only the requested text', async (t) => {
      const pageNumber = 583;
      await preparePage(t, pageNumber);
      const admin = await actor(t, 'admin', { admin: true });
      const ref = boards.doc(randomUUID());
      const keysRef = keys.doc(ref.id);
      const original = {
        boardId: pageNumber,
        title: 'عنوان اللوحة القديم',
        tadabburVideoUrl: 'https://example.com/keep',
        tadabburText: 'النص السابق',
        tadabburTeaser: 'فقرة تشويقية موجودة',
        questions: [question(1)],
        tadabburQuestions: [{ question: 'سؤال موجود', options: ['أ', 'ب'] }],
      };
      const originalKeys = { schemaVersion: 1, tadabburQuestions: [0] };
      await db.batch().set(ref, original).set(keysRef, originalKeys).commit();

      await save({ pageNumber, tadabburText: 'النص الجديد فقط' }, admin);

      const board = (await ref.get()).data();
      for (const field of Object.keys(original)) {
        if (field !== 'tadabburText') assert.deepEqual(board[field], original[field], field);
      }
      assert.equal(board.tadabburText, 'النص الجديد فقط');
      assert.deepEqual((await keysRef.get()).data(), originalKeys);
      assert.deepEqual((await pageDocs(pageNumber)).map((doc) => doc.id), [ref.id]);
    });

    it('saves the corrected post questions privately and preserves legacy web questions', async (t) => {
      const pageNumber = 584;
      await preparePage(t, pageNumber);
      const admin = await actor(t, 'admin', { admin: true });
      const ref = boards.doc(randomUUID());
      const keysRef = keys.doc(ref.id);
      const legacy = [question(0, 'السؤال السابق في الويب')];
      const preQuestions = [{ question: 'سؤال تمهيدي سابق', options: ['أ', 'ب'] }];
      await db.batch()
        .set(ref, {
          pageNumber,
          boardId: pageNumber,
          tadabburText: 'نص صالح لمنافسة التدبر',
          questions: legacy,
          preQuestions,
        })
        .set(keysRef, { schemaVersion: 1, preQuestions: [1] })
        .commit();

      const result = await save({
        pageNumber,
        tadabburQuestions: [question(2, 'السؤال البعدي الجديد')],
      }, admin);
      assert.deepEqual(result, { success: true, boardDocId: ref.id });

      const board = (await ref.get()).data();
      const privateKeys = (await keysRef.get()).data();
      assert.deepEqual(board.questions, legacy);
      assert.deepEqual(board.preQuestions, preQuestions);
      assert.equal(board.tadabburQuestions.length, 1);
      assert.equal(board.tadabburQuestions[0].question, 'السؤال البعدي الجديد');
      assert.equal(Object.hasOwn(board.tadabburQuestions[0], 'correctIndex'), false);
      assert.equal(privateKeys.schemaVersion, 1);
      assert.deepEqual(privateKeys.tadabburQuestions, [2]);
      assert.deepEqual(privateKeys.preQuestions, [1]);
      const manifest = buildTadabburPageManifest({
        boardDocId: ref.id,
        board,
        answerKeys: privateKeys,
      });
      assert.equal(manifest.publicPage.questionCategory, 'tadabburQuestions');
      assert.equal(manifest.publicPage.requiredQuestionCount, 1);

      const reader = context(randomUUID());
      const answer = (category, selectedIndex) => checkBoardQuestionAnswer.run({
        boardDocId: ref.id,
        category,
        questionIndex: 0,
        selectedIndex,
      }, reader);
      assert.deepEqual(await answer('questions', 0), { success: true, isCorrect: true });
      assert.deepEqual(await answer('tadabburQuestions', 2), { success: true, isCorrect: true });
      assert.deepEqual(await answer('tadabburQuestions', 1), { success: true, isCorrect: false });
    });

    it('creates one board for repeat saves to a previously missing page', async (t) => {
      const pageNumber = 604;
      await preparePage(t, pageNumber);
      const admin = await actor(t, 'admin', { admin: true });
      const payload = {
        pageNumber,
        tadabburText: 'نص تدبر للوحة جديدة',
        tadabburTeaser: 'سؤال يقود إلى التدبر',
        tadabburQuestions: [question(2)],
        preQuestions: [question(1)],
      };

      await save(payload, admin);
      const firstDocs = await pageDocs(pageNumber);
      assert.equal(firstDocs.length, 1);
      const first = firstDocs[0];
      await save(payload, admin);
      const secondDocs = await pageDocs(pageNumber);
      assert.deepEqual(secondDocs.map((doc) => doc.id), [first.id]);
      assert.equal(secondDocs[0].data().pageNumber, pageNumber);
      assert.equal(secondDocs[0].data().partId, 30);
      assert.equal(secondDocs[0].data().tadabburTeaser, payload.tadabburTeaser);
      assert.equal(secondDocs[0].data().tadabburText, payload.tadabburText);
      assert.deepEqual((await keys.doc(first.id).get()).data().tadabburQuestions, [2]);
      assert.deepEqual((await keys.doc(first.id).get()).data().preQuestions, [1]);
    });

    it('rejects an ambiguous page without modifying either board', async (t) => {
      const pageNumber = 586;
      await preparePage(t, pageNumber);
      const admin = await actor(t, 'admin', { admin: true });
      const byPageNumber = boards.doc(randomUUID());
      const byBoardId = boards.doc(randomUUID());
      const first = { pageNumber, tadabburText: 'النص الأول' };
      const second = { boardId: pageNumber, tadabburText: 'النص الثاني' };
      await db.batch().set(byPageNumber, first).set(byBoardId, second).commit();

      await assert.rejects(save({ pageNumber, tadabburText: 'نص جديد' }, admin), {
        code: 'failed-precondition',
      });

      assert.deepEqual((await byPageNumber.get()).data(), first);
      assert.deepEqual((await byBoardId.get()).data(), second);
      assert.equal((await keys.doc(byPageNumber.id).get()).exists, false);
      assert.equal((await keys.doc(byBoardId.id).get()).exists, false);
    });

    it('rejects invalid pages and malformed questions before changing content or keys', async (t) => {
      const pageNumber = 587;
      await preparePage(t, pageNumber);
      const admin = await actor(t, 'admin', { admin: true });
      const ref = boards.doc(randomUUID());
      const keysRef = keys.doc(ref.id);
      const board = { pageNumber, tadabburText: 'نص موجود' };
      const privateKeys = { schemaVersion: 1, tadabburQuestions: [1] };
      await db.batch().set(ref, board).set(keysRef, privateKeys).commit();

      for (const data of [
        { pageNumber: 0, tadabburText: 'نص' },
        { pageNumber: 605, tadabburText: 'نص' },
        { pageNumber, tadabburText: '   ' },
        { pageNumber, tadabburText: 'نص جديد', title: 'تعديل خارج نطاق التدبر' },
        { pageNumber, tadabburText: 'نص جديد', tadabburQuestions: [question(3)] },
      ]) {
        await assert.rejects(save(data, admin), { code: 'invalid-argument' });
      }

      assert.deepEqual((await ref.get()).data(), board);
      assert.deepEqual((await keysRef.get()).data(), privateKeys);
    });
  });
}
