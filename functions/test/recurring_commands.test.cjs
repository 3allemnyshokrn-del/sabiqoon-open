const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const {
  handleRenewRecurringRequest,
  handleRecurringSessionCompletion,
  performRecurringRenewal,
  waitForDocument,
} = require('../recurring_commands');

const WEEK = 7 * 24 * 60 * 60 * 1000;
const DAY = 24 * 60 * 60 * 1000;
const DEFAULT_NOW = Date.parse('2026-11-21T00:00:00Z');

function makeDb(initial) {
  const documents = new Map(Object.entries(initial));
  const db = {
    directGets: 0,
    directWrites: 0,
    writes: [],
    collection(name) {
      return { doc(id) {
        const path = `${name}/${id}`;
        return {
          path,
          id,
          async get() {
            db.directGets += 1;
            const value = documents.get(path);
            return { exists: value !== undefined, data: () => value };
          },
          set() { db.directWrites += 1; },
          update() { db.directWrites += 1; },
          delete() { db.directWrites += 1; },
        };
      } };
    },
    async runTransaction(callback) {
      const writes = [];
      db.writes = writes;
      const transaction = {
        async get(ref) {
          const value = documents.get(ref.path);
          return { exists: value !== undefined, data: () => value };
        },
        create(ref, data) { writes.push({ ref, data }); },
        set(ref, data) { writes.push({ ref, data }); },
        update(ref, data) { writes.push({ ref, data }); },
      };
      const result = await callback(transaction);
      for (const write of writes) {
        if (documents.has(write.ref.path)) throw new Error('already exists');
        documents.set(write.ref.path, write.data);
      }
      return result;
    },
    documents,
  };
  return db;
}

const source = {
  studentUid: 'student', studentName: 'Student', assistantUids: ['assistant'],
  claimedBy: 'assistant', assistantName: 'Assistant', status: 'claimed',
  sessionId: 'session', requestId: 'source', isRecurring: true,
  scheduledAt: new Date('2026-11-20T12:00:00Z'), segments: [{ partId: 1 }],
  sessionType: 'memorization', totalPages: 5, planType: 'memorization',
  planSelectionMode: 'none',
};

function setup(overrides = {}) {
  const db = makeDb({
    'recitationRequests/source': { ...source, ...overrides.request },
    'sessions/session': {
      requestId: 'source', studentUid: 'student', assistantUid: 'assistant',
      status: 'completed', ...overrides.session,
    },
    'users/student': { assistants: ['assistant'], ...overrides.student },
  });
  return { db, deps: {
    db,
    FieldValue: { serverTimestamp: () => ({ serverTimestamp: true }) },
    timestampFromDate: (date) => date,
    nowMillis: () => overrides.nowMillis ?? DEFAULT_NOW,
  } };
}

describe('performRecurringRenewal', () => {
  it('creates the next appointment once and returns the same id on retry', async () => {
    const { db, deps } = setup();
    const first = await performRecurringRenewal('source', deps);
    const second = await performRecurringRenewal('source', deps);
    assert.equal(first.renewed, true);
    assert.equal(first.idempotent, false);
    assert.equal(second.idempotent, true);
    assert.equal(first.requestId, second.requestId);
    const created = db.documents.get(`recitationRequests/${first.requestId}`);
    assert.equal(created.status, 'scheduled_accepted');
    assert.equal(created.claimedBy, 'assistant');
    assert.equal(created.scheduledAt.toISOString(), '2026-11-27T12:00:00.000Z');
    assert.equal(created.needsPlanRefresh, true);
    assert.deepEqual(created.queuedAcceptances, []);
    const studentNotification = db.documents.get(`notifications/${first.requestId}-student`);
    const assistantNotification = db.documents.get(`notifications/${first.requestId}-assistant`);
    assert.equal(studentNotification.recipientUid, 'student');
    assert.equal(assistantNotification.recipientUid, 'assistant');
    assert.equal(studentNotification.referenceId, first.requestId);
    assert.equal(assistantNotification.referenceId, first.requestId);
    assert.equal([...db.documents.keys()].filter((path) =>
      path.startsWith(`notifications/${first.requestId}-`)).length, 2);
  });

  it('moves a past-due request to the next coming same weekday and time', async () => {
    const nowMs = Date.parse('2026-11-20T12:00:00Z');
    const scheduledAt = new Date(nowMs - 20 * DAY);
    const { db, deps } = setup({ nowMillis: nowMs, request: { scheduledAt } });
    const result = await performRecurringRenewal('source', deps);
    const created = db.documents.get(`recitationRequests/${result.requestId}`);
    const expected = scheduledAt.getTime() + 21 * DAY;
    assert.equal(created.scheduledAt.getTime(), expected);
    assert.ok(expected > nowMs);
    assert.equal((expected - scheduledAt.getTime()) % WEEK, 0);
  });

  it('uses the next whole week when the request is not past due', async () => {
    const { db, deps } = setup();
    const result = await performRecurringRenewal('source', deps);
    const created = db.documents.get(`recitationRequests/${result.requestId}`);
    assert.equal(created.scheduledAt.getTime(), source.scheduledAt.getTime() + WEEK);
    assert.ok(created.scheduledAt.getTime() > DEFAULT_NOW);
  });

  it('accepts an existing renewal two weeks later as idempotent', async () => {
    const { db, deps } = setup();
    const first = await performRecurringRenewal('source', deps);
    const path = `recitationRequests/${first.requestId}`;
    const existing = db.documents.get(path);
    const twoWeeksLater = new Date(existing.scheduledAt.getTime() + 2 * WEEK);
    db.documents.set(path, { ...existing, scheduledAt: twoWeeksLater });
    const retry = await performRecurringRenewal('source', deps);
    assert.equal(retry.idempotent, true);
    assert.equal(db.documents.get(path).scheduledAt.getTime(), twoWeeksLater.getTime());
  });

  it('rejects an existing renewal with a non-week offset', async () => {
    const { db, deps } = setup();
    const first = await performRecurringRenewal('source', deps);
    const path = `recitationRequests/${first.requestId}`;
    const existing = db.documents.get(path);
    db.documents.set(path, {
      ...existing,
      scheduledAt: new Date(existing.scheduledAt.getTime() + 10 * DAY),
    });
    await assert.rejects(performRecurringRenewal('source', deps), {
      code: 'already-exists',
    });
  });

  it('rejects renewal after the helper relationship is removed', async () => {
    const { deps } = setup({ student: { assistants: [] } });
    await assert.rejects(performRecurringRenewal('source', deps), {
      code: 'failed-precondition',
    });
  });

  it('rejects a session that has not completed', async () => {
    const { deps } = setup({ session: { status: 'active' } });
    await assert.rejects(performRecurringRenewal('source', deps), {
      code: 'failed-precondition',
    });
  });

  it('returns renewed:false for a missing source request so the trigger does not retry', async () => {
    const { deps } = setup();
    const result = await performRecurringRenewal('missing', deps);
    assert.deepEqual(result, { success: true, renewed: false, reason: 'not-found' });
  });
});

describe('handleRecurringSessionCompletion', () => {
  it('recovers the weekly appointment without a pre-read of the request', async () => {
    const { db, deps } = setup();
    const result = await handleRecurringSessionCompletion(
      db.documents.get('sessions/session'),
      deps,
    );
    assert.equal(result.renewed, true);
    assert.equal(db.directGets, 0);
    assert.equal(db.documents.get(`recitationRequests/${result.requestId}`).claimedBy, 'assistant');
  });

  it('returns renewed:false for a session that is not completed', async () => {
    const { deps } = setup();
    const result = await handleRecurringSessionCompletion(
      { status: 'active', requestId: 'source' },
      deps,
    );
    assert.deepEqual(result, { success: true, renewed: false, reason: 'not-recurring' });
  });

  it('repairs a missing inbox entry on a completion retry', async () => {
    const { db, deps } = setup();
    const complete = () => handleRecurringSessionCompletion(
      db.documents.get('sessions/session'),
      deps,
    );
    const first = await complete();
    assert.equal(first.renewed, true);
    const notification = `notifications/${first.requestId}-assistant`;
    db.documents.delete(notification);
    assert.deepEqual(await complete(), { ...first, idempotent: true });
    assert.equal(db.documents.get(notification).recipientUid, 'assistant');
  });
});

describe('renewRecurringRecitation callable', () => {
  function callableDeps(deps, snapshot) {
    const calls = [];
    return {
      deps: {
        ...deps,
        waitForDocument: async (ref, timeoutMs) => {
          calls.push({ path: ref.path, timeoutMs });
          return snapshot;
        },
      },
      calls,
    };
  }

  it('rejects an unauthenticated caller', async () => {
    const { deps } = setup();
    await assert.rejects(
      handleRenewRecurringRequest({ requestId: 'source' }, {}, deps),
      { code: 'unauthenticated' },
    );
  });

  it('rejects an invalid request id', async () => {
    const { deps } = setup();
    await assert.rejects(
      handleRenewRecurringRequest({ requestId: 'bad/id' }, { auth: { uid: 'student' } }, deps),
      { code: 'invalid-argument' },
    );
  });

  it('rejects a caller who is not a party', async () => {
    const { deps } = setup();
    await assert.rejects(
      handleRenewRecurringRequest({ requestId: 'source' }, { auth: { uid: 'outsider' } }, deps),
      { code: 'permission-denied' },
    );
  });

  it('rejects a missing source request', async () => {
    const { deps } = setup();
    await assert.rejects(
      handleRenewRecurringRequest({ requestId: 'missing' }, { auth: { uid: 'student' } }, deps),
      { code: 'not-found' },
    );
  });

  it('returns renewed:false for a non-recurring request', async () => {
    const { deps } = setup({ request: { isRecurring: false } });
    const { deps: withStub, calls } = callableDeps(deps, null);
    const result = await handleRenewRecurringRequest(
      { requestId: 'source' },
      { auth: { uid: 'student' } },
      withStub,
    );
    assert.deepEqual(result, { success: true, renewed: false });
    assert.equal(calls.length, 0);
  });

  it('reports an existing renewal and waits for the configured timeout', async () => {
    const { deps } = setup();
    const snapshot = { exists: true, data: () => ({ recurrenceSourceRequestId: 'source' }) };
    const { deps: withStub, calls } = callableDeps(deps, snapshot);
    const result = await handleRenewRecurringRequest(
      { requestId: 'source' },
      { auth: { uid: 'assistant' } },
      { ...withStub, renewalWaitMs: 1234 },
    );
    assert.deepEqual(result, {
      success: true, renewed: true, idempotent: true,
      requestId: 'weekly-' + require('node:crypto')
        .createHash('sha256').update('source').digest('hex').slice(0, 32),
    });
    assert.equal(calls.length, 1);
    assert.equal(calls[0].timeoutMs, 1234);
    assert.ok(calls[0].path.endsWith(result.requestId));
  });

  it('returns pending:true when the renewal wait times out', async () => {
    const { deps } = setup();
    const { deps: withStub } = callableDeps(deps, null);
    const result = await handleRenewRecurringRequest(
      { requestId: 'source' },
      { auth: { uid: 'student' } },
      withStub,
    );
    assert.deepEqual(result, { success: true, renewed: false, pending: true });
  });

  it('performs no writes on a successful status check', async () => {
    const { db, deps } = setup();
    const snapshot = { exists: true, data: () => ({ recurrenceSourceRequestId: 'source' }) };
    const { deps: withStub } = callableDeps(deps, snapshot);
    await handleRenewRecurringRequest(
      { requestId: 'source' },
      { auth: { uid: 'student' } },
      withStub,
    );
    assert.equal(db.directWrites, 0);
    assert.equal(db.writes.length, 0);
    assert.equal(db.directGets, 1);
  });
});

describe('waitForDocument', () => {
  it('resolves on an existing snapshot and unsubscribes exactly once', async () => {
    let unsubscribes = 0;
    const ref = {
      onSnapshot(onNext) {
        setImmediate(() => onNext({ exists: true, data: () => ({ ok: true }) }));
        return () => { unsubscribes += 1; };
      },
    };
    const snap = await waitForDocument(ref, 200);
    assert.equal(snap.exists, true);
    assert.equal(unsubscribes, 1);
  });

  it('unsubscribes once when the callback fires before onSnapshot returns', async () => {
    let unsubscribes = 0;
    const ref = {
      onSnapshot(onNext) {
        onNext({ exists: true });
        return () => { unsubscribes += 1; };
      },
    };
    const snap = await waitForDocument(ref, 200);
    assert.equal(snap.exists, true);
    assert.equal(unsubscribes, 1);
  });

  it('returns null on timeout', async () => {
    let unsubscribes = 0;
    const ref = { onSnapshot() { return () => { unsubscribes += 1; }; } };
    assert.equal(await waitForDocument(ref, 20), null);
    assert.equal(unsubscribes, 1);
  });

  it('returns null on listener error', async () => {
    let unsubscribes = 0;
    const ref = {
      onSnapshot(_onNext, onError) {
        onError(new Error('listener failed'));
        return () => { unsubscribes += 1; };
      },
    };
    assert.equal(await waitForDocument(ref, 200), null);
    assert.equal(unsubscribes, 1);
  });
});
