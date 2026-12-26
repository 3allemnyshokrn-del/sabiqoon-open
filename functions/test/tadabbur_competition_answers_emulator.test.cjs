'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const project = 'demo-alsheikh-hifz';
const host = process.env.FIRESTORE_EMULATOR_HOST || '';
const active = /^127\.0\.0\.1:\d+$/.test(host) && process.env.GCLOUD_PROJECT === project;

if (!active) {
  describe('Tadabbur competition answer callables emulator integration', () => {
    it('SKIPPED: only runs against the local demo Firestore emulator', (t) => {
      t.skip(`Set FIRESTORE_EMULATOR_HOST to loopback and GCLOUD_PROJECT=${project}.`);
    });
  });
} else {
  const functions = require('../index');
  const admin = require('../firebase_admin_compat');
  const db = admin.firestore();
  const { buildTadabburPageManifest } = require('../tadabbur_competition_domain');
  const uniqueId = (prefix) => `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
  const context = (uid) => ({ auth: { uid, token: {} } });

  function makeQuestion(correctIndex, label) {
    return {
      question: `سؤال ${label}`,
      options: ['الأول', 'الثاني', 'الثالث'],
      second: label,
      isMandatory: true,
      correctIndex,
    };
  }

  async function seedCompetition({ prefix = 'td_answers', questionAnswers = [0, 1, 0, 1],
    pageNumber = 1, startOffsetMs = -60_000, endOffsetMs = 60_000 } = {}) {
    const competitionId = uniqueId(prefix);
    const cycleId = `${competitionId}_cycle`;
    const owner = `${competitionId}_owner`;
    const student = `${competitionId}_student`;
    const other = `${competitionId}_other`;
    const competitionRef = db.collection('competitions').doc(competitionId);
    const cycleRef = competitionRef.collection('tadabburCycles').doc(cycleId);
    const boardDocId = `${competitionId}_board`;
    const questions = questionAnswers.map((answer, index) => makeQuestion(answer, index));
    const built = buildTadabburPageManifest({
      boardDocId,
      board: { pageNumber, tadabburText: 'نص تدبر تجريبي', tadabburQuestions: questions },
      answerKeys: { schemaVersion: 1, tadabburQuestions: [...questionAnswers] },
    });
    const now = Date.now();
    const manifestHash = 'a'.repeat(64);
    const timestamp = admin.firestore.Timestamp;
    await competitionRef.set({
      type: 'tadabbur',
      status: 'active',
      manifestState: 'ready',
      renewalState: null,
      isRewarded: false,
      cycleId,
      manifestCount: 1,
      manifestHash,
      startPage: pageNumber,
      endPage: pageNumber,
      startDate: timestamp.fromMillis(now + startOffsetMs),
      endDate: timestamp.fromMillis(now + endOffsetMs),
      participants: [owner, student, other],
      participantsCount: 3,
    });
    await cycleRef.set({
      schemaVersion: 1,
      cycleId,
      status: 'ready',
      startPage: pageNumber,
      endPage: pageNumber,
      totalEligiblePages: 1,
      manifestHash,
    });
    await cycleRef.collection('manifest').doc(String(pageNumber)).set(built.publicPage);
    await cycleRef.collection('answerKeys').doc(String(pageNumber)).set(built.privateAnswerKeys);
    for (const uid of [owner, student, other]) {
      await competitionRef.collection('progress').doc(uid).set({
        studentId: uid,
        cycleId,
        completedPages: [],
        progressPercent: 0,
        rankScore: 0,
        completedCount: 0,
        rank: 1,
        rankTieAt: timestamp.fromMillis(now),
        lastUpdated: timestamp.fromMillis(now),
      });
    }
    return {
      competitionId,
      cycleId,
      owner,
      student,
      other,
      pageNumber,
      competitionRef,
      cycleRef,
      input: { competitionId, cycleId, pageNumber },
      built,
      cleanup: async () => {
        await Promise.all([
          cycleRef.collection('attempts').doc(student).collection('pages')
            .doc(String(pageNumber)).delete().catch(() => {}),
          cycleRef.collection('manifest').doc(String(pageNumber)).delete().catch(() => {}),
          cycleRef.collection('answerKeys').doc(String(pageNumber)).delete().catch(() => {}),
          ...[owner, student, other].map((uid) =>
            competitionRef.collection('progress').doc(uid).delete().catch(() => {})),
          cycleRef.delete().catch(() => {}),
          competitionRef.delete().catch(() => {}),
        ]);
      },
    };
  }

  const pageRef = (fixture) => fixture.cycleRef.collection('attempts').doc(fixture.student)
    .collection('pages').doc(String(fixture.pageNumber));

  // Wraps the Admin db so a direct handler call reports its transaction reads/writes.
  function countingDeps() {
    const counts = { reads: 0, writes: 0, transactions: 0 };
    const deps = {
      now: () => Date.now(),
      serverTimestamp: () => admin.firestore.FieldValue.serverTimestamp(),
      db: {
        collection: (...args) => db.collection(...args),
        runTransaction: (fn, options) => db.runTransaction((transaction) => {
          counts.transactions++;
          const wrapped = {
            getAll: (...refs) => { counts.reads += refs.length; return transaction.getAll(...refs); },
            get: (ref) => { counts.reads++; return transaction.get(ref); },
            set: (...args) => { counts.writes++; return transaction.set(...args); },
            update: (...args) => { counts.writes++; return transaction.update(...args); },
          };
          return fn(wrapped);
        }, options),
      },
    };
    return { counts, deps };
  }

  describe('Tadabbur competition page grading (one callable per page)', () => {
    const { handleSubmitTadabburCompetitionPage } = require('../tadabbur_competition_answer_commands');
    const allAnswers = (values) => Object.fromEntries(values.map((value, index) => [String(index), value]));

    it('grades a 10-question page in one transaction: 6 reads, 2 writes on pass, no per-answer correctness', async () => {
      const key = [0, 1, 0, 1, 0, 1, 0, 1, 0, 1];
      const fixture = await seedCompetition({ prefix: 'td_page_pass', questionAnswers: key });
      try {
        const begun = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        // Exactly 7 of 10 correct (70%).
        const answers = allAnswers(key.map((value, index) => (index < 7 ? value : 2)));
        const { counts, deps } = countingDeps();
        const passed = await handleSubmitTadabburCompetitionPage(
          { ...fixture.input, attemptId: begun.attemptId, answers }, context(fixture.student), deps,
        );
        assert.deepEqual(counts, { reads: 6, writes: 2, transactions: 1 });
        assert.equal(passed.status, 'completed');
        assert.equal(passed.completedCount, 1);
        assert.equal(passed.progressPercent, 100);
        for (const field of ['isCorrect', 'correctIndex', 'correctIndexes', 'results', 'correctCount']) {
          assert.equal(field in passed, false, field);
        }
        const stored = (await pageRef(fixture).get()).data();
        assert.equal(stored.status, 'passed');
        assert.equal('correctCount' in stored, false);
        assert.equal('scorePercent' in stored, false);
        assert.deepEqual(stored.answers['9'], { selectedIndex: 2 });
        const progress = (await fixture.competitionRef.collection('progress')
          .doc(fixture.student).get()).data();
        assert.deepEqual(progress.completedPages, [fixture.pageNumber]);
        assert.equal(progress.rankScore, 100);

        const { counts: againCounts, deps: againDeps } = countingDeps();
        const again = await handleSubmitTadabburCompetitionPage(
          { ...fixture.input, attemptId: begun.attemptId, answers }, context(fixture.student), againDeps,
        );
        assert.equal(again.status, 'completed');
        assert.equal(again.alreadyCompleted, true);
        assert.equal(againCounts.writes, 0);
      } finally {
        await fixture.cleanup();
      }
    });

    it('fails below 70% without revealing which answers were wrong, and needs a new attempt to retry', async () => {
      const key = [0, 1, 0, 1, 0, 1, 0, 1, 0, 1];
      const fixture = await seedCompetition({ prefix: 'td_page_fail', questionAnswers: key });
      try {
        const begun = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        const answers = allAnswers(key.map((value, index) => (index < 6 ? value : 2)));
        const failed = await functions.submitTadabburCompetitionPage.run(
          { ...fixture.input, attemptId: begun.attemptId, answers }, context(fixture.student),
        );
        assert.equal(failed.status, 'failed');
        assert.equal(failed.retryAvailable, true);
        for (const field of ['isCorrect', 'correctCount', 'scorePercent', 'results', 'correctIndexes']) {
          assert.equal(field in failed, false, field);
        }
        const stored = (await pageRef(fixture).get()).data();
        assert.equal(stored.status, 'failed');
        assert.equal('correctCount' in stored, false);
        assert.equal('scorePercent' in stored, false);
        assert.equal(Object.values(stored.answers).some((answer) => 'isCorrect' in answer), false);

        await assert.rejects(
          functions.submitTadabburCompetitionPage.run(
            { ...fixture.input, attemptId: begun.attemptId, answers: allAnswers(key) },
            context(fixture.student),
          ),
          (error) => error.code === 'failed-precondition',
        );
        const retry = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        assert.equal(retry.attemptNumber, 2);
        assert.notEqual(retry.attemptId, begun.attemptId);
        const passed = await functions.submitTadabburCompetitionPage.run(
          { ...fixture.input, attemptId: retry.attemptId, answers: allAnswers(key) },
          context(fixture.student),
        );
        assert.equal(passed.status, 'completed');
      } finally {
        await fixture.cleanup();
      }
    });

    it('refuses partial pages, bad indexes, outsiders and stale attempts without writing', async () => {
      const fixture = await seedCompetition({ prefix: 'td_page_input' });
      try {
        const begun = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        const submit = (answers, uid = fixture.student, attemptId = begun.attemptId) =>
          functions.submitTadabburCompetitionPage.run(
            { ...fixture.input, attemptId, answers }, context(uid),
          );
        for (const answers of [
          { 0: 0, 1: 1, 2: 0 },
          { 0: 0, 1: 1, 2: 0, 3: 9 },
          { 0: 0, 1: 1, 2: 0, 3: 1, 7: 0 },
          [0, 1, 0, 1],
        ]) {
          await assert.rejects(submit(answers), (error) => error.code === 'invalid-argument');
        }
        await assert.rejects(
          submit({ 0: 0, 1: 1, 2: 0, 3: 1 }, uniqueId('outside')),
          (error) => error.code === 'permission-denied',
        );
        await assert.rejects(
          submit({ 0: 0, 1: 1, 2: 0, 3: 1 }, fixture.student, 'b'.repeat(32)),
          (error) => error.code === 'failed-precondition',
        );
        const stored = (await pageRef(fixture).get()).data();
        assert.equal(stored.status, 'in_progress');
        assert.deepEqual(stored.answers, {});
      } finally {
        await fixture.cleanup();
      }
    });

    it('serializes concurrent page submits and adds the page once', async () => {
      const fixture = await seedCompetition({ prefix: 'td_page_race', questionAnswers: [0, 1] });
      try {
        const begun = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        const request = { ...fixture.input, attemptId: begun.attemptId, answers: { 0: 0, 1: 1 } };
        const outcomes = await Promise.all([
          functions.submitTadabburCompetitionPage.run(request, context(fixture.student)),
          functions.submitTadabburCompetitionPage.run(request, context(fixture.student)),
        ]);
        assert.deepEqual(outcomes.map((outcome) => outcome.status), ['completed', 'completed']);
        const progress = (await fixture.competitionRef.collection('progress')
          .doc(fixture.student).get()).data();
        assert.deepEqual(progress.completedPages, [fixture.pageNumber]);
        assert.equal(progress.completedCount, 1);
      } finally {
        await fixture.cleanup();
      }
    });
  });

  describe('Tadabbur competition answer callables emulator integration', () => {
    it('retired per-answer callable refuses old clients without reading or writing', async () => {
      const fixture = await seedCompetition({ prefix: 'td_answers_retired', questionAnswers: [0] });
      try {
        const begun = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        const before = (await pageRef(fixture).get()).data();
        await assert.rejects(
          functions.submitTadabburCompetitionAnswer.run({}, {}),
          (error) => error.code === 'unauthenticated',
        );
        for (const selectedIndex of [0, 1]) {
          await assert.rejects(
            functions.submitTadabburCompetitionAnswer.run({
              ...fixture.input,
              attemptId: begun.attemptId,
              questionIndex: 0,
              selectedIndex,
            }, context(fixture.student)),
            (error) => error.code === 'failed-precondition' && !('isCorrect' in (error.details || {})),
          );
        }
        assert.deepEqual((await pageRef(fixture).get()).data(), before);
        const progress = (await fixture.competitionRef.collection('progress')
          .doc(fixture.student).get()).data();
        assert.deepEqual(progress.completedPages, []);
      } finally {
        await fixture.cleanup();
      }
    });

    it('resuming a legacy in-progress attempt never echoes stored isCorrect', async () => {
      const fixture = await seedCompetition({ prefix: 'td_answers_legacy' });
      try {
        const begun = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        await pageRef(fixture).update({
          answers: { 0: { selectedIndex: 1, isCorrect: false }, 1: { selectedIndex: 1, isCorrect: true } },
        });
        const resumed = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        assert.equal(resumed.status, 'in_progress');
        assert.equal(resumed.attemptId, begun.attemptId);
        assert.deepEqual(resumed.answers, {});
        assert.equal(JSON.stringify(resumed).includes('isCorrect'), false);
        // The page grade uses only the submitted map, not the stored legacy answers.
        const graded = await functions.submitTadabburCompetitionPage.run({
          ...fixture.input,
          attemptId: begun.attemptId,
          answers: { 0: 0, 1: 1, 2: 0, 3: 1 },
        }, context(fixture.student));
        assert.equal(graded.status, 'completed');
        const stored = (await pageRef(fixture).get()).data();
        assert.deepEqual(stored.answers['0'], { selectedIndex: 0 });
      } finally {
        await fixture.cleanup();
      }
    });

    it('rejects nonmembers, old cycles, out-of-window submissions, and changed page/key data', async () => {
      const fixture = await seedCompetition({ prefix: 'td_answers_denials' });
      try {
        const outsider = uniqueId('outside');
        await assert.rejects(
          functions.beginTadabburCompetitionPage.run(fixture.input, context(outsider)),
          (error) => error.code === 'permission-denied',
        );
        await fixture.competitionRef.collection('tadabburCycles').doc('old-cycle').set({
          cycleId: 'old-cycle',
          status: 'ready',
          totalEligiblePages: 1,
          manifestHash: fixture.competitionId,
        });
        await assert.rejects(
          functions.beginTadabburCompetitionPage.run({ ...fixture.input, cycleId: 'old-cycle' },
            context(fixture.student)),
          (error) => error.code === 'permission-denied',
        );

        await fixture.competitionRef.update({ endDate: admin.firestore.Timestamp.fromMillis(Date.now() - 1) });
        await assert.rejects(
          functions.beginTadabburCompetitionPage.run(fixture.input, context(fixture.student)),
          (error) => error.code === 'failed-precondition',
        );
        await fixture.competitionRef.update({
          endDate: admin.firestore.Timestamp.fromMillis(Date.now() + 60_000),
        });

        const started = await functions.beginTadabburCompetitionPage.run(
          fixture.input, context(fixture.student),
        );
        const submitPage = () => functions.submitTadabburCompetitionPage.run({
          ...fixture.input,
          attemptId: started.attemptId,
          answers: { 0: 0, 1: 1, 2: 0, 3: 1 },
        }, context(fixture.student));
        await fixture.cycleRef.collection('answerKeys').doc(String(fixture.pageNumber)).update({
          answerKeyHash: '0'.repeat(64),
        });
        await assert.rejects(submitPage(), (error) => error.code === 'failed-precondition');
        await fixture.cycleRef.collection('answerKeys').doc(String(fixture.pageNumber)).set(
          fixture.built.privateAnswerKeys,
        );
        await fixture.cycleRef.collection('manifest').doc(String(fixture.pageNumber)).update({
          contentHash: 'f'.repeat(64),
        });
        await assert.rejects(submitPage(), (error) => error.code === 'failed-precondition');
        assert.equal((await pageRef(fixture).get()).data().status, 'in_progress');
      } finally {
        await fixture.cleanup();
      }
    });
  });
}
