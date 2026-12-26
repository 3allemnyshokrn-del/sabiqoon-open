/**
 * competition_commands.test.cjs
 *
 * Transactional command-handler tests for completeSession.
 * Uses staged writes and atomic commit to verify rollback, authorization,
 * idempotency, and the reviewed server completion contract.
 */

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const { handleCompetitionCommand } = require('../competition_commands');

function assertNoUndefinedValues(obj, path = '') {
  if (obj === undefined) {
    throw new Error(`Cannot use "undefined" as a Firestore value at ${path}`);
  }
  if (obj && typeof obj === 'object') {
    for (const [k, v] of Object.entries(obj)) {
      if (v === undefined) {
        throw new Error(`Cannot use "undefined" as a Firestore value at ${path}.${k}`);
      }
      if (v && typeof v === 'object' && !(v instanceof Date) && !v._isServerTimestamp) {
        assertNoUndefinedValues(v, `${path}.${k}`);
      }
    }
  }
}

function createMockDb(initialData = {}) {
  const store = new Map(Object.entries(initialData));
  let committedWrites = 0;

  const db = {
    collection(collName) {
      return {
        doc(docId) {
          const path = `${collName}/${docId}`;
          return {
            path,
            id: docId,
            collection(subCollName) {
              return {
                doc(subDocId) {
                  return {
                    path: `${path}/${subCollName}/${subDocId}`,
                    id: subDocId,
                  };
                },
              };
            },
          };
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
        } else if (op.type === 'update') {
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

describe('Competition Completion - Authentication & Routing', () => {
  it('rejects unauthenticated caller', async () => {
    const mockDb = createMockDb();
    await assert.rejects(
      () => handleCompetitionCommand({ action: 'completeSession' }, null, { db: mockDb }),
      (err) => err.code === 'unauthenticated'
    );
  });

  it('rejects unsupported actions including selfReading', async () => {
    const mockDb = createMockDb();
    const context = { auth: { uid: 'user-1' } };
    for (const action of ['selfReading', 'unknownAction']) {
      await assert.rejects(
        () => handleCompetitionCommand({ action }, context, { db: mockDb }),
        (err) => err.code === 'invalid-argument'
      );
    }
  });
});

describe('Competition Completion - completeSession contract', () => {
  const verifierUid = 'assistant-verifier-1';
  const studentUid = 'student-test-1';
  const compId = 'comp-hifz-1';
  const sessId = 'session-100';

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
      [`competitions/${compId}/sessions/${sessId}`]: baseSession,
      [`competitions/${compId}/progress/${studentUid}`]: {
        cycleId: 'cycle-1',
        completedPages: [],
        qualitySessionCount: 0,
      },
      ...extra,
    };
  }

  it('rejects a pending session and commits zero writes', async () => {
    const mockDb = createMockDb(
      seed({ [`competitions/${compId}/sessions/${sessId}`]: { ...baseSession, status: 'pending' } })
    );

    await assert.rejects(
      () => handleCompetitionCommand(payload(), { auth: { uid: verifierUid } }, {
        db: mockDb,
        FieldValue: mockFieldValue,
        now: NOW_BASE,
      }),
      (err) => err.code === 'failed-precondition' && /Session must be active/.test(err.message)
    );

    assert.equal(mockDb._committedWrites, 0);
    assert.equal(mockDb._store.get(`competitions/${compId}/sessions/${sessId}`).status, 'pending');
  });

  it('pauses completion during bounded cycle renewal without writing', async () => {
    const mockDb = createMockDb(seed({
      [`competitions/${compId}`]: {
        ...baseComp,
        renewalState: { phase: 'progress', progressCursor: 'student-100' },
      },
    }));
    await assert.rejects(
      () => handleCompetitionCommand(payload(), { auth: { uid: verifierUid } }, {
        db: mockDb,
        FieldValue: mockFieldValue,
        now: NOW_BASE,
      }),
      (err) => err.code === 'failed-precondition' && /renewal is in progress/.test(err.message),
    );
    assert.equal(mockDb._committedWrites, 0);
  });

  it('rejects recitation competitions for completion', async () => {
    const mockDb = createMockDb(
      seed({ [`competitions/${compId}`]: { ...baseComp, type: 'recitation' } })
    );

    await assert.rejects(
      () => handleCompetitionCommand(payload(), { auth: { uid: verifierUid } }, {
        db: mockDb,
        FieldValue: mockFieldValue,
        now: NOW_BASE,
      }),
      (err) => err.code === 'failed-precondition' && /only supported for hifz/.test(err.message)
    );
  });

  it('rejects an unassigned verifier with no writes', async () => {
    const mockDb = createMockDb(seed());

    await assert.rejects(
      () => handleCompetitionCommand(payload(), { auth: { uid: 'intruder' } }, {
        db: mockDb,
        FieldValue: mockFieldValue,
        now: NOW_BASE,
      }),
      (err) => err.code === 'permission-denied' && /not authorized as the session verifier/.test(err.message)
    );

    assert.equal(mockDb._committedWrites, 0);
    assert.equal(mockDb._store.get(`competitions/${compId}/sessions/${sessId}`).status, 'active');
  });

  it('rejects the student verifying their own session', async () => {
    const mockDb = createMockDb(
      seed({ [`competitions/${compId}/sessions/${sessId}`]: { ...baseSession, verifierId: studentUid } })
    );

    await assert.rejects(
      () => handleCompetitionCommand(payload(), { auth: { uid: studentUid } }, {
        db: mockDb,
        FieldValue: mockFieldValue,
        now: NOW_BASE,
      }),
      (err) => err.code === 'permission-denied' && /cannot verify own session/.test(err.message)
    );
    assert.equal(mockDb._committedWrites, 0);
  });

  it('rejects a studentId mismatch with no writes', async () => {
    const mockDb = createMockDb(seed());

    await assert.rejects(
      () => handleCompetitionCommand(payload({ studentId: 'someone-else' }), {
        auth: { uid: verifierUid },
      }, { db: mockDb, FieldValue: mockFieldValue, now: NOW_BASE }),
      (err) => err.code === 'permission-denied'
    );
    assert.equal(mockDb._committedWrites, 0);
  });

  it('rejects a non-participant student for the current cycle', async () => {
    const mockDb = createMockDb(
      seed({ [`competitions/${compId}`]: { ...baseComp, participants: ['other-student'] } })
    );

    await assert.rejects(
      () => handleCompetitionCommand(payload(), { auth: { uid: verifierUid } }, {
        db: mockDb,
        FieldValue: mockFieldValue,
        now: NOW_BASE,
      }),
      (err) => err.code === 'permission-denied' && /not an active participant/.test(err.message)
    );
    assert.equal(mockDb._committedWrites, 0);
  });

  it('allows the assigned verifier after unlink because authority is the stored verifierId', async () => {
    const mockDb = createMockDb(
      seed({ [`competitions/${compId}`]: { ...baseComp, assistants: ['other-assistant'] } })
    );

    const res = await handleCompetitionCommand(payload({ pageScores: { '1': 92.0 } }), {
      auth: { uid: verifierUid },
    }, { db: mockDb, FieldValue: mockFieldValue, now: NOW_BASE });

    assert.equal(res.success, true);
    assert.equal(res.accreditedCount, 1);
    assert.equal(mockDb._store.get(`competitions/${compId}/sessions/${sessId}`).status, 'completed');
  });

  it('credits only the selected page out of five requested and records repeat pages', async () => {
    const mockDb = createMockDb(
      seed({
        [`competitions/${compId}/sessions/${sessId}`]: {
          ...baseSession,
          requiredPages: [1, 2, 3, 4, 5],
          startPage: 1,
          endPage: 5,
        },
      })
    );

    const res = await handleCompetitionCommand(payload({
      completedPages: [1],
      recitedPages: [1, 2, 3, 4, 5],
      pageScores: { '1': 95.0 },
      recitedCount: 5,
    }), { auth: { uid: verifierUid } }, {
      db: mockDb,
      FieldValue: mockFieldValue,
      now: NOW_BASE,
    });

    assert.equal(res.success, true);
    assert.deepEqual(res.completedPages, [1]);
    assert.deepEqual(res.repeatPages, [2, 3, 4, 5]);

    const session = mockDb._store.get(`competitions/${compId}/sessions/${sessId}`);
    assert.deepEqual(session.completedPages, [1]);
    assert.deepEqual(session.recitedPages, [1, 2, 3, 4, 5]);
    assert.equal(session.recitedCount, 5);

    const progress = mockDb._store.get(`competitions/${compId}/progress/${studentUid}`);
    assert.deepEqual(progress.completedPages, [1]);
    assert.deepEqual(progress.pendingRecitationPages, [2, 3, 4, 5]);
  });

  it('rejects a selected page outside the recited set and rolls back', async () => {
    const mockDb = createMockDb(seed());

    await assert.rejects(
      () => handleCompetitionCommand(payload({ completedPages: [2], recitedPages: [1] }), {
        auth: { uid: verifierUid },
      }, { db: mockDb, FieldValue: mockFieldValue, now: NOW_BASE }),
      (err) => err.code === 'invalid-argument' && /was not recited/.test(err.message)
    );
    assert.equal(mockDb._committedWrites, 0);
  });

  it('rejects a failing grade (<70) and commits zero writes', async () => {
    const mockDb = createMockDb(seed());

    await assert.rejects(
      () => handleCompetitionCommand(payload({
        completedPages: [1, 2],
        recitedPages: [1, 2],
        pageScores: { '1': 90.0, '2': 65.0 },
      }), { auth: { uid: verifierUid } }, {
        db: mockDb,
        FieldValue: mockFieldValue,
        now: NOW_BASE,
      }),
      (err) => err.code === 'invalid-argument' && /does not meet passing criteria/.test(err.message)
    );
    assert.equal(mockDb._committedWrites, 0);
  });

  it('preserves progress and grades on a zero-approved session', async () => {
    const mockDb = createMockDb(seed({
      [`competitions/${compId}/progress/${studentUid}`]: {
        cycleId: 'cycle-1',
        completedPages: [1, 2],
        pendingRecitationPages: [],
        progressPercent: 10.0,
        rankScore: 9.5,
        pageScores: { '1': 95.0, '2': 95.0 },
        rankTieAt: 987654321,
        qualitySessionCount: 3,
      },
    }));

    const res = await handleCompetitionCommand(payload({
      completedPages: [],
      recitedPages: [3, 4],
      pageScores: {},
    }), { auth: { uid: verifierUid } }, {
      db: mockDb,
      FieldValue: mockFieldValue,
      now: NOW_BASE,
    });

    assert.equal(res.success, true);
    assert.deepEqual(res.repeatPages, [3, 4]);

    const progress = mockDb._store.get(`competitions/${compId}/progress/${studentUid}`);
    assert.deepEqual(progress.completedPages, [1, 2]);
    assert.deepEqual(progress.pendingRecitationPages, [3, 4]);
    assert.equal(progress.rankTieAt, 987654321);
    assert.equal(progress.qualitySessionCount, 3);
    assert.deepEqual(progress.pageScores, { '1': 95.0, '2': 95.0 });
  });

  it('completes when the mistakes payload is unchanged from the stored session', async () => {
    const mistakes = { list: [{ severity: 0, pageNumber: 1 }] };
    const mockDb = createMockDb(seed({
      [`competitions/${compId}/sessions/${sessId}`]: { ...baseSession, mistakes },
    }));

    const res = await handleCompetitionCommand(payload({ mistakes }), {
      auth: { uid: verifierUid },
    }, { db: mockDb, FieldValue: mockFieldValue, now: NOW_BASE });

    assert.equal(res.success, true);
    const session = mockDb._store.get(`competitions/${compId}/sessions/${sessId}`);
    assert.equal(session.status, 'completed');
    assert.deepEqual(session.mistakes, mistakes);
  });

  it('is idempotent: a duplicate retry does not double-credit', async () => {
    const mockDb = createMockDb(seed());
    const ctx = { db: mockDb, FieldValue: mockFieldValue, now: NOW_BASE };

    const first = await handleCompetitionCommand(payload(), { auth: { uid: verifierUid } }, ctx);
    const second = await handleCompetitionCommand(payload(), { auth: { uid: verifierUid } }, ctx);

    assert.equal(first.success, true);
    assert.equal(second.success, true);
    assert.equal(second.idempotent, true);

    const progress = mockDb._store.get(`competitions/${compId}/progress/${studentUid}`);
    assert.deepEqual(progress.completedPages, [1]);
    assert.equal(progress.qualitySessionCount, 1);
  });

  it('stale-cycle completion is audit-only and never touches current progress', async () => {
    const mockDb = createMockDb(seed({
      [`competitions/${compId}`]: {
        ...baseComp,
        cycleId: 'cycle-2',
        participants: ['new-cycle-member'],
      },
      [`competitions/${compId}/sessions/${sessId}`]: { ...baseSession, cycleId: 'cycle-1' },
      [`competitions/${compId}/progress/${studentUid}`]: {
        cycleId: 'cycle-2',
        completedPages: [10],
      },
    }));

    const res = await handleCompetitionCommand(payload(), { auth: { uid: verifierUid } }, {
      db: mockDb,
      FieldValue: mockFieldValue,
      now: NOW_BASE,
    });

    assert.equal(res.staleCycle, true);
    assert.equal(res.updatedProgress, false);

    const progress = mockDb._store.get(`competitions/${compId}/progress/${studentUid}`);
    assert.deepEqual(progress.completedPages, [10]);

    const session = mockDb._store.get(`competitions/${compId}/sessions/${sessId}`);
    assert.equal(session.status, 'completed');
    assert.equal(session.staleCycle, true);
  });
});
