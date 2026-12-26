'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const project = 'demo-alsheikh-hifz';
const host = process.env.FIRESTORE_EMULATOR_HOST || '';
const active = /^127\.0\.0\.1:\d+$/.test(host) && process.env.GCLOUD_PROJECT === project;

if (!active) {
  describe('Tadabbur competition creation emulator integration', () => {
    it('SKIPPED: only runs against the local demo Firestore emulator', (t) => {
      t.skip(`Set FIRESTORE_EMULATOR_HOST to loopback and GCLOUD_PROJECT=${project}.`);
    });
  });
} else {
  const functions = require('../index');
  const admin = require('../firebase_admin_compat');
  const { Timestamp } = require('firebase-admin/firestore');
  const db = admin.firestore();
  const uniqueId = (prefix) => `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 9)}`;
  const context = (uid, token = {}) => ({ auth: { uid, token } });
  const question = (correctIndex) => ({
    question: 'ما الإجابة الصحيحة؟',
    options: ['الأولى', 'الثانية', 'الثالثة'],
    second: 0,
    isMandatory: true,
    ...(correctIndex === undefined ? {} : { correctIndex }),
  });

  async function seedEligiblePages(ids) {
    await db.collection('settings').doc('app_config').set({
      explanationBaseUrl: 'https://audio.example/tadabbur',
      explanationVersions: { '2': 7 },
    });
    await db.collection('boards').doc(ids.textBoard).set({
      pageNumber: 1,
      tadabburText: 'نص تدبر الصفحة الأولى',
      tadabburQuestions: [question()],
    });
    await db.collection('tadabburAnswerKeys').doc(ids.textBoard).set({
      schemaVersion: 1,
      tadabburQuestions: [1],
    });
    await db.collection('boards').doc(ids.audioBoard).set({
      pageNumber: 2,
      tadabburAudioAvailability: {
        status: 'verified',
        url: 'https://audio.example/tadabbur/002.mp3?v=7',
        contentVersion: 'https://audio.example/tadabbur/002.mp3?v=7',
      },
      tadabburQuestions: [question()],
    });
    await db.collection('tadabburAnswerKeys').doc(ids.audioBoard).set({
      schemaVersion: 1,
      tadabburQuestions: [2],
    });
    await db.collection('boards').doc(ids.ineligibleBoard).set({
      pageNumber: 3,
      tadabburQuestions: [question()],
    });
    await db.collection('tadabburAnswerKeys').doc(ids.ineligibleBoard).set({
      schemaVersion: 1,
      tadabburQuestions: [0],
    });
  }

  function createRequest({ requestId, participantId, isGlobal = false } = {}) {
    const now = Date.now();
    return {
      requestId: requestId || uniqueId('request'),
      title: 'منافسة تدبر للاختبار',
      startPage: 1,
      endPage: 3,
      startDateMillis: now - 60_000,
      endDateMillis: now + 86_400_000,
      durationDays: 1,
      isGlobal,
      participantIds: participantId ? [participantId] : [],
    };
  }

  async function deleteDocuments(refs) {
    for (let offset = 0; offset < refs.length; offset += 400) {
      const batch = db.batch();
      for (const ref of refs.slice(offset, offset + 400)) batch.delete(ref);
      await batch.commit();
    }
  }

  async function deleteCollection(collectionRef) {
    while (true) {
      const page = await collectionRef.limit(400).get();
      if (page.empty) return;
      await deleteDocuments(page.docs.map((document) => document.ref));
    }
  }

  async function cleanupCompetition(ownerId, requestId, competitionId) {
    if (competitionId) {
      const competitionRef = db.collection('competitions').doc(competitionId);
      const cycleRef = competitionRef.collection('tadabburCycles').doc(competitionId);
      await Promise.all([
        deleteCollection(competitionRef.collection('progress')),
        deleteCollection(cycleRef.collection('manifest')),
        deleteCollection(cycleRef.collection('answerKeys')),
      ]);
      await deleteDocuments([cycleRef, competitionRef]);
    }
    if (requestId) {
      const requestHash = require('node:crypto').createHash('sha256').update(requestId).digest('hex');
      await db.collection('users').doc(ownerId)
        .collection('tadabburCompetitionRequests').doc(requestHash).delete().catch(() => {});
    }
  }

  describe('Tadabbur competition creation server callable', () => {
    it('freezes eligible text/audio pages, hides keys, and safely retries the same request', async () => {
      const owner = uniqueId('owner');
      const student = uniqueId('student');
      const otherAssistant = uniqueId('other_assistant');
      const ids = {
        textBoard: uniqueId('text_board'),
        audioBoard: uniqueId('audio_board'),
        ineligibleBoard: uniqueId('ineligible_board'),
      };
      const request = createRequest({ participantId: student });
      await db.collection('users').doc(owner).set({
        role: 'student',
        assistants: [otherAssistant],
        students: [student],
      });
      await db.collection('users').doc(student).set({
        role: 'student',
        assistants: [owner],
        students: [],
      });
      await seedEligiblePages(ids);

      const result = await functions.createTadabburCompetition.run(request, context(owner));
      assert.equal(result.success, true);
      assert.equal(result.idempotent, false);
      assert.equal(result.eligiblePageCount, 2);
      assert.equal(result.excludedCount, 0);

      const competitionRef = db.collection('competitions').doc(result.competitionId);
      const competition = (await competitionRef.get()).data();
      assert.equal(competition.type, 'tadabbur');
      assert.equal(competition.status, 'active');
      assert.equal(competition.manifestState, 'ready');
      assert.equal(competition.manifestCount, 2);
      assert.equal(competition.cycleId, result.cycleId);
      assert.deepEqual(competition.participants, [owner, student]);
      assert.equal(competition.participantsCount, 2);

      const cycleRef = competitionRef.collection('tadabburCycles').doc(result.cycleId);
      const textPage = (await cycleRef.collection('manifest').doc('1').get()).data();
      const audioPage = (await cycleRef.collection('manifest').doc('2').get()).data();
      const textKeys = (await cycleRef.collection('answerKeys').doc('1').get()).data();
      const audioKeys = (await cycleRef.collection('answerKeys').doc('2').get()).data();
      assert.equal(textPage.tadabburText, 'نص تدبر الصفحة الأولى');
      assert.equal(audioPage.explanationAudioUrl, 'https://audio.example/tadabbur/002.mp3?v=7');
      assert.equal('correctIndex' in textPage.questions[0], false);
      assert.deepEqual(textKeys.correctIndexes, [1]);
      assert.deepEqual(audioKeys.correctIndexes, [2]);
      assert.equal(textKeys.contentHash, textPage.contentHash);
      assert.equal('answerKeyHash' in textPage, false);

      const repeated = await functions.createTadabburCompetition.run(request, context(owner));
      assert.equal(repeated.idempotent, true);
      assert.equal(repeated.competitionId, result.competitionId);
      assert.equal(repeated.excludedCount, 0);
      await assert.rejects(
        functions.createTadabburCompetition.run({ ...request, title: 'عنوان مختلف' }, context(owner)),
        (error) => error.code === 'already-exists',
      );
      await competitionRef.collection('progress').doc(owner).delete();
      await competitionRef.collection('progress').doc(student).delete();
      await cycleRef.collection('manifest').doc('1').delete();
      await cycleRef.collection('manifest').doc('2').delete();
      await cycleRef.collection('answerKeys').doc('1').delete();
      await cycleRef.collection('answerKeys').doc('2').delete();
      await cycleRef.delete();
      await competitionRef.delete();
      await db.collection('users').doc(owner).collection('tadabburCompetitionRequests').doc(
        require('node:crypto').createHash('sha256').update(request.requestId).digest('hex'),
      ).delete();
      for (const boardId of Object.values(ids)) {
        await db.collection('boards').doc(boardId).delete();
        await db.collection('tadabburAnswerKeys').doc(boardId).delete();
      }
      await db.collection('settings').doc('app_config').delete();
      await db.collection('users').doc(owner).delete();
      await db.collection('users').doc(student).delete();
    });

    it('rejects anonymous, unlinked, studentless, stale-admin, and forged-global requests', async () => {
      const owner = uniqueId('owner');
      const student = uniqueId('student');
      const unlinked = uniqueId('unlinked');
      const studentless = uniqueId('studentless');
      const admin = uniqueId('admin');
      const ids = {
        textBoard: uniqueId('global_text_board'),
        audioBoard: uniqueId('global_audio_board'),
        ineligibleBoard: uniqueId('global_ineligible_board'),
      };
      await db.collection('users').doc(owner).set({ role: 'student', students: [student], assistants: [] });
      await db.collection('users').doc(student).set({ role: 'student', students: [], assistants: [owner] });
      await db.collection('users').doc(unlinked).set({ role: 'student', students: [], assistants: [] });
      await db.collection('users').doc(studentless).set({ role: 'student', students: [], assistants: [] });
      await db.collection('users').doc(admin).set({ role: 'admin', students: [], assistants: [] });
      await seedEligiblePages(ids);
      const base = createRequest({ participantId: student });

      await assert.rejects(
        functions.createTadabburCompetition.run(base, {}),
        (error) => error.code === 'unauthenticated',
      );
      await assert.rejects(
        functions.createTadabburCompetition.run(createRequest({ participantId: unlinked }), context(owner)),
        (error) => error.code === 'permission-denied',
      );
      await assert.rejects(
        functions.createTadabburCompetition.run(createRequest(), context(studentless)),
        (error) => error.code === 'permission-denied',
      );
      await assert.rejects(
        functions.createTadabburCompetition.run(createRequest({ isGlobal: true }), context(owner)),
        (error) => error.code === 'permission-denied',
      );
      await assert.rejects(
        functions.createTadabburCompetition.run(createRequest({ isGlobal: true }), context(admin)),
        (error) => error.code === 'permission-denied',
      );

      const activeCompetitionIds = [0, 1, 2].map((index) => `${owner}_active_${index}`);
      for (const competitionId of activeCompetitionIds) {
        await db.collection('competitions').doc(competitionId).set({
          creatorId: owner,
          type: 'hifz',
          status: 'active',
        });
      }
      await assert.rejects(
        functions.createTadabburCompetition.run(createRequest({ participantId: student }), context(owner)),
        (error) => error.code === 'resource-exhausted',
      );
      for (const competitionId of activeCompetitionIds) {
        await db.collection('competitions').doc(competitionId).delete();
      }

      const twoActiveCompetitionIds = activeCompetitionIds.slice(0, 2);
      for (const competitionId of twoActiveCompetitionIds) {
        await db.collection('competitions').doc(competitionId).set({
          creatorId: owner,
          type: 'hifz',
          status: 'active',
        });
      }
      const expiredRequestId = uniqueId('expired_request');
      const expiredRequestHash = require('node:crypto').createHash('sha256')
        .update(expiredRequestId).digest('hex');
      await db.collection('users').doc(owner).collection('tadabburCompetitionRequests')
        .doc(expiredRequestHash).set({
          status: 'preparing',
          leaseExpiresAt: Timestamp.fromMillis(Date.now() - 60_000),
        });
      const newRequestBesideExpiredLease = createRequest({ participantId: student });
      const afterExpiredLease = await functions.createTadabburCompetition.run(
        newRequestBesideExpiredLease,
        context(owner),
      );
      assert.equal(afterExpiredLease.success, true);
      await cleanupCompetition(owner, newRequestBesideExpiredLease.requestId,
        afterExpiredLease.competitionId);
      await db.collection('users').doc(owner).collection('tadabburCompetitionRequests')
        .doc(expiredRequestHash).delete();
      for (const competitionId of twoActiveCompetitionIds) {
        await db.collection('competitions').doc(competitionId).delete();
      }

      const retryAfterContentFix = createRequest({ participantId: student });
      retryAfterContentFix.startPage = 3;
      retryAfterContentFix.endPage = 3;
      await assert.rejects(
        functions.createTadabburCompetition.run(retryAfterContentFix, context(owner)),
        (error) => error.code === 'failed-precondition',
      );
      await db.collection('boards').doc(ids.ineligibleBoard).update({ tadabburText: 'نص أضيف لاحقًا' });
      const ineligibleKeys = await db.collection('tadabburAnswerKeys').doc(ids.ineligibleBoard).get();
      await db.collection('tadabburAnswerKeys').doc(ids.ineligibleBoard).set({
        ...ineligibleKeys.data(),
        tadabburQuestions: [0],
      });
      const recovered = await functions.createTadabburCompetition.run(retryAfterContentFix, context(owner));
      assert.equal(recovered.success, true);
      assert.equal(recovered.eligiblePageCount, 1);
      const recoveredCompetition = db.collection('competitions').doc(recovered.competitionId);
      const recoveredCycle = recoveredCompetition.collection('tadabburCycles').doc(recovered.cycleId);
      await recoveredCycle.collection('manifest').doc('3').delete();
      await recoveredCycle.collection('answerKeys').doc('3').delete();
      await recoveredCycle.delete();
      await recoveredCompetition.collection('progress').doc(owner).delete();
      await recoveredCompetition.collection('progress').doc(student).delete();
      await recoveredCompetition.delete();
      await db.collection('users').doc(owner).collection('tadabburCompetitionRequests').doc(
        require('node:crypto').createHash('sha256').update(retryAfterContentFix.requestId).digest('hex'),
      ).delete();

      const globalRequest = createRequest({ isGlobal: true });
      const global = await functions.createTadabburCompetition.run(globalRequest, context(admin, { admin: true }));
      assert.equal(global.success, true);
      const globalCompetition = (await db.collection('competitions').doc(global.competitionId).get()).data();
      assert.deepEqual(globalCompetition.participants, [admin]);

      await db.collection('competitions').doc(global.competitionId).collection('progress').doc(admin).delete();
      const cycleRef = db.collection('competitions').doc(global.competitionId)
        .collection('tadabburCycles').doc(global.cycleId);
      await cycleRef.collection('manifest').doc('1').delete();
      await cycleRef.collection('manifest').doc('2').delete();
      await cycleRef.collection('answerKeys').doc('1').delete();
      await cycleRef.collection('answerKeys').doc('2').delete();
      await cycleRef.delete();
      await db.collection('competitions').doc(global.competitionId).delete();
      await db.collection('users').doc(admin).collection('tadabburCompetitionRequests').doc(
        require('node:crypto').createHash('sha256').update(globalRequest.requestId).digest('hex'),
      ).delete().catch(() => {});
      for (const boardId of Object.values(ids)) {
        await db.collection('boards').doc(boardId).delete();
        await db.collection('tadabburAnswerKeys').doc(boardId).delete();
      }
      await db.collection('settings').doc('app_config').delete();
      await Promise.all([owner, student, unlinked, studentless, admin].map((uid) =>
        db.collection('users').doc(uid).delete()));
    });

    it('creates and seeds the current 400-member ceiling in the publication transaction', async () => {
      const owner = uniqueId('large_roster_owner');
      const studentIds = Array.from({ length: 399 }, (_, index) => `${owner}_student_${index}`);
      const boardId = uniqueId('large_roster_board');
      const request = createRequest({ requestId: uniqueId('large_roster_request') });
      request.startPage = 1;
      request.endPage = 1;

      await db.collection('users').doc(owner).set({
        role: 'student',
        assistants: [],
        students: studentIds,
      });
      const usersBatch = db.batch();
      for (const studentId of studentIds) {
        usersBatch.set(db.collection('users').doc(studentId), {
          role: 'student',
          assistants: [owner],
          students: [],
        });
      }
      await usersBatch.commit();
      await db.collection('settings').doc('app_config').set({
        explanationBaseUrl: 'https://audio.example/tadabbur',
        explanationVersions: { '2': 7 },
      });
      await db.collection('boards').doc(boardId).set({
        pageNumber: 1,
        tadabburText: 'نص تدبر صفحة الاختبار الكبيرة',
        tadabburQuestions: [question()],
      });
      await db.collection('tadabburAnswerKeys').doc(boardId).set({
        schemaVersion: 1,
        tadabburQuestions: [1],
      });

      let competitionId;
      try {
        const result = await functions.createTadabburCompetition.run({
          ...request,
          participantIds: studentIds,
        }, context(owner));
        competitionId = result.competitionId;
        assert.equal(result.success, true);
        const competitionRef = db.collection('competitions').doc(competitionId);
        const competition = (await competitionRef.get()).data();
        const progress = await competitionRef.collection('progress').get();
        assert.equal(competition.participants.length, 400);
        assert.equal(competition.participantsCount, 400);
        assert.equal(progress.size, 400);
        assert.equal(result.eligiblePageCount, 1);
      } finally {
        await cleanupCompetition(owner, request.requestId, competitionId);
        await deleteDocuments([
          db.collection('boards').doc(boardId),
          db.collection('tadabburAnswerKeys').doc(boardId),
          ...studentIds.map((studentId) => db.collection('users').doc(studentId)),
          db.collection('users').doc(owner),
          db.collection('settings').doc('app_config'),
        ]);
      }
    });
  });
}
