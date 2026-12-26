const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const isEmulatorActive =
  process.env.FIRESTORE_EMULATOR_HOST === '127.0.0.1:18081' &&
  process.env.GCLOUD_PROJECT === 'demo-alsheikh-hifz';

if (!isEmulatorActive) {
  describe('Competition ranking emulator integration', () => {
    it('runs only against the local demo Firestore emulator', (t) => {
      t.skip('Emulator not active or environment variables not configured for demo project.');
    });
  });
} else {
  const admin = require('../firebase_admin_compat');
  if (admin.apps.length === 0) admin.initializeApp({ projectId: 'demo-alsheikh-hifz' });
  const db = admin.firestore();
  const {
    handleGetCompetitionStanding,
    handleBackfillCompetitionRanking,
  } = require('../competition_ranking');

  const participantId = (index) => `participant-${String(index).padStart(3, '0')}`;

  describe('Competition ranking emulator integration', () => {
    it('keeps ranks consistent at 49, 50, and 51 participants and pages stable ties', async () => {
      const tieAt = admin.firestore.Timestamp.fromDate(new Date('2026-11-01T12:00:00Z'));
      for (const count of [49, 50, 51]) {
        const competitionId = `ranking-${count}-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
        const cycleId = `${competitionId}-cycle`;
        const ids = Array.from({ length: count }, (_, index) => participantId(index));
        const competitionRef = db.collection('competitions').doc(competitionId);
        await competitionRef.set({
          creatorId: 'owner',
          type: 'recitation',
          cycleId,
          participants: ids,
          startPage: 1,
          endPage: 20,
        });

        let batch = db.batch();
        for (const uid of ids) {
          batch.set(competitionRef.collection('progress').doc(uid), {
            studentId: uid,
            cycleId,
            completedPages: [1],
            progressPercent: 5,
            rankScore: 5,
            completedCount: 1,
            rankTieAt: tieAt,
          });
        }
        await batch.commit();

        const query = competitionRef.collection('progress')
          .where('cycleId', '==', cycleId)
          .orderBy('rankScore', 'desc')
          .orderBy('completedCount', 'desc')
          .orderBy('rankTieAt')
          .orderBy(admin.firestore.FieldPath.documentId());
        const firstPage = await query.limit(50).get();
        const expectedFirst = Math.min(count, 50);
        assert.equal(firstPage.docs.length, expectedFirst);
        assert.equal(firstPage.docs[0].id, participantId(0));
        assert.equal(firstPage.docs.at(-1).id, participantId(expectedFirst - 1));

        const nextPage = firstPage.docs.length === 50
          ? await query.startAfter(firstPage.docs.at(-1)).limit(50).get()
          : { docs: [] };
        const expectedNext = count > 50 ? [participantId(50)] : [];
        assert.deepEqual(nextPage.docs.map((doc) => doc.id), expectedNext);

        for (const index of [0, count - 1]) {
          const uid = participantId(index);
          const result = await handleGetCompetitionStanding(
            { competitionId },
            { auth: { uid, token: {} } },
            { db, documentIdField: admin.firestore.FieldPath.documentId() },
          );
          assert.equal(result.ready, true);
          assert.equal(result.rank, index + 1);
        }
      }
    });

    it('backfills missing rank fields in a bounded, repeatable page', async () => {
      const competitionId = `ranking-backfill-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
      const cycleId = `${competitionId}-cycle`;
      const competitionRef = db.collection('competitions').doc(competitionId);
      const lastUpdated = admin.firestore.Timestamp.fromDate(new Date('2026-10-01T00:00:00Z'));
      await competitionRef.set({
        creatorId: 'owner', type: 'hifz', cycleId, startPage: 1, endPage: 10,
        participants: ['legacy-a', 'legacy-b'], startDate: lastUpdated,
      });
      await db.collection('users').doc('admin').set({ role: 'admin' });
      const batch = db.batch();
      for (const uid of ['legacy-a', 'legacy-b']) {
        batch.set(competitionRef.collection('progress').doc(uid), {
          studentId: uid, cycleId, completedPages: [1, 2], progressPercent: 20,
          pageScores: { '1': 80, '2': 90 }, lastUpdated,
        });
      }
      await batch.commit();

      const context = { auth: { uid: 'admin', token: { admin: true } } };
      const deps = {
        db,
        documentIdField: admin.firestore.FieldPath.documentId(),
        timestampNow: () => admin.firestore.Timestamp.now(),
      };
      const preview = await handleBackfillCompetitionRanking(
        { competitionId }, context, deps,
      );
      assert.equal(preview.dryRun, true);
      assert.equal(preview.planned, 2);
      const unchanged = await competitionRef.collection('progress').get();
      assert.ok(unchanged.docs.every((doc) => doc.data().rankScore === undefined));

      const result = await handleBackfillCompetitionRanking(
        { competitionId, dryRun: false }, context, deps,
      );
      assert.equal(result.dryRun, false);
      assert.equal(result.done, true);
      assert.equal(result.scanned, 2);
      assert.equal(result.updated, 2);
      const progress = await competitionRef.collection('progress').get();
      assert.deepEqual(progress.docs.map((doc) => doc.data().rankScore), [17, 17]);
      assert.ok(progress.docs.every((doc) => doc.data().rankTieAt && doc.data().completedCount === 2));
    });
  });
}
