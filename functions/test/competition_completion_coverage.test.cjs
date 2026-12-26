'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const { handleCompetitionCommand } = require('../competition_commands');

function assertNoUndefinedValues(obj, path = '') {
  if (obj === undefined) {
    throw new Error(`Cannot use "undefined" as a Firestore value at ${path}`);
  }
  if (obj && typeof obj === 'object') {
    for (const [key, value] of Object.entries(obj)) {
      if (value === undefined) {
        throw new Error(`Cannot use "undefined" as a Firestore value at ${path}.${key}`);
      }
      if (value && typeof value === 'object' && !(value instanceof Date) && !value._isServerTimestamp) {
        assertNoUndefinedValues(value, `${path}.${key}`);
      }
    }
  }
}

function createMockDb(initialData = {}) {
  const store = new Map(Object.entries(initialData));
  let committedWrites = 0;

  function documentRef(path, documentId) {
    return {
      path,
      id: documentId,
      collection(subCollectionName) {
        return {
          doc(subDocumentId) {
            return documentRef(`${path}/${subCollectionName}/${subDocumentId}`, subDocumentId);
          },
        };
      },
    };
  }

  const db = {
    collection(collectionName) {
      return {
        doc(documentId) {
          const path = `${collectionName}/${documentId}`;
          return documentRef(path, documentId);
        },
      };
    },
    async runTransaction(updateFn) {
      let writesStarted = false;
      const stagedWrites = [];
      const transaction = {
        async get(ref) {
          if (writesStarted) {
            throw new Error('All reads must execute before any writes');
          }
          const exists = store.has(ref.path);
          const data = exists ? JSON.parse(JSON.stringify(store.get(ref.path))) : undefined;
          return { exists, id: ref.id, ref, data: () => data };
        },
        update(ref, data) {
          writesStarted = true;
          assertNoUndefinedValues(data, ref.path);
          stagedWrites.push({ type: 'update', path: ref.path, data: JSON.parse(JSON.stringify(data)) });
        },
        set(ref, data) {
          writesStarted = true;
          assertNoUndefinedValues(data, ref.path);
          stagedWrites.push({ type: 'set', path: ref.path, data: JSON.parse(JSON.stringify(data)) });
        },
      };

      const result = await updateFn(transaction);
      for (const op of stagedWrites) {
        if (op.type === 'set') {
          store.set(op.path, op.data);
          committedWrites++;
        } else {
          const current = store.get(op.path) || {};
          store.set(op.path, { ...current, ...op.data });
          committedWrites++;
        }
      }
      return result;
    },
    _store: store,
    get _committedWrites() {
      return committedWrites;
    },
  };

  return db;
}

const mockFieldValue = {
  serverTimestamp: () => ({ _isServerTimestamp: true }),
};

const NOW_BASE = 1700000000000;
const verifierUid = 'assistant-verifier-1';
const studentUid = 'student-test-1';
const compId = 'comp-hifz-1';
const sessId = 'session-100';
const progressPath = `competitions/${compId}/progress/${studentUid}`;
const sessionPath = (sessionId) => `competitions/${compId}/sessions/${sessionId}`;
const endedCycle = {
  [`competitions/${compId}/cycles/cycle-old`]: { cycleId: 'cycle-old', endDate: NOW_BASE - 200000 },
};

const baseComp = {
  id: compId,
  type: 'hifz',
  status: 'active',
  cycleId: 'cycle-1',
  startPage: 1,
  endPage: 20,
  startDate: NOW_BASE - 100000,
  endDate: NOW_BASE + 100000,
  participants: [studentUid],
};

const baseSession = {
  competitionId: compId,
  studentId: studentUid,
  verifierId: verifierUid,
  status: 'active',
  cycleId: 'cycle-1',
  requiredPages: [1, 2, 3, 4],
  startPage: 1,
  endPage: 4,
  startedAt: NOW_BASE - 50000,
};

function payload(overrides = {}) {
  return {
    action: 'completeSession',
    competitionId: compId,
    sessionId: sessId,
    studentId: studentUid,
    completedPages: [1],
    recitedPages: [1],
    pageScores: { '1': 90.0 },
    ...overrides,
  };
}

function seed(extra = {}) {
  return {
    [`competitions/${compId}`]: baseComp,
    [sessionPath(sessId)]: baseSession,
    [progressPath]: {
      cycleId: 'cycle-1',
      completedPages: [],
      qualitySessionCount: 0,
    },
    ...extra,
  };
}

async function complete(db, input) {
  return handleCompetitionCommand(input, { auth: { uid: verifierUid } }, {
    db,
    FieldValue: mockFieldValue,
    now: NOW_BASE,
  });
}

describe('Competition completion server coverage migrated from Dart', () => {
  it('retains and stamps cycleless progress in the original competition cycle', async () => {
    const progress = { completedPages: [2], qualitySessionCount: 1, pageScores: { 2: 90 } };
    const db = createMockDb(seed({
      [`competitions/${compId}`]: { ...baseComp, cycleId: compId, cycleNumber: 1 },
      [sessionPath(sessId)]: { ...baseSession, cycleId: compId },
      [progressPath]: progress,
    }));
    await complete(db, payload());
    const stored = db._store.get(progressPath);
    assert.deepEqual(stored.completedPages, [1, 2]);
    assert.equal(stored.cycleId, compId);
  });

  it('historical quality score is preserved weighted with new pageScores', async () => {
    const mockDb = createMockDb(seed({
      [sessionPath(sessId)]: { ...baseSession, requiredPages: [5], startPage: 5, endPage: 5 },
      [progressPath]: {
        cycleId: 'cycle-1',
        completedPages: [1, 2, 3, 4],
        pageScores: { '1': 70.0, '2': 70.0, '3': 70.0, '4': 70.0 },
        qualitySessionCount: 4,
        qualityScoreAccumulated: 70.0,
      },
    }));

    await complete(mockDb, payload({
      completedPages: [5],
      recitedPages: [5],
      pageScores: { '5': 100.0 },
    }));

    const progress = mockDb._store.get(progressPath);
    assert.equal(progress.qualityScoreAccumulated, 76.0);
    assert.equal(progress.qualitySessionCount, 5);
    assert.deepEqual(progress.completedPages, [1, 2, 3, 4, 5]);
    assert.deepEqual(progress.pageScores, {
      '1': 70.0, '2': 70.0, '3': 70.0, '4': 70.0, '5': 100.0,
    });
  });

  it('cycle reset with accredited pages does not merge old grades or mistakes', async () => {
    const mockDb = createMockDb(seed({
      ...endedCycle,
      [progressPath]: {
        cycleId: 'cycle-old',
        completedPages: [1, 2],
        pageScores: { '1': 50.0, '2': 60.0 },
        severityAccumulated: { '1': 2 },
        qualitySessionCount: 2,
      },
    }));

    await complete(mockDb, payload({
      completedPages: [3],
      recitedPages: [3],
      pageScores: { '3': 100.0 },
      severityCounts: { '2': 1 },
    }));

    const progress = mockDb._store.get(progressPath);
    assert.equal(progress.cycleId, 'cycle-1');
    assert.deepEqual(progress.completedPages, [3]);
    assert.deepEqual(progress.pageScores, { '3': 100.0 });
    assert.deepEqual(progress.severityAccumulated, { '2': 1 });
    assert.equal(progress.qualitySessionCount, 1);
    assert.equal(progress.qualityScoreAccumulated, 100.0);
  });

  it('cycle reset with zero accredited pages does not retain old grades or mistakes', async () => {
    const mockDb = createMockDb(seed({
      ...endedCycle,
      [progressPath]: {
        cycleId: 'cycle-old',
        completedPages: [1, 2],
        pageScores: { '1': 50.0 },
        severityAccumulated: { '2': 4 },
        qualitySessionCount: 3,
        qualityScoreAccumulated: 50.0,
      },
    }));

    await complete(mockDb, payload({
      completedPages: [],
      recitedPages: [1, 2, 3, 4],
      pageScores: {},
      severityCounts: {},
    }));

    const progress = mockDb._store.get(progressPath);
    assert.equal(progress.cycleId, 'cycle-1');
    assert.deepEqual(progress.completedPages, []);
    assert.deepEqual(progress.pageScores, {});
    assert.deepEqual(progress.severityAccumulated, {});
    assert.equal(progress.qualitySessionCount, 0);
    // The server stores null when the new cycle has no accredited quality data.
    // Standings read this field only when qualitySessionCount > 0.
    assert.equal(progress.qualityScoreAccumulated, null);
  });

  it('rejects a selected page without a score and leaves progress unchanged', async () => {
    const mockDb = createMockDb(seed({
      [progressPath]: {
        cycleId: 'cycle-old',
        completedPages: [1, 2],
        pageScores: { '1': 50.0 },
        qualityScoreAccumulated: 50.0,
      },
    }));

    // Every selected page must carry a score. Production callers always send
    // pageScores, so a payload without them is rejected rather than graded.
    await assert.rejects(
      () => complete(mockDb, payload({
        completedPages: [3],
        recitedPages: [3],
        pageScores: {},
      })),
      (err) => err.code === 'invalid-argument' && /missing a valid score in pageScores/.test(err.message)
    );

    const progress = mockDb._store.get(progressPath);
    assert.equal(progress.cycleId, 'cycle-old');
    assert.deepEqual(progress.completedPages, [1, 2]);
  });

  it('missing progress document is created atomically on completion so achievements are not lost', async () => {
    const initial = seed();
    delete initial[progressPath];
    const mockDb = createMockDb(initial);

    await complete(mockDb, payload({
      completedPages: [3],
      recitedPages: [3],
      pageScores: { '3': 90.0 },
    }));

    const progress = mockDb._store.get(progressPath);
    assert.ok(progress);
    assert.deepEqual(progress.completedPages, [3]);
    assert.equal(progress.cycleId, 'cycle-1');
    assert.equal(progress.qualitySessionCount, 1);
    assert.equal(mockDb._committedWrites, 3);
    assert.deepEqual([...mockDb._store.entries()].filter(([key]) =>
      key.startsWith(`accountDeletionLocators/${studentUid}/entries/`)).map(([, value]) => value),
    [{ type: 'competition-progress', competitionId: compId }]);
  });

  it('rejects verifier progress writes for a fenced student before committing the session', async () => {
    const mockDb = createMockDb(seed({ [`accountDeletionFences/${studentUid}`]: {} }));
    await assert.rejects(complete(mockDb, payload({
      completedPages: [3], recitedPages: [3], pageScores: { '3': 90.0 },
    })), { code: 'failed-precondition' });
    assert.equal(mockDb._committedWrites, 0);
    assert.equal(mockDb._store.get(sessionPath(sessId)).status, 'active');
  });

  it('old cycle progress document with active session initializes active cycle and records session', async () => {
    const mockDb = createMockDb(seed({
      ...endedCycle,
      [progressPath]: {
        cycleId: 'cycle-old',
        completedPages: [1, 2],
        qualitySessionCount: 5,
      },
    }));

    await complete(mockDb, payload({
      completedPages: [3],
      recitedPages: [3],
      pageScores: { '3': 95.0 },
    }));

    const progress = mockDb._store.get(progressPath);
    assert.equal(progress.cycleId, 'cycle-1');
    assert.deepEqual(progress.completedPages, [3]);
    assert.equal(progress.qualitySessionCount, 1);
    assert.equal(mockDb._store.get(sessionPath(sessId)).status, 'completed');
  });

  it('sequential completions do not lose progress updates (mock concurrency fallback)', async () => {
    const secondSessionId = 'session-101';
    const mockDb = createMockDb(seed({
      [sessionPath(secondSessionId)]: {
        ...baseSession,
        requiredPages: [6, 7, 8, 9, 10],
        startPage: 6,
        endPage: 10,
      },
    }));

    await complete(mockDb, payload({
      completedPages: [1],
      recitedPages: [1],
      pageScores: { '1': 100.0 },
    }));
    await complete(mockDb, payload({
      sessionId: secondSessionId,
      completedPages: [6],
      recitedPages: [6],
      pageScores: { '6': 100.0 },
    }));

    const progress = mockDb._store.get(progressPath);
    assert.deepEqual(progress.completedPages, [1, 6]);
    assert.deepEqual(progress.pageScores, { '1': 100.0, '6': 100.0 });
    assert.equal(progress.qualitySessionCount, 2);
    assert.equal(progress.qualityScoreAccumulated, 100.0);
  });
});
