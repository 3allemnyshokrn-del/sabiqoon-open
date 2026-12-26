'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
  handleRecordCompetitionReading,
} = require('../competition_reading');

const START = Date.parse('2026-11-29T10:00:00Z');
const END = Date.parse('2026-11-29T11:00:00Z');
const SERVER_TIMESTAMP = Object.freeze({ serverTimestamp: true });
class FakeRef {
  constructor(path, store) {
    this.path = path;
    this.store = store;
  }

  collection(name) {
    return new FakeRef(`${this.path}/${name}`, this.store);
  }

  doc(id) {
    return new FakeRef(`${this.path}/${id}`, this.store);
  }
}

class FakeTransaction {
  constructor(store) {
    this.store = store;
    this.reads = [];
    this.writes = [];
    this.hasWritten = false;
  }

  async get(ref) {
    assert.equal(this.hasWritten, false, 'transaction reads must precede writes');
    this.reads.push(ref.path);
    return {
      exists: this.store.has(ref.path),
      data: () => this.store.get(ref.path),
    };
  }

  async getAll(...refs) {
    return Promise.all(refs.map((ref) => this.get(ref)));
  }

  update(ref, value) {
    this.hasWritten = true;
    this.writes.push({ path: ref.path, value: { ...this.store.get(ref.path), ...value } });
  }

  set(ref, value) {
    this.hasWritten = true;
    this.writes.push({ path: ref.path, value });
  }
}

function harness({ competition = {}, progress = {}, now = START + 1000, beforeCommit } = {}) {
  const store = new Map([
    ['competitions/comp-1', {
      type: 'recitation',
      status: 'active',
      renewalState: null,
      isRewarded: false,
      startDate: new Date(START),
      endDate: new Date(END),
      startPage: 10,
      endPage: 12,
      participants: ['student-1'],
      cycleId: 'cycle-1',
      ...competition,
    }],
    ['competitions/comp-1/progress/student-1', {
      completedPages: [10],
      cycleId: 'cycle-1',
      vocalPagesCount: 3,
      visualPagesCount: 2,
      ...progress,
    }],
  ]);
  const transactions = [];
  const db = {
    collection(name) {
      return new FakeRef(name, store);
    },
    async runTransaction(callback) {
      for (let attempt = 0; attempt < 2; attempt++) {
        const transaction = new FakeTransaction(store);
        transactions.push(transaction);
        const result = await callback(transaction);
        if (attempt === 0 && beforeCommit?.(store)) continue;
        for (const {path, value} of transaction.writes) store.set(path, value);
        return result;
      }
    },
  };
  const input = {
    competitionId: 'comp-1',
    page: 11,
    isVocalRead: true,
    expectedCycleId: null,
  };
  const context = { auth: { uid: 'student-1' } };
  const invoke = (data = input, auth = context) => handleRecordCompetitionReading(
    data,
    auth,
    {
      db,
      now: () => now,
      FieldValue: { serverTimestamp: () => SERVER_TIMESTAMP },
    },
  );
  return { store, transactions, input, context, invoke };
}

test('credits an in-range page and updates bounded progress fields', async () => {
  const h = harness();
  const result = await h.invoke();

  assert.deepEqual(result, {
    credited: true,
    didBecomeComplete: false,
    newPercent: (2 / 3) * 100,
    completedCount: 2,
  });
  assert.deepEqual(h.store.get('competitions/comp-1/progress/student-1'), {
    completedPages: [10, 11],
    cycleId: 'cycle-1',
    vocalPagesCount: 4,
    visualPagesCount: 2,
    progressPercent: (2 / 3) * 100,
    rankScore: (2 / 3) * 100,
    completedCount: 2,
    rankTieAt: SERVER_TIMESTAMP,
    lastUpdated: SERVER_TIMESTAMP,
    lastReadingType: 'vocal',
  });
  assert.deepEqual(h.transactions[0].reads, [
    'competitions/comp-1',
    'competitions/comp-1/progress/student-1',
    'accountDeletionFences/student-1',
  ]);
  const entries = [...h.store.entries()].filter(([path]) =>
    path.startsWith('accountDeletionLocators/student-1/entries/'));
  assert.deepEqual(entries.map(([, value]) => value), [
    { type: 'competition-progress', competitionId: 'comp-1' },
  ]);
  await h.invoke({ ...h.input, page: 12 });
  assert.deepEqual([...h.store.keys()].filter((path) =>
    path.startsWith('accountDeletionLocators/student-1/entries/')), entries.map(([path]) => path));
});

test('retry after a fence arrives commits neither reading nor locator', async () => {
  const h = harness({ beforeCommit(store) {
    store.set('accountDeletionFences/student-1', {});
    return true;
  } });
  await assert.rejects(h.invoke(), { code: 'failed-precondition' });
  assert.equal(h.transactions.length, 2);
  assert.equal(h.transactions[1].writes.length, 0);
  assert.deepEqual(h.store.get('competitions/comp-1/progress/student-1').completedPages, [10]);
  assert.equal([...h.store.keys()].some((path) => path.startsWith('accountDeletionLocators/')), false);
});

test('rejects a page outside the competition range', async () => {
  const h = harness({});
  await assert.rejects(
    h.invoke({ ...h.input, page: 13 }),
    (error) => error.code === 'invalid-argument',
  );
  assert.equal(h.transactions[0].writes.length, 0);
});

test('rejects readings before the competition starts', async () => {
  const h = harness({ now: START - 1 });
  await assert.rejects(
    h.invoke(),
    (error) => error.code === 'failed-precondition',
  );
  assert.equal(h.transactions[0].writes.length, 0);
});

test('rejects readings after the competition ends', async () => {
  const h = harness({ now: END + 1 });
  await assert.rejects(
    h.invoke(),
    (error) => error.code === 'failed-precondition',
  );
  assert.equal(h.transactions[0].writes.length, 0);
});

test('rejects a user who is not a participant', async () => {
  const h = harness();
  await assert.rejects(
    h.invoke(h.input, { auth: { uid: 'outsider' } }),
    (error) => error.code === 'permission-denied',
  );
  assert.equal(h.transactions[0].writes.length, 0);
});

test('rejects competitions that are not recitation competitions', async () => {
  const h = harness({ competition: { type: 'hifz' } });
  await assert.rejects(
    h.invoke(),
    (error) => error.code === 'failed-precondition',
  );
  assert.equal(h.transactions[0].writes.length, 0);
});

test('does not count a duplicate page or write progress', async () => {
  const h = harness({ progress: {
    completedPages: [10, 11], rankScore: 200 / 3, completedCount: 2, rankTieAt: new Date(START),
  } });
  assert.deepEqual(await h.invoke(), { credited: false });
  assert.equal(h.transactions[0].writes.length, 0);
});

test('reports a cycle mismatch and the current cycle without writing', async () => {
  const h = harness({ progress: { cycleId: 'old-cycle' } });
  await assert.rejects(
    h.invoke(),
    (error) => error.code === 'failed-precondition' &&
      error.message === 'cycle_mismatch' &&
      error.details.cycleId === 'cycle-1',
  );
  assert.equal(h.transactions[0].writes.length, 0);
});

test('returns no credit when the client expected a previous cycle', async () => {
  const h = harness();
  assert.deepEqual(
    await h.invoke({ ...h.input, expectedCycleId: 'old-cycle' }),
    { credited: false },
  );
  assert.equal(h.transactions[0].writes.length, 0);
});

test('calculates 100 percent and completion on the final page', async () => {
  const h = harness({ progress: { completedPages: [10, 11] } });
  const result = await h.invoke({ ...h.input, page: 12, isVocalRead: false });

  assert.deepEqual(result, {
    credited: true,
    didBecomeComplete: true,
    newPercent: 100,
    completedCount: 3,
  });
  const progress = h.store.get('competitions/comp-1/progress/student-1');
  assert.deepEqual(progress.completedPages, [10, 11, 12]);
  assert.equal(progress.visualPagesCount, 3);
  assert.equal(progress.lastReadingType, 'visual');
});

test('does not accept client acceptedAt as a substitute for server time', async () => {
  const h = harness();
  await assert.rejects(
    h.invoke({ ...h.input, acceptedAt: new Date(START - 60_000) }),
    (error) => error.code === 'invalid-argument',
  );
  assert.equal(h.transactions.length, 0);
});
