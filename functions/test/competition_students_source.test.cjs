/**
 * Private competition creation must use the assistants link on each student
 * (the source the app shows as "طلابي"), not the creator's students mirror.
 * Runs only against the local demo Firestore emulator.
 */

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const PROJECT = 'demo-alsheikh-hifz';
const firestoreEmulatorHost = process.env.FIRESTORE_EMULATOR_HOST || '';
const active =
  /^127\.0\.0\.1:\d+$/.test(firestoreEmulatorHost) &&
  process.env.GCLOUD_PROJECT === PROJECT;

if (!active) {
  describe('Private competition students source (emulator)', () => {
    it('SKIPPED: only runs against the local demo Firestore emulator', (t) => {
      t.skip(`Set FIRESTORE_EMULATOR_HOST to a loopback port and GCLOUD_PROJECT=${PROJECT}.`);
    });
  });
} else {
  const exportedFunctions = require('../index');
  const admin = require('../firebase_admin_compat');
  const db = admin.firestore();

  function uniqueId(prefix) {
    return `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
  }

  function payloadFor(participantIds) {
    const now = Date.now();
    return {
      requestId: uniqueId('students_source_request'), title: 'منافسة مصدر الربط', type: 'recitation',
      verificationType: 'none', startPage: 1, endPage: 10, durationDays: 2,
      startDateMillis: now - 60_000, endDateMillis: now + 86_400_000, participantIds,
    };
  }

  describe('Private competition students source (emulator)', () => {
    it('accepts a linked student when the creator has no students mirror field', async (t) => {
      const owner = uniqueId('mirror_free_owner');
      const student = uniqueId('mirror_free_student');
      const users = db.collection('users');
      await users.doc(owner).set({ role: 'student' });
      await users.doc(student).set({ assistants: [owner] });
      t.after(async () => {
        const roots = await db.collection('competitions').where('creatorId', '==', owner).get();
        await Promise.all(roots.docs.map((doc) => db.recursiveDelete(doc.ref)));
        await users.doc(student).delete();
        await users.doc(owner).delete();
      });

      const result = await exportedFunctions.createPrivateCompetition.run(
        payloadFor([student]), { auth: { uid: owner } },
      );
      assert.equal(result.success, true);
      assert.equal(typeof result.competitionId, 'string');
    });

    it('rejects a creator who has no student linked from any side', async (t) => {
      const owner = uniqueId('unlinked_owner');
      const users = db.collection('users');
      await users.doc(owner).set({ role: 'student' });
      t.after(async () => {
        await users.doc(owner).delete();
      });

      await assert.rejects(
        exportedFunctions.createPrivateCompetition.run(payloadFor([]), { auth: { uid: owner } }),
        { code: 'permission-denied' },
      );
    });

    it('rejects a participant who does not list the creator as assistant', async (t) => {
      const owner = uniqueId('reject_owner');
      const linked = uniqueId('reject_linked');
      const stranger = uniqueId('reject_stranger');
      const users = db.collection('users');
      await users.doc(owner).set({ role: 'student' });
      await users.doc(linked).set({ assistants: [owner] });
      await users.doc(stranger).set({ assistants: [] });
      t.after(async () => {
        const roots = await db.collection('competitions').where('creatorId', '==', owner).get();
        await Promise.all(roots.docs.map((doc) => db.recursiveDelete(doc.ref)));
        await users.doc(linked).delete();
        await users.doc(stranger).delete();
        await users.doc(owner).delete();
      });

      await assert.rejects(
        exportedFunctions.createPrivateCompetition.run(
          payloadFor([linked, stranger]), { auth: { uid: owner } },
        ),
        { code: 'permission-denied' },
      );
    });
  });
}
