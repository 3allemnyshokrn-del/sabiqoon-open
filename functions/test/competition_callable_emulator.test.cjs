/**
 * Exercises the exported Functions callables against the local Firestore
 * emulator. This reaches the same registered handlers used by the Functions
 * emulator, without deploying or sending an HTTP request to production.
 */

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const PROJECT = 'demo-alsheikh-hifz';
const firestoreEmulatorHost = process.env.FIRESTORE_EMULATOR_HOST || '';
const active =
  /^127\.0\.0\.1:\d+$/.test(firestoreEmulatorHost) &&
  process.env.GCLOUD_PROJECT === PROJECT;

if (!active) {
  describe('Competition Functions callable emulator integration', () => {
    it('SKIPPED: only runs against the local demo Firestore emulator', (t) => {
      t.skip(`Set FIRESTORE_EMULATOR_HOST to a loopback port and GCLOUD_PROJECT=${PROJECT}.`);
    });
  });
} else {
  // Requiring the Functions entry point initializes Admin and exposes each
  // callable's registered handler as .run(data, context).
  const exportedFunctions = require('../index');
  const admin = require('../firebase_admin_compat');
  const db = admin.firestore();

  function uniqueId(prefix) {
    return `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
  }

  describe('Competition Functions callable emulator integration', () => {
    it('creates up to 400 private members through server authority', async (t) => {
      const owner = uniqueId('private_owner');
      const students = Array.from({ length: 399 }, (_, index) => `${owner}_student_${index}`);
      const [firstStudent] = students;
      const users = db.collection('users');
      const competitions = db.collection('competitions');
      const fixture = db.batch();
      fixture.set(users.doc(owner), { role: 'student', students });
      for (const student of students) fixture.set(users.doc(student), { assistants: [owner] });
      await fixture.commit();
      t.after(async () => {
        const roots = await competitions.where('creatorId', '==', owner).get();
        await Promise.all(roots.docs.map((doc) => db.recursiveDelete(doc.ref)));
        const cleanup = db.batch();
        for (const student of students) cleanup.delete(users.doc(student));
        await cleanup.commit();
        await db.recursiveDelete(users.doc(owner));
      });

      const now = Date.now();
      const payload = {
        requestId: uniqueId('private_create_request'), title: 'منافسة تلاوة خاصة', type: 'recitation',
        verificationType: 'none', startPage: 1, endPage: 10, durationDays: 2,
        startDateMillis: now - 60_000, endDateMillis: now + 86_400_000, participantIds: students,
      };
      const create = (data = payload, auth = { uid: owner }) =>
        exportedFunctions.createPrivateCompetition.run(data, { auth });
      const [initial, repeated] = await Promise.all([create(), create()]);
      assert.deepEqual(repeated, initial);
      assert.equal(initial.excludedCount, 0);
      assert.deepEqual(Object.keys(initial).sort(), ['competitionId', 'excludedCount', 'success']);
      const competition = competitions.doc(initial.competitionId);
      const data = (await competition.get()).data();
      assert.equal(data.creatorId, owner);
      assert.equal(data.creatorRole, 'assistant');
      assert.deepEqual(data.participants, [owner, ...students]);
      assert.equal(data.participantsCount, 400);
      assert.equal(data.cycleId, initial.competitionId);
      assert.equal(data.cycleNumber, 1);
      assert.equal(data.isGlobal, false);
      assert.equal(data.autoExtend, false);
      const progress = await competition.collection('progress').get();
      assert.equal(progress.size, 400);
      const first = (await competition.collection('progress').doc(firstStudent).get()).data();
      assert.equal(first.rank, 2);
      assert.equal(first.rankScore, 0);
      assert.equal(first.cycleId, initial.competitionId);
      assert.deepEqual(first.completedPages, []);
      assert.equal((await competitions.where('creatorId', '==', owner).get()).size, 1);

      await assert.rejects(create({ ...payload, title: 'عنوان آخر' }), { code: 'already-exists' });
      await assert.rejects(create({ ...payload, creatorId: 'other' }), { code: 'invalid-argument' });
      await assert.rejects(create({
        ...payload, requestId: uniqueId('oversized_create'), participantIds: [...students, 'extra-uid'],
      }), { code: 'invalid-argument' });
      await assert.rejects(create({
        ...payload, requestId: uniqueId('unlinked_create'), participantIds: ['unlinked'],
      }), { code: 'permission-denied' });

      const hifz = {
        ...payload, requestId: uniqueId('private_hifz_request'), type: 'hifz',
        verificationType: 'assistants', defaultVerificationRoute: 'assistants',
        participantIds: [firstStudent],
      };
      const creation = await create(hifz);
      const hifzData = (await competitions.doc(creation.competitionId).get()).data();
      assert.deepEqual(hifzData.participants, [owner, firstStudent]);
      assert.equal(hifzData.defaultVerificationRoute, 'assistants');
      const designated = {
        ...hifz, requestId: uniqueId('private_designated_request'), verificationType: 'designated',
        defaultVerificationRoute: null, designatedAssistantId: firstStudent, participantIds: [],
      };
      const allowedVerifier = await create(designated);
      const verifierData = (await competitions.doc(allowedVerifier.competitionId).get()).data();
      assert.deepEqual(verifierData.participants, [owner]);
      assert.equal(verifierData.designatedAssistantId, firstStudent);
      assert.equal((await competitions.where('creatorId', '==', owner).get()).size, 3);
    });

    it('records authorized readings through the ordinary export', async (t) => {
      const competitionId = uniqueId('reading_callable');
      const reader = uniqueId('reader');
      const otherReader = uniqueId('other_reader');
      const competition = db.collection('competitions').doc(competitionId);
      const progress = (uid) => competition.collection('progress').doc(uid);
      t.after(() => Promise.all([competition.delete(), progress(reader).delete(), progress(otherReader).delete()]));
      const cycleId = `${competitionId}_cycle`;
      const now = Date.now();
      const timestamp = admin.firestore.Timestamp.fromMillis;
      await Promise.all([
        competition.set({
          type: 'recitation', status: 'active', cycleId, startPage: 1, endPage: 2,
          startDate: timestamp(now - 10_000), endDate: timestamp(now + 60_000),
          participants: [reader, otherReader], participantsCount: 2,
        }),
        ...[reader, otherReader].map((uid) => progress(uid).set({
          studentId: uid, cycleId, completedPages: [], rankScore: 0, completedCount: 0,
          rankTieAt: timestamp(now),
        })),
      ]);
      const record = (uid, page) => exportedFunctions.recordCompetitionReading.run({
        competitionId, expectedCycleId: cycleId, page, isVocalRead: false,
      }, { auth: { uid } });
      assert.equal((await record(reader, 1)).credited, true);
      assert.equal((await record(otherReader, 1)).credited, true);
      assert.equal((await record(reader, 2)).credited, true);
      assert.equal((await exportedFunctions.getCompetitionStanding.run(
        { competitionId }, { auth: { uid: otherReader } },
      )).ready, true);
    });

    it('completes a hifz session through the exported callable without injected FieldValue', async () => {
      const competitionId = uniqueId('callable_hifz');
      const sessionId = uniqueId('callable_session');
      const studentId = uniqueId('callable_student');
      const verifierId = uniqueId('callable_verifier');
      const competitionRef = db.collection('competitions').doc(competitionId);
      const sessionRef = competitionRef.collection('sessions').doc(sessionId);
      const progressRef = competitionRef.collection('progress').doc(studentId);
      const now = Date.now();

      await competitionRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: `${competitionId}_cycle`,
        startPage: 1,
        endPage: 20,
        startDate: now - 10000,
        endDate: now + 60000,
        participants: [studentId],
      });
      await sessionRef.set({
        studentId,
        verifierId,
        status: 'active',
        cycleId: `${competitionId}_cycle`,
        requiredPages: [1],
        startPage: 1,
        endPage: 1,
        startedAt: now - 5000,
      });

      const result = await exportedFunctions.completeCompetitionSession.run({
        action: 'completeSession',
        competitionId,
        sessionId,
        studentId,
        completedPages: [1],
        recitedPages: [1],
        pageScores: { '1': 95 },
      }, { auth: { uid: verifierId, token: {} } });

      assert.equal(result.success, true);
      assert.equal((await sessionRef.get()).data().status, 'completed');
      assert.deepEqual((await progressRef.get()).data().completedPages, [1]);
    });

    it('runs the exported standing callable with the Admin FieldPath dependency', async () => {
      const competitionId = uniqueId('callable_ranking');
      const participantId = uniqueId('callable_participant');
      const aheadId = uniqueId('callable_ahead');
      const cycleId = `${competitionId}_cycle`;
      const competitionRef = db.collection('competitions').doc(competitionId);
      const tieAt = admin.firestore.Timestamp.fromDate(new Date('2026-11-01T12:00:00Z'));

      await competitionRef.set({
        type: 'hifz',
        cycleId,
        participants: [participantId, aheadId],
      });
      await competitionRef.collection('progress').doc(participantId).set({
        studentId: participantId,
        cycleId,
        rankScore: 5,
        completedCount: 1,
        rankTieAt: tieAt,
      });
      await competitionRef.collection('progress').doc(aheadId).set({
        studentId: aheadId,
        cycleId,
        rankScore: 6,
        completedCount: 1,
        rankTieAt: tieAt,
      });

      const result = await exportedFunctions.getCompetitionStanding.run(
        { competitionId },
        { auth: { uid: participantId, token: {} } },
      );

      assert.equal(result.success, true);
      assert.equal(result.ready, true);
      assert.equal(result.rank, 2);
    });

    it('reactivates only through the exported trusted callable and keeps the original roster', async () => {
      const competitionId = uniqueId('callable_reactivate');
      const requestId = uniqueId('reactivate_request');
      const ownerId = uniqueId('assistant_owner');
      const studentId = uniqueId('reactivate_student');
      const cycleId = `${competitionId}_old_cycle`;
      const competitionRef = db.collection('competitions').doc(competitionId);
      const now = Date.now();
      await db.collection('users').doc('callable_admin').set({ role: 'admin' });
      await competitionRef.set({
        creatorId: ownerId,
        creatorRole: 'assistant',
        isGlobal: false,
        type: 'hifz',
        status: 'completed',
        isRewarded: true,
        cycleId,
        cycleNumber: 1,
        durationDays: 7,
        startDate: admin.firestore.Timestamp.fromMillis(now - 10 * 86400000),
        endDate: admin.firestore.Timestamp.fromMillis(now - 3 * 3600000),
        participants: [ownerId, studentId],
        participantsCount: 2,
      });
      await competitionRef.collection('progress').doc(studentId).set({
        studentId,
        cycleId,
        rankScore: 30,
        completedCount: 3,
        rankTieAt: admin.firestore.Timestamp.fromMillis(now - 1000),
        completedPages: [1, 2, 3],
      });

      const result = await exportedFunctions.reactivateCompetition.run({
        competitionId,
        requestId,
      }, { auth: { uid: 'callable_admin', token: { admin: true } } });
      const updated = (await competitionRef.get()).data();
      assert.equal(result.success, true);
      assert.equal(updated.status, 'active');
      assert.equal(updated.isRewarded, false);
      assert.equal(updated.creatorId, ownerId);
      assert.deepEqual(updated.participants, [ownerId, studentId]);
      assert.notEqual(updated.cycleId, cycleId);

      const repeated = await exportedFunctions.reactivateCompetition.run({
        competitionId,
        requestId,
      }, { auth: { uid: 'callable_admin', token: { admin: true } } });
      assert.equal(repeated.idempotent, true);
      assert.equal((await competitionRef.collection('history').doc(requestId).get()).exists, true);
    });

    it('archives and resets stale self-reading progress only for its authenticated participant', async () => {
      const competitionId = uniqueId('callable_cycle_reset');
      const studentId = uniqueId('cycle_student');
      const competitionRef = db.collection('competitions').doc(competitionId);
      const oldCycleId = `${competitionId}_old`;
      const newCycleId = `${competitionId}_new`;
      const now = Date.now();
      await competitionRef.set({
        type: 'recitation',
        status: 'active',
        cycleId: newCycleId,
        startDate: admin.firestore.Timestamp.fromMillis(now - 1000),
        endDate: admin.firestore.Timestamp.fromMillis(now + 3600000),
        participants: [studentId],
      });
      const progressRef = competitionRef.collection('progress').doc(studentId);
      await progressRef.set({
        studentId,
        cycleId: oldCycleId,
        completedPages: [293],
        progressPercent: 10,
        rankScore: 10,
        completedCount: 1,
      });
      await competitionRef.collection('cycles').doc(oldCycleId).set({
        cycleId: oldCycleId,
        endDate: admin.firestore.Timestamp.fromMillis(now - 86400000),
      });
      const result = await exportedFunctions.resetCompetitionCycleProgress.run({
        competitionId,
        expectedCycleId: newCycleId,
      }, { auth: { uid: studentId, token: {} } });
      assert.equal(result.reset, true);
      assert.deepEqual((await progressRef.get()).data().completedPages, []);
      assert.deepEqual(
        (await competitionRef.collection('cycles').doc(oldCycleId)
          .collection('progress').doc(studentId).get()).data().completedPages,
        [293],
      );
      await assert.rejects(
        exportedFunctions.resetCompetitionCycleProgress.run({
          competitionId,
          expectedCycleId: newCycleId,
        }, { auth: { uid: uniqueId('outsider'), token: {} } }),
        { code: 'permission-denied' },
      );
    });
  });
}
