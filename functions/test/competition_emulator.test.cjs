/**
 * competition_emulator.test.cjs
 *
 * Real Firestore Emulator integration tests for the completion command.
 * ONLY runs against a loopback Firestore Emulator and the demo project.
 * Never runs against production.
 */

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const firestoreEmulatorHost = process.env.FIRESTORE_EMULATOR_HOST || '';
const isEmulatorActive =
  /^127\.0\.0\.1:\d+$/.test(firestoreEmulatorHost) &&
  process.env.GCLOUD_PROJECT === 'demo-alsheikh-hifz';

if (!isEmulatorActive) {
  describe('Competition Emulator Integration Tests', () => {
    it('SKIPPED: Only runs against a loopback Firestore Emulator in demo-alsheikh-hifz', (t) => {
      t.skip('Emulator not active or environment variables not configured for demo project.');
    });
  });
} else {
  const admin = require('../firebase_admin_compat');

  if (admin.apps.length === 0) {
    admin.initializeApp({ projectId: 'demo-alsheikh-hifz' });
  }

  const db = admin.firestore();
  const FieldValue = admin.firestore.FieldValue;

  const { handleCompetitionCommand } = require('../competition_commands');

  function generateUniqueId(prefix) {
    return `${prefix}_${Date.now()}_${Math.floor(Math.random() * 100000)}`;
  }

  describe('Competition Completion - Real Emulator Integrity Tests', () => {
    const studentUid = 'emu-student-1';
    const verifierUid = 'emu-verifier-1';

    it('completes through the default Admin FieldValue path when no dependency is injected', async () => {
      const compId = generateUniqueId('emu_comp_default_field_value');
      const sessId = generateUniqueId('emu_sess_default_field_value');
      const compRef = db.collection('competitions').doc(compId);
      const sessionRef = compRef.collection('sessions').doc(sessId);
      const progressRef = compRef.collection('progress').doc(studentUid);
      const now = Date.now();

      await compRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: 'cycle-default-field-value',
        startPage: 1,
        endPage: 20,
        startDate: now - 10000,
        endDate: now + 50000,
        participants: [studentUid],
      });
      await sessionRef.set({
        studentId: studentUid,
        verifierId: verifierUid,
        status: 'active',
        cycleId: 'cycle-default-field-value',
        requiredPages: [1],
        startPage: 1,
        endPage: 1,
        startedAt: now - 5000,
      });

      const result = await handleCompetitionCommand({
        action: 'completeSession',
        competitionId: compId,
        sessionId: sessId,
        studentId: studentUid,
        completedPages: [1],
        recitedPages: [1],
        pageScores: { '1': 95 },
      }, { auth: { uid: verifierUid } }, { db, now });

      assert.equal(result.success, true);
      assert.equal((await sessionRef.get()).data().status, 'completed');
      assert.deepEqual((await progressRef.get()).data().completedPages, [1]);
    });

    it('writes duplicate completeSession exactly once under parallel calls', async () => {
      const compId = generateUniqueId('emu_comp_dup');
      const sessId = generateUniqueId('emu_sess');
      const compRef = db.collection('competitions').doc(compId);
      const sessionRef = compRef.collection('sessions').doc(sessId);
      const progressRef = compRef.collection('progress').doc(studentUid);

      const now = Date.now();
      await compRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: 'cycle-1',
        startPage: 1,
        endPage: 20,
        startDate: now - 10000,
        endDate: now + 50000,
        participants: [studentUid],
      });

      await sessionRef.set({
        studentId: studentUid,
        verifierId: verifierUid,
        status: 'active',
        cycleId: 'cycle-1',
        requiredPages: [1, 2],
        startPage: 1,
        endPage: 2,
        startedAt: now - 5000,
      });

      await progressRef.set({
        studentId: studentUid,
        cycleId: 'cycle-1',
        completedPages: [],
        progressPercent: 0.0,
      });

      const context = { auth: { uid: verifierUid } };
      const payload = {
        action: 'completeSession',
        competitionId: compId,
        sessionId: sessId,
        studentId: studentUid,
        completedPages: [1, 2],
        recitedPages: [1, 2],
        pageScores: { '1': 95.0, '2': 90.0 },
      };

      const [res1, res2] = await Promise.all([
        handleCompetitionCommand(payload, context, { db, FieldValue, now }),
        handleCompetitionCommand(payload, context, { db, FieldValue, now }),
      ]);

      assert.equal(res1.success, true);
      assert.equal(res2.success, true);

      const idempotentCount = (res1.idempotent ? 1 : 0) + (res2.idempotent ? 1 : 0);
      assert.equal(idempotentCount, 1);

      const sessionSnap = await sessionRef.get();
      assert.equal(sessionSnap.data().status, 'completed');

      const progressSnap = await progressRef.get();
      assert.deepEqual(progressSnap.data().completedPages, [1, 2]);
    });

    it('truthfully persists 5 requested / 5 recited / 1 approved with repeatPages [2, 3, 4, 5]', async () => {
      const compId = generateUniqueId('emu_comp_5req');
      const sessId = generateUniqueId('emu_sess_5req');
      const compRef = db.collection('competitions').doc(compId);
      const sessionRef = compRef.collection('sessions').doc(sessId);
      const progressRef = compRef.collection('progress').doc(studentUid);

      const now = Date.now();
      await compRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: 'cycle-1',
        startPage: 1,
        endPage: 20,
        startDate: now - 10000,
        endDate: now + 50000,
        participants: [studentUid],
      });

      await sessionRef.set({
        studentId: studentUid,
        verifierId: verifierUid,
        status: 'active',
        cycleId: 'cycle-1',
        requiredPages: [1, 2, 3, 4, 5],
        startPage: 1,
        endPage: 5,
        startedAt: now - 5000,
      });

      const context = { auth: { uid: verifierUid } };
      const payload = {
        action: 'completeSession',
        competitionId: compId,
        sessionId: sessId,
        studentId: studentUid,
        completedPages: [1],
        recitedPages: [1, 2, 3, 4, 5],
        pageScores: { '1': 92.0 },
        recitedCount: 5,
      };

      const res = await handleCompetitionCommand(payload, context, { db, FieldValue, now });
      assert.equal(res.success, true);
      assert.deepEqual(res.repeatPages, [2, 3, 4, 5]);

      const sessionSnap = await sessionRef.get();
      assert.deepEqual(sessionSnap.data().authoritativeResult.repeatPages, [2, 3, 4, 5]);
      assert.deepEqual(sessionSnap.data().completedPages, [1]);

      const progressSnap = await progressRef.get();
      assert.deepEqual(progressSnap.data().completedPages, [1]);
    });

    it('preserves pending and grades on a zero-approved session', async () => {
      const compId = generateUniqueId('emu_comp_zero');
      const sessId = generateUniqueId('emu_sess_zero');
      const compRef = db.collection('competitions').doc(compId);
      const sessionRef = compRef.collection('sessions').doc(sessId);
      const progressRef = compRef.collection('progress').doc(studentUid);

      const now = Date.now();
      await compRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: 'cycle-1',
        startPage: 1,
        endPage: 20,
        startDate: now - 10000,
        endDate: now + 50000,
        participants: [studentUid],
      });

      await sessionRef.set({
        studentId: studentUid,
        verifierId: verifierUid,
        status: 'active',
        cycleId: 'cycle-1',
        requiredPages: [3, 4],
        startPage: 3,
        endPage: 4,
        startedAt: now - 5000,
      });

      await progressRef.set({
        studentId: studentUid,
        cycleId: 'cycle-1',
        completedPages: [1, 2],
        pendingRecitationPages: [],
        progressPercent: 10.0,
        rankScore: 9.5,
        pageScores: { '1': 95.0, '2': 95.0 },
        rankTieAt: 987654321,
      });

      const context = { auth: { uid: verifierUid } };
      const payload = {
        action: 'completeSession',
        competitionId: compId,
        sessionId: sessId,
        studentId: studentUid,
        completedPages: [],
        recitedPages: [3, 4],
        pageScores: {},
      };

      const res = await handleCompetitionCommand(payload, context, { db, FieldValue, now });
      assert.equal(res.success, true);
      assert.deepEqual(res.repeatPages, [3, 4]);

      const progressSnap = await progressRef.get();
      const pData = progressSnap.data();
      assert.deepEqual(pData.completedPages, [1, 2]);
      assert.deepEqual(pData.pendingRecitationPages, [3, 4]);
      assert.equal(pData.rankTieAt, 987654321);
      assert.deepEqual(pData.pageScores, { '1': 95.0, '2': 95.0 });
    });

    it('rolls back completely and writes no partial data when evaluation fails', async () => {
      const compId = generateUniqueId('emu_comp_err');
      const sessId = generateUniqueId('emu_sess_err');
      const compRef = db.collection('competitions').doc(compId);
      const sessionRef = compRef.collection('sessions').doc(sessId);

      const now = Date.now();
      await compRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: 'cycle-1',
        startPage: 1,
        endPage: 20,
        startDate: now - 10000,
        endDate: now + 50000,
        participants: [studentUid],
      });

      await sessionRef.set({
        studentId: studentUid,
        verifierId: verifierUid,
        status: 'active',
        cycleId: 'cycle-1',
        requiredPages: [1, 2],
        startPage: 1,
        endPage: 2,
        startedAt: now - 5000,
      });

      const context = { auth: { uid: verifierUid } };
      const payload = {
        action: 'completeSession',
        competitionId: compId,
        sessionId: sessId,
        studentId: studentUid,
        completedPages: [1],
        recitedPages: [1],
        pageScores: { '1': 60.0 },
      };

      await assert.rejects(
        () => handleCompetitionCommand(payload, context, { db, FieldValue, now }),
        (err) => err.code === 'invalid-argument'
      );

      const sessionSnap = await sessionRef.get();
      assert.equal(sessionSnap.data().status, 'active');
      assert.equal(sessionSnap.data().completedPages, undefined);
    });

    it('allows an assigned verifier to finish after being unlinked', async () => {
      const compId = generateUniqueId('emu_comp_unlinked');
      const sessId = generateUniqueId('emu_sess_unlinked');
      const compRef = db.collection('competitions').doc(compId);
      const sessionRef = compRef.collection('sessions').doc(sessId);
      const progressRef = compRef.collection('progress').doc(studentUid);

      const now = Date.now();
      await compRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: 'cycle-1',
        startPage: 1,
        endPage: 20,
        startDate: now - 10000,
        endDate: now + 50000,
        participants: [studentUid],
        assistants: ['someone-else'],
      });

      await sessionRef.set({
        studentId: studentUid,
        verifierId: verifierUid,
        status: 'active',
        cycleId: 'cycle-1',
        requiredPages: [1],
        startPage: 1,
        endPage: 1,
        startedAt: now - 5000,
      });

      const res = await handleCompetitionCommand({
        action: 'completeSession',
        competitionId: compId,
        sessionId: sessId,
        studentId: studentUid,
        completedPages: [1],
        recitedPages: [1],
        pageScores: { '1': 88.0 },
      }, { auth: { uid: verifierUid } }, { db, FieldValue, now });

      assert.equal(res.success, true);
      const progressSnap = await progressRef.get();
      assert.deepEqual(progressSnap.data().completedPages, [1]);
    });
  });
}
