const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const {
  calculateProgressRank,
  handleBackfillCompetitionRanking,
  handleGetCompetitionStanding,
  handleRewardCompetition,
} = require('../competition_ranking');

function makeDb(documents, leaders = []) {
  const writes = [];
  const reference = (path) => ({ path });
  const db = {
    collection(name) {
      return {
        doc(id) {
          const path = `${name}/${id}`;
          return {
            path,
            async get() {
              const value = documents.get(path);
              return { exists: value !== undefined, data: () => value };
            },
            collection(subcollection) {
              const base = `${path}/${subcollection}`;
              return {
                doc(subId) {
                  const path = `${base}/${subId}`;
                  return {
                    path,
                    async get() {
                      const value = documents.get(path);
                      return { exists: value !== undefined, data: () => value };
                    },
                  };
                },
                count() {
                  return { async get() {
                    return { data: () => ({ count: documents.get('count:') || 0 }) };
                  } };
                },
                where(field, operator, value) {
                  const buildQuery = (constraints) => ({
                    where(nextField, nextOperator, nextValue) {
                      return buildQuery([...constraints, [nextField, nextOperator, nextValue]]);
                    },
                    orderBy() { return this; },
                    limit() { return this; },
                    count() {
                      return { async get() {
                        const signature = constraints.map(([f, o, v]) => `${f}${o}${v}`).join('|');
                        const count = documents.get(`count:${signature}`) || 0;
                        return { data: () => ({ count }) };
                      } };
                    },
                    async get() {
                      return { docs: leaders.map((winner) => ({ id: winner.uid, data: () => winner.data || {} })) };
                    },
                  });
                  return buildQuery([[field, operator, value]]);
                },
                orderBy() {
                  let cursor;
                  return {
                    limit(size) {
                      return {
                        where() { return this; },
                        orderBy() { return this; },
                        startAfter(id) { cursor = id; return this; },
                        async get() {
                          const prefix = `${base}/`;
                          const docs = [...documents.entries()]
                            .filter(([key]) => key.startsWith(prefix) && !key.slice(prefix.length).includes('/'))
                            .map(([key, value]) => ({ id: key.slice(prefix.length), ref: reference(key), data: () => value }))
                            .filter(({id}) => cursor === undefined || id > cursor)
                            .sort((a, b) => a.id.localeCompare(b.id)).slice(0, size);
                          return { docs };
                        },
                      };
                    },
                  };
                },
              };
            },
          };
        },
      };
    },
    batch() {
      return { update: (ref, data) => writes.push({ type: 'update', ref, data }),
        async commit() { for (const write of writes) documents.set(write.ref.path, { ...documents.get(write.ref.path), ...write.data }); } };
    },
    async runTransaction(callback) {
      const staged = [];
      let writing = false;
      const transaction = {
        async get(ref) {
          if (writing) throw new Error('transaction reads must precede writes');
          if (ref.get) return ref.get();
          const value = documents.get(ref.path);
          return { exists: value !== undefined, data: () => value };
        },
        update(ref, data) { writing = true; staged.push({ ref, data }); },
        set(ref, data) { writing = true; staged.push({ ref, data, overwrite: true }); },
      };
      const result = await callback(transaction);
      for (const {ref, data, overwrite} of staged) {
        documents.set(ref.path, overwrite ? data : { ...documents.get(ref.path), ...data });
      }
      return result;
    },
  };
  return db;
}

describe('competition ranking contract', () => {
  it('repairs progress and locates it atomically for unfenced owners only', async () => {
    const documents = new Map([
      ['users/admin', { role: 'admin' }],
      ['competitions/c', { type: 'recitation', startPage: 1, endPage: 10, cycleId: 'cycle' }],
      ['competitions/c/progress/fenced', { cycleId: 'cycle', completedPages: [1] }],
      ['competitions/c/progress/peer', { cycleId: 'cycle', completedPages: [1, 2] }],
      ['competitions/c/progress/conflict', { studentId: 'peer', cycleId: 'cycle', completedPages: [1] }],
      ['accountDeletionFences/fenced', {}],
    ]);
    const result = await handleBackfillCompetitionRanking(
      { competitionId: 'c', dryRun: false }, { auth: { uid: 'admin', token: { admin: true } } },
      { db: makeDb(documents) },
    );
    assert.equal(result.updated, 1);
    assert.equal(result.ambiguous, 1);
    assert.equal(documents.get('competitions/c/progress/fenced').rankScore, undefined);
    assert.equal(documents.get('competitions/c/progress/conflict').rankScore, undefined);
    assert.equal(documents.get('competitions/c/progress/peer').rankScore, 20);
    const locators = [...documents.entries()].filter(([key]) => key.startsWith('accountDeletionLocators/'));
    assert.equal(locators.length, 1);
    assert.match(locators[0][0], /^accountDeletionLocators\/peer\/entries\/[a-f0-9]{64}$/);
    assert.deepEqual(locators[0][1], { type: 'competition-progress', competitionId: 'c' });
  });

  it('uses the server hifz score calculation for backfill', () => {
    const result = calculateProgressRank({
      competition: { type: 'hifz', startPage: 1, endPage: 10 },
      progress: { completedPages: [1, 2], pageScores: { 1: 90, 2: 80 }, progressPercent: 20 },
    });
    assert.deepEqual(result, { rankScore: 17, completedCount: 2 });
  });

  it('computes a participant rank from indexed counts in the current cycle', async () => {
    const tieAt = new Date('2026-11-20T12:00:00Z');
    const documents = new Map([
      ['competitions/c', { participants: ['me'], cycleId: 'c-cycle-2' }],
      ['competitions/c/progress/me', { cycleId: 'c-cycle-2', rankScore: 50, completedCount: 5, rankTieAt: tieAt }],
      ['count:cycleId==c-cycle-2|rankScore>50', 2],
      ['count:cycleId==c-cycle-2|rankScore==50|completedCount>5', 1],
      [`count:cycleId==c-cycle-2|rankScore==50|completedCount==5|rankTieAt<${tieAt}`, 3],
      [`count:cycleId==c-cycle-2|rankScore==50|completedCount==5|rankTieAt==${tieAt}|__name__<me`, 2],
    ]);
    const result = await handleGetCompetitionStanding(
      { competitionId: 'c' }, { auth: { uid: 'me' } }, { db: makeDb(documents) },
    );
    assert.equal(result.rank, 9);
  });

  it('awards the indexed leaderboard winners once and finalizes atomically', async () => {
    const documents = new Map([
      ['competitions/c', { creatorId: 'owner', title: 'Challenge', cycleId: 'cycle', endDate: new Date('2026-11-01'), status: 'active' }],
      ['users/first', { badges: [] }], ['users/second', { badges: [] }],
      ['users/third', { badges: [] }],
    ]);
    const leaders = [{ uid: 'first' }, { uid: 'second' }, { uid: 'third' }];
    const db = makeDb(documents, leaders);
    const deps = { db, now: Date.parse('2026-11-21'), serverTimestamp: () => new Date('2026-11-21'), timestampNow: () => new Date('2026-11-21') };
    const result = await handleRewardCompetition(
      { competitionId: 'c' }, { auth: { uid: 'owner', token: {} } }, deps,
    );
    assert.deepEqual(result.winners, ['first', 'second', 'third']);
    assert.equal(documents.get('users/first').badges[0].type, 'gold');
    assert.equal(documents.get('users/second').badges[0].type, 'silver');
    assert.equal(documents.get('users/third').badges[0].type, 'bronze');
    assert.equal(documents.get('competitions/c').status, 'completed');
    assert.equal(documents.get('competitions/c').isRewarded, true);
  });

  it('rejects reward requests from non-owners', async () => {
    const db = makeDb(new Map([['competitions/c', { creatorId: 'owner' }]]));
    await assert.rejects(
      handleRewardCompetition({ competitionId: 'c' }, { auth: { uid: 'other', token: {} } }, { db }),
      { code: 'permission-denied' },
    );
  });

  it('keeps a competition open during the two-hour completion grace period', async () => {
    const now = Date.parse('2026-11-21T14:00:00Z');
    const documents = new Map([
      ['competitions/c', {
        creatorId: 'owner', cycleId: 'cycle',
        endDate: new Date(now - 60 * 60 * 1000), status: 'active',
      }],
    ]);
    const result = await handleRewardCompetition(
      { competitionId: 'c' },
      { auth: { uid: 'owner', token: {} } },
      { db: makeDb(documents), now },
    );
    assert.deepEqual(result, {
      success: true, rewarded: false, reason: 'completion-grace',
    });
    assert.equal(documents.get('competitions/c').status, 'active');
  });

  it('does not report a partial rank while cycle renewal is running', async () => {
    const db = makeDb(new Map([
      ['competitions/c', { participants: ['me'], renewalState: { phase: 'progress' } }],
    ]));
    const result = await handleGetCompetitionStanding(
      { competitionId: 'c' }, { auth: { uid: 'me' } }, { db },
    );
    assert.deepEqual(result, {
      success: true, ready: false, rank: null, reason: 'competition-renewing',
    });
  });

  it('does not finalize the dedicated weekly Friday competition', async () => {
    const documents = new Map([
      ['competitions/c', {
        creatorId: 'owner', autoExtend: true, recurrenceType: 'weekly_friday',
        endDate: new Date('2026-11-01'), status: 'active',
      }],
    ]);
    const result = await handleRewardCompetition(
      { competitionId: 'c' },
      { auth: { uid: 'owner', token: {} } },
      { db: makeDb(documents), now: Date.parse('2026-11-21') },
    );
    assert.deepEqual(result, { success: true, rewarded: false, reason: 'weekly-friday' });
    assert.equal(documents.get('competitions/c').status, 'active');
  });
});
