const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { after, describe, it } = require('node:test');

const projectId = 'demo-alsheikh-hifz';
if (!process.env.FIRESTORE_EMULATOR_HOST) {
  it('Progress compatibility requires the local demo emulator', { skip: true }, () => {});
  return;
}

if (process.env.GCLOUD_PROJECT !== projectId ||
    process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:18081') {
  throw new Error(`Progress compatibility tests require ${projectId} on 127.0.0.1:18081.`);
}

const callables = require('../index');
const admin = require('../firebase_admin_compat');
const { getApp, deleteApp } = require('firebase-admin/app');
const { FieldPath, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { handleCompetitionCommand } = require('../competition_commands');
const { handleRecordCompetitionReading } = require('../competition_reading');
const {
  handleReactivateCompetition,
  handleResetCompetitionCycleProgress,
} = require('../competition_cycle_commands');

const db = admin.firestore();
const documentId = FieldPath.documentId();
const now = Date.parse('2026-11-21T12:00:00Z');
const hour = 60 * 60 * 1000;
const student = 'legacy-student';
const owner = 'competition-owner';
const auth = (uid, token = {}) => ({ auth: { uid, token } });
const stamp = (time) => Timestamp.fromMillis(time);

after(() => deleteApp(getApp()));

async function competitionFixture(t, overrides = {}, { cycleless = false } = {}) {
  const ref = db.collection('competitions').doc(`compat-${randomUUID()}`);
  t.after(() => db.recursiveDelete(ref));
  const cycleId = overrides.cycleId ?? ref.id;
  await ref.set({
    title: 'Legacy reading competition',
    creatorId: owner,
    creatorRole: 'assistant',
    type: 'recitation',
    verificationType: 'none',
    designatedAssistantId: null,
    defaultVerificationRoute: null,
    startPage: 1,
    endPage: 4,
    startDate: stamp(now - 2 * hour),
    endDate: stamp(now + hour),
    participants: [owner, student, 'ranked-peer'],
    participantsCount: 3,
    status: 'active',
    isGlobal: false,
    autoExtend: false,
    durationDays: 1,
    cycleNumber: 1,
    ...overrides,
    ...(cycleless ? {} : { cycleId }),
  });
  return { ref, cycleId, progress: ref.collection('progress').doc(student) };
}

// November 21 create/join serialization, followed by a self-reading update
// and syncRanks. Neither client write materialized the ranking fields.
function legacyReading(cycleId) {
  return {
    completedPages: [1, 2],
    progressPercent: 50,
    lastUpdated: stamp(now - hour),
    rank: 1,
    lastReadingType: 'visual',
    vocalPagesCount: 1,
    visualPagesCount: 1,
    ...(cycleId === undefined ? {} : { cycleId }),
  };
}

function leaders(ref, cycleId) {
  return ref.collection('progress')
    .where('cycleId', '==', cycleId)
    .orderBy('rankScore', 'desc')
    .orderBy('completedCount', 'desc')
    .orderBy('rankTieAt')
    .orderBy(documentId)
    .limit(10).get();
}

async function seedAdmin(t, prefix) {
  const ref = db.collection('users').doc(`${prefix}-admin`);
  t.after(() => ref.delete());
  await ref.set({ role: 'admin' });
  return auth(ref.id, { admin: true });
}

describe('S1 standing and leaderboard', () => {
  it('excludes unindexed progress while preserving the stored rank, pages and percentage', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t);
    const original = legacyReading(cycleId);
    await progress.set(original);
    await ref.collection('progress').doc('ranked-peer').set({
      ...original, completedPages: [1], progressPercent: 25,
      rank: 2, rankScore: 25, completedCount: 1, rankTieAt: original.lastUpdated,
    });

    const [standing, page, stored] = await Promise.all([
      callables.getCompetitionStanding.run({ competitionId: ref.id }, auth(student)),
      leaders(ref, cycleId),
      progress.get(),
    ]);
    const row = page.docs.find((doc) => doc.id === student)?.data();
    assert.deepEqual(stored.data(), original);
    assert.deepEqual({
      standing, leader: page.docs[0]?.id, pages: row?.completedPages,
      percent: row?.progressPercent,
    }, {
      standing: { success: true, ready: false, rank: null, reason: 'ranking-backfill-required' },
      leader: 'ranked-peer', pages: undefined, percent: undefined,
    });
  });
});

describe('S2 record a new reading', () => {
  const readPage = (ref, cycleId, page = 3) => handleRecordCompetitionReading({
    competitionId: ref.id, expectedCycleId: cycleId, page, isVocalRead: true,
  }, auth(student), { db, now: () => now });

  it('credits first readings, completes the range and displays the current rank', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t, { endPage: 2 });
    await progress.set({
      cycleId, completedPages: [], progressPercent: 0, vocalPagesCount: 0,
      visualPagesCount: 0,
    });
    const read = (page, isVocalRead) => handleRecordCompetitionReading({
      competitionId: ref.id, expectedCycleId: cycleId, page, isVocalRead,
    }, auth(student), { db, now: () => now });
    const results = await Promise.all([read(1, false), read(2, true)]);
    assert.ok(results.every((result) => result.credited));
    assert.equal(results.filter((result) => result.didBecomeComplete).length, 1);
    const [standing, page, stored] = await Promise.all([
      callables.getCompetitionStanding.run({ competitionId: ref.id }, auth(student)),
      leaders(ref, cycleId),
      progress.get(),
    ]);
    assert.deepEqual(standing, { success: true, ready: true, rank: 1 });
    assert.deepEqual(page.docs.map((doc) => doc.id), [student]);
    assert.deepEqual(stored.get('completedPages'), [1, 2]);
    assert.equal(stored.get('progressPercent'), 100);
    assert.equal(stored.get('completedCount'), 2);
    assert.equal(stored.get('vocalPagesCount'), 1);
    assert.equal(stored.get('visualPagesCount'), 1);
  });

  for (const cycleless of [false, true]) {
    it(`keeps pages and both reading counters across retries (${cycleless ? 'no stored cycle' : 'stored cycle'})`, async (t) => {
      const { ref, cycleId, progress } = await competitionFixture(t, {}, { cycleless });
      await progress.set(legacyReading(cycleless ? undefined : cycleId));
      assert.deepEqual(await readPage(ref, cycleId), {
        credited: true, didBecomeComplete: false, newPercent: 75, completedCount: 3,
      });
      const first = (await progress.get()).data();
      assert.deepEqual(await readPage(ref, cycleId), { credited: false });
      assert.deepEqual((await progress.get()).data(), first);
      assert.deepEqual(first.completedPages, [1, 2, 3]);
      assert.equal(first.progressPercent, 75);
      assert.equal(first.vocalPagesCount, 2);
      assert.equal(first.visualPagesCount, 1);
      assert.equal(first.rankScore, 75);
      assert.equal(first.completedCount, 3);
      assert.ok(first.rankTieAt instanceof Timestamp);
      assert.equal(first.cycleId, cycleId);
    });
  }

  it('credits a cycleless participant when the active cycle is the competition ID', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t);
    const original = legacyReading();
    await progress.set(original);
    try {
      assert.equal((await readPage(ref, cycleId)).credited, true);
    } catch (error) {
      assert.deepEqual((await progress.get()).data(), original);
      throw error;
    }
    const updated = (await progress.get()).data();
    assert.deepEqual(updated.completedPages, [1, 2, 3]);
    assert.equal(updated.vocalPagesCount, 2);
    assert.equal(updated.visualPagesCount, 1);
    assert.equal(updated.cycleId, cycleId);
    assert.deepEqual(
      await callables.getCompetitionStanding.run({ competitionId: ref.id }, auth(student)),
      { success: true, ready: true, rank: 1 },
    );
    assert.deepEqual((await leaders(ref, cycleId)).docs.map((doc) => doc.id), [student]);
    assert.deepEqual(await readPage(ref, cycleId), { credited: false });
  });

  it('preserves ambiguous later-cycle history even on a duplicate page', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t, {
      cycleId: 'current-cycle-2', cycleNumber: 2,
    });
    const original = legacyReading();
    await progress.set(original);
    for (const page of [1, 3]) {
      await assert.rejects(readPage(ref, cycleId, page), {
        code: 'failed-precondition', details: { reason: 'ambiguous_progress_cycle' },
      });
    }
    assert.deepEqual((await progress.get()).data(), original);
    assert.equal((await leaders(ref, cycleId)).size, 0);
  });
});

describe('S3 renewal, reactivation and cycle reset', () => {
  it('waits through the active window and grace, then archives prior progress on reset', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t);
    const original = legacyReading(cycleId);
    await progress.set(original);
    const request = { competitionId: ref.id, requestId: 'compat-reactivate-01' };
    const reactivate = (time) => handleReactivateCompetition(request, auth(owner), {
      db, now: time, FieldValue,
    });
    const reset = (expectedCycleId, time) => handleResetCompetitionCycleProgress({
      competitionId: ref.id, expectedCycleId,
    }, auth(student), { db, FieldValue, now: time });
    const archive = ref.collection('cycles').doc(cycleId).collection('progress').doc(student);
    const history = ref.collection('history').doc(request.requestId);

    await assert.rejects(reactivate(now), { code: 'failed-precondition' });
    await assert.rejects(reactivate(now + 2 * hour), { code: 'failed-precondition' });
    assert.deepEqual(await reset(cycleId, now), {
      success: true, reset: false, alreadyCurrent: true, cycleId,
    });
    assert.deepEqual((await progress.get()).data(), original);
    assert.equal((await archive.get()).exists, false);
    assert.equal((await history.get()).exists, false);

    const afterGrace = now + 3 * hour + 1;
    await assert.rejects(reactivate(afterGrace), {
      code: 'failed-precondition', details: { reason: 'ranking-backfill-required' },
    });
    const admin = await seedAdmin(t, ref.id);
    await callables.backfillCompetitionRanking.run({
      competitionId: ref.id, dryRun: false,
    }, admin);
    const repaired = (await progress.get()).data();
    const next = await reactivate(afterGrace);
    assert.notEqual(next.cycleId, cycleId);
    assert.equal((await history.get()).get('cycleId'), cycleId);
    assert.deepEqual((await progress.get()).data(), repaired);
    assert.equal((await reactivate(afterGrace)).cycleId, next.cycleId);
    assert.equal((await reset(cycleId, afterGrace)).cycleChanged, true);
    assert.equal((await reset(next.cycleId, afterGrace)).reset, true);
    assert.deepEqual((await archive.get()).get('completedPages'), [1, 2]);
    assert.equal((await archive.get()).get('progressPercent'), 50);
    assert.deepEqual((await progress.get()).get('completedPages'), []);
    assert.equal((await reset(next.cycleId, afterGrace)).alreadyCurrent, true);
    assert.deepEqual((await archive.get()).get('completedPages'), [1, 2]);
  });

  it('does not reset a cycleless record written within the current dated cycle', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t, {
      cycleId: 'legacy-recurring-cycle-2', cycleNumber: 2,
    });
    // Model the legacy compatibility case: the date is in the open cycle,
    // but the progress document has no explicit cycle ID.
    const original = legacyReading();
    await progress.set(original);
    const payload = { competitionId: ref.id, expectedCycleId: cycleId };
    await assert.rejects(handleResetCompetitionCycleProgress(payload, auth(student), {
      db, FieldValue, now,
    }), { code: 'failed-precondition', details: { reason: 'ambiguous_progress_cycle' } });
    const archive = ref.collection('cycles').doc(ref.id).collection('progress').doc(student);
    const [stored, archived] = await Promise.all([progress.get(), archive.get()]);
    assert.deepEqual({
      activePages: stored.get('completedPages'),
      archivedPages: archived.get('completedPages'),
    }, { activePages: [1, 2], archivedPages: undefined });
    assert.deepEqual(stored.data(), original);
  });

  it('requires an ended cycle document even when a different cycle ID is explicit', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t);
    const oldCycleId = 'unverified-cycle';
    const original = legacyReading(oldCycleId);
    await progress.set(original);
    const reset = () => handleResetCompetitionCycleProgress({
      competitionId: ref.id, expectedCycleId: cycleId,
    }, auth(student), { db, FieldValue, now });
    const oldCycle = ref.collection('cycles').doc(oldCycleId);
    const archive = oldCycle.collection('progress').doc(student);

    const ambiguous = { code: 'failed-precondition', details: { reason: 'ambiguous_progress_cycle' } };
    await assert.rejects(reset, ambiguous);
    await oldCycle.set({ cycleId: oldCycleId, endDate: stamp(now + hour) });
    await assert.rejects(reset, ambiguous);
    assert.deepEqual((await progress.get()).data(), original);
    assert.equal((await archive.get()).exists, false);

    const preserved = { ...original, completedPages: [1], archivedAt: stamp(now - 2 * hour) };
    await oldCycle.set({ cycleId: oldCycleId, endDate: stamp(now - hour) });
    await archive.set(preserved);
    assert.equal((await reset()).reset, true);
    assert.deepEqual((await archive.get()).data(), preserved);
  });

  it('merges current hifz progress and preserves ambiguous or unverified history', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t, {
      type: 'hifz', cycleId: 'hifz-cycle-2', cycleNumber: 2,
    });
    const session = ref.collection('sessions').doc('approved-reading');
    await session.set({
      studentId: student, verifierId: owner, cycleId, status: 'active',
      startPage: 3, endPage: 3, requiredPages: [3], startedAt: stamp(now - 1000),
    });
    const complete = () => handleCompetitionCommand({
      competitionId: ref.id, sessionId: session.id, studentId: student,
      completedPages: [3], recitedPages: [3], pageScores: { 3: 100 },
    }, auth(owner), { db, FieldValue, now });
    const unverified = legacyReading('unknown-hifz-cycle');
    await progress.set(unverified);
    await assert.rejects(complete, { code: 'failed-precondition' });
    assert.deepEqual((await progress.get()).data(), unverified);
    assert.equal((await session.get()).get('status'), 'active');

    const cycleless = legacyReading();
    await progress.set(cycleless);
    await assert.rejects(complete, {
      code: 'failed-precondition', details: { reason: 'ambiguous_progress_cycle' },
    });
    assert.deepEqual((await progress.get()).data(), cycleless);
    assert.equal((await session.get()).get('status'), 'active');

    await progress.set(legacyReading(cycleId));
    assert.equal((await complete()).success, true);
    const stored = await progress.get();
    assert.deepEqual(stored.get('completedPages'), [1, 2, 3]);
    assert.equal(stored.get('cycleId'), cycleId);
    assert.equal((await session.get()).get('status'), 'completed');
    assert.equal((await ref.collection('cycles').doc(ref.id).collection('progress').get()).size, 0);
  });

  it('defers final awards for missing, null and empty cycle markers in renewed competitions', async (t) => {
    const end = stamp(now - 4 * hour);
    const { ref, cycleId, progress } = await competitionFixture(t, {
      cycleId: 'current-cycle-2', cycleNumber: 2, endDate: end,
      startDate: stamp(now - 6 * hour),
    });
    const rankTieAt = stamp(now - 5 * hour);
    const active = { ...legacyReading(cycleId), rankScore: 50, completedCount: 2, rankTieAt };
    await progress.set(active);
    const knownPrior = ref.collection('progress').doc('known-prior');
    await knownPrior.set(legacyReading('verified-cycle-1'));
    const ambiguous = [
      ref.collection('progress').doc('missing-cycle'),
      ref.collection('progress').doc('null-cycle'),
      ref.collection('progress').doc('empty-cycle'),
    ];
    const unknownRows = [legacyReading(), legacyReading(null), legacyReading('')];

    const reward = () => callables.rewardCompetition.run({ competitionId: ref.id }, auth(owner));
    for (const [index, ref] of ambiguous.entries()) {
      await ref.set(unknownRows[index]);
      assert.deepEqual(await reward(), {
        success: true, rewarded: false, reason: 'ranking-backfill-required',
      });
      assert.deepEqual((await ref.get()).data(), unknownRows[index]);
      await ref.delete();
    }
    assert.deepEqual((await reward()).winners, [student]);
    assert.deepEqual((await knownPrior.get()).data(), legacyReading('verified-cycle-1'));
  });

});

describe('S4 scoped ranking repair', () => {
  it('backfills ranking only after admin opt-in and keeps legacy reading data', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t);
    const context = await seedAdmin(t, ref.id);
    const original = legacyReading(cycleId);
    await progress.set(original);
    const input = { competitionId: ref.id };
    const rankBackfill = callables.backfillCompetitionRanking;
    assert.equal(rankBackfill.__trigger.httpsTrigger !== undefined, true);
    await assert.rejects(rankBackfill.run(input, auth(student)), { code: 'permission-denied' });
    assert.equal((await rankBackfill.run(input, context)).planned, 1);
    assert.deepEqual((await progress.get()).data(), original);

    const apply = () => rankBackfill.run({ ...input, dryRun: false }, context);
    assert.equal((await apply()).updated, 1);
    const first = (await progress.get()).data();
    assert.deepEqual(first, { ...original, rankScore: 50, completedCount: 2,
      rankTieAt: original.lastUpdated });
    assert.equal((await apply()).updated, 0);
    assert.deepEqual((await progress.get()).data(), first);
  });
});

describe('Legacy migrations', { skip: 'V2 excludes unrelated legacy migrations' }, () => {
  it('migrates a board answer once and leaves competition progress intact', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t);
    const context = await seedAdmin(t, ref.id);
    const cursor = db.collection('boards').doc(`${ref.id}-00`);
    const board = db.collection('boards').doc(`${ref.id}-01`);
    const key = db.collection('tadabburAnswerKeys').doc(board.id);
    t.after(() => Promise.all([cursor.delete(), board.delete(), key.delete()]));
    const original = legacyReading(cycleId);
    await Promise.all([progress.set(original), cursor.set({ pageNumber: 1 }), board.set({
      pageNumber: 2,
      questions: [{ question: 'Fixture question', options: ['A', 'B'], correctIndex: 0 }],
    })]);
    const migration = callables.migrateBoardAnswerKeys;
    assert.equal(migration.__trigger.httpsTrigger !== undefined, true);
    const input = { cursor: cursor.id, pageSize: 1 };
    await assert.rejects(migration.run(input, auth(student)), { code: 'permission-denied' });
    assert.equal((await migration.run(input, context)).migrated, 1);
    const firstBoard = (await board.get()).data();
    const firstKey = await key.get();
    assert.equal(firstBoard.questions[0].correctIndex, undefined);
    assert.equal(firstKey.exists, true);
    assert.equal((await migration.run(input, context)).alreadyMigrated, 1);
    assert.deepEqual((await board.get()).data(), firstBoard);
    assert.deepEqual((await key.get()).data(), firstKey.data());
    assert.deepEqual((await progress.get()).data(), original);
  });

  it('replays the public profile backfill without changing the stored profile or progress', async (t) => {
    const { ref, cycleId, progress } = await competitionFixture(t);
    const context = await seedAdmin(t, ref.id);
    const learner = db.collection('users').doc(`${ref.id}-learner`);
    const profile = db.collection('publicProfiles').doc(learner.id);
    t.after(() => Promise.all([learner.delete(), profile.delete()]));
    const original = legacyReading(cycleId);
    await Promise.all([progress.set(original), learner.set({ fullName: 'Fixture learner' })]);
    const migration = callables.backfillPublicProfiles;
    assert.equal(migration.__trigger.httpsTrigger !== undefined, true);
    const input = { startAfterUid: context.auth.uid, limit: 1 };
    await assert.rejects(migration.run(input, auth(student)), { code: 'permission-denied' });
    assert.equal((await migration.run(input, context)).processed, 1);
    const first = (await profile.get()).data();
    assert.equal(first.fullName, 'Fixture learner');
    assert.equal((await migration.run(input, context)).processed, 1);
    const repeated = (await profile.get()).data();
    assert.deepEqual((await progress.get()).data(), original);
    const { updatedAt: firstTimestamp, ...firstContent } = first;
    const { updatedAt: repeatedTimestamp, ...repeatedContent } = repeated;
    assert.deepEqual(repeatedContent, firstContent);
    assert.ok(repeatedTimestamp.isEqual(firstTimestamp), 'Replay changes publicProfiles.updatedAt');
  });
});

describe('S5 missing fields in indexed progress queries', () => {
  it('proves independently that missing cycleId or rankScore excludes an existing row', async (t) => {
    const { ref, cycleId } = await competitionFixture(t, {
      participants: [student, 'missing-score', 'ranked-peer'],
    });
    const collection = ref.collection('progress');
    const legacy = legacyReading(cycleId);
    const ranked = { ...legacy, completedCount: 2, rankTieAt: legacy.lastUpdated };
    await Promise.all([
      collection.doc('ranked-peer').set({ ...ranked, rankScore: 50 }),
      collection.doc('missing-score').set(ranked),
      collection.doc(student).set({ ...legacyReading(), rankScore: 50,
        completedCount: 2, rankTieAt: legacy.lastUpdated }),
    ]);
    assert.equal((await collection.get()).size, 3);
    assert.deepEqual((await collection.where('cycleId', '==', cycleId).get()).docs
      .map((doc) => doc.id), ['missing-score', 'ranked-peer']);
    assert.deepEqual((await collection.orderBy('rankScore').get()).docs
      .map((doc) => doc.id), [student, 'ranked-peer']);
    assert.deepEqual((await leaders(ref, cycleId)).docs.map((doc) => doc.id), ['ranked-peer']);

    for (const uid of [student, 'missing-score', 'ranked-peer']) {
      assert.deepEqual(
        await callables.getCompetitionStanding.run({ competitionId: ref.id }, auth(uid)),
        { success: true, ready: false, rank: null, reason: 'ranking-backfill-required' },
      );
    }
  });
});
