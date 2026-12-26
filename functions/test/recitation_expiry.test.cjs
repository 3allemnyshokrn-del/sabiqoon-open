const assert = require('node:assert/strict');
const test = require('node:test');

const {
  shouldCancelStaleOpenRequest,
  expireRecitationAcceptance,
  cancelExpiredOpenRequest,
  drainQuery,
  runExpirySweep,
} = require('../recitation_expiry');

const DAY_MILLIS = 24 * 60 * 60 * 1000;
const nowMillis = 2 * DAY_MILLIS;

test('scheduled request uses scheduledAt even when createdAt is older than one day', () => {
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: nowMillis - 3 * DAY_MILLIS,
    scheduledAt: nowMillis - 60 * 60 * 1000,
  }, nowMillis), false);
});

test('scheduled request is cancelled only after scheduledAt is more than one day old', () => {
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: nowMillis - 3 * DAY_MILLIS,
    scheduledAt: nowMillis - DAY_MILLIS - 1,
  }, nowMillis), true);
  assert.equal(shouldCancelStaleOpenRequest({
    scheduledAt: nowMillis - DAY_MILLIS,
  }, nowMillis), false);
});

test('unscheduled request uses createdAt for expiry', () => {
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: nowMillis - DAY_MILLIS - 1,
  }, nowMillis), true);
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: nowMillis - 60 * 60 * 1000,
  }, nowMillis), false);
});

test('timestamp conversion supports toMillis, toDate, and numeric values', () => {
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: { toMillis: () => nowMillis - DAY_MILLIS - 1 },
  }, nowMillis), true);
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: { toDate: () => new Date(nowMillis - DAY_MILLIS - 1) },
  }, nowMillis), true);
});

test('invalid scheduledAt or createdAt fails closed', () => {
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: nowMillis - 3 * DAY_MILLIS,
    scheduledAt: { toMillis: () => NaN },
  }, nowMillis), false);
  assert.equal(shouldCancelStaleOpenRequest({
    createdAt: { toDate: () => { throw new Error('invalid timestamp'); } },
  }, nowMillis), false);
  assert.equal(shouldCancelStaleOpenRequest({ createdAt: Infinity }, nowMillis), false);
});

function expiryFixture(request, studentRecord = { nonComplianceCount: 1 }) {
  const records = new Map([['recitationRequests/fixture', request]]);
  if (studentRecord) records.set(`users/${request.studentUid}`, studentRecord);
  const db = {
    collection(name) { return { doc: (id) => ({ path: `${name}/${id}`, id }) }; },
    async runTransaction(work) {
      const writes = [];
      const result = await work({
        async get(ref) {
          assert.equal(writes.length, 0);
          return { ref, exists: records.has(ref.path), data: () => records.get(ref.path) };
        },
        create(ref, data) {
          assert.equal(records.has(ref.path), false);
          writes.push(() => records.set(ref.path, data));
        },
        update(ref, data) {
          writes.push(() => records.set(ref.path, { ...records.get(ref.path), ...data }));
        },
      });
      for (const commit of writes) commit();
      return result;
    },
  };
  const ref = db.collection('recitationRequests').doc('fixture');
  const deps = { fromMillis: (value) => value, serverTimestamp: () => nowMillis };
  const notices = () => [...records].filter(([key]) => key.startsWith('notifications/')).map(([, data]) => data);
  return { db, ref, records, deps, notices };
}

test('expiry promotes a queued assistant and persists one warning and one waiting notice', async () => {
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student',
    pendingAcceptance: { assistantUid: 'assistant', expiresAt: nowMillis - 1 },
    queuedAcceptances: [{ assistantUid: 'next' }],
  }, { nonComplianceCount: 1, assistants: ['next'] });
  assert.equal((await expireRecitationAcceptance(db, ref, nowMillis, deps)).length, 2);
  assert.deepEqual(await expireRecitationAcceptance(db, ref, nowMillis, deps), []);
  assert.equal(records.get('users/student').nonComplianceCount, 2);
  assert.deepEqual(records.get(ref.path).pendingAcceptance,
    { assistantUid: 'next', expiresAt: nowMillis + 5 * 60 * 1000 });
  assert.deepEqual(notices().map((notice) => notice.recipientUid), ['student', 'assistant']);
  assert.ok(notices().every((notice) => notice.type === 'system' && notice.status === 'unread' && !notice.referenceId));
});

for (const offset of [-1, 0, 1]) {
  test(`dead request: deadline minus acceptance expiry = ${offset} ms`, async () => {
    const expiresAt = nowMillis - 100;
    const deadline = expiresAt + offset;
    const byAge = offset > 0;
    const { db, ref, records, deps, notices } = expiryFixture({
      status: 'open', studentUid: 'student', createdAt: 0,
      scheduledAt: (byAge ? deadline : nowMillis) - DAY_MILLIS,
      availableUntil: byAge ? nowMillis - 1 : deadline,
      pendingAcceptance: { assistantUid: 'old', expiresAt },
      queuedAcceptances: [{ assistantUid: 'next' }],
    }, { assistants: ['next'], nonComplianceCount: 1 });
    await expireRecitationAcceptance(db, ref, nowMillis, deps);
    assert.deepEqual(await expireRecitationAcceptance(db, ref, nowMillis, deps), []);
    assert.equal(await cancelExpiredOpenRequest(db, ref, nowMillis, 'availability', deps), null);
    const row = records.get(ref.path);
    assert.equal(row.status, 'cancelled');
    assert.equal(row.pendingAcceptance, null);
    assert.deepEqual(row.queuedAcceptances, []);
    assert.equal(records.get('users/student').nonComplianceCount, offset > 0 ? 2 : 1);
    assert.equal(notices().filter(n => n.title === 'تحذير الإهمال').length, offset > 0 ? 1 : 0);
    assert.equal(notices().filter(n => n.recipientUid === 'old').length, 1);
    const cancelled = notices().filter(n => n.title === 'إلغاء الطلب');
    assert.equal(cancelled.length, 1);
    assert.equal(cancelled[0].recipientUid, 'student');
    assert.match(cancelled[0].body, byAge ? /تم إلغاء/ : /انتهت صلاحية/);
  });
}

test('promotion drops the expired assistant and keeps the first entry per UID', async () => {
  const { db, ref, records, deps } = expiryFixture({
    status: 'open', studentUid: 'student', availableUntil: nowMillis,
    pendingAcceptance: { assistantUid: 'old', expiresAt: nowMillis - 1 },
    queuedAcceptances: ['old', 'a', 'a', 'b', 'old', 'b'].map((assistantUid, i) => ({ assistantUid, i })),
  }, { assistants: ['old', 'a', 'b'] });
  await expireRecitationAcceptance(db, ref, nowMillis, deps);
  const row = records.get(ref.path);
  assert.equal(row.pendingAcceptance.i, 1);
  assert.deepEqual(row.queuedAcceptances, [{ assistantUid: 'b', i: 3 }]);
});

test('an entirely ineligible queue leaves the ordinary request open for future acceptance', async () => {
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student',
    pendingAcceptance: { assistantUid: 'assistant', expiresAt: nowMillis - 1 },
    queuedAcceptances: [{ assistantUid: 'not/a/uid' }, { assistantUid: 'student' }],
  });
  assert.equal((await expireRecitationAcceptance(db, ref, nowMillis, deps)).length, 2);
  assert.equal(records.get(ref.path).status, 'open');
  assert.equal(records.get(ref.path).pendingAcceptance, null);
  assert.deepEqual(records.get(ref.path).queuedAcceptances, []);
  assert.deepEqual(notices().map(({ recipientUid }) => recipientUid), ['student', 'assistant']);
});

test('bounded scans preserve the unchecked tail and persist warnings once on promotion', async () => {
  const skipped = Array.from({ length: 50 }, (_, index) => ({ assistantUid: `invalid/${index}` }));
  const tail = [{ assistantUid: 'next' }];
  const pending = { assistantUid: 'assistant', expiresAt: nowMillis - 1 };
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student', pendingAcceptance: pending,
    queuedAcceptances: [...skipped, ...tail],
  }, { nonComplianceCount: 1, assistants: ['next'] });

  assert.deepEqual(await expireRecitationAcceptance(db, ref, nowMillis, deps), []);
  assert.deepEqual(records.get(ref.path).pendingAcceptance, pending);
  assert.deepEqual(records.get(ref.path).queuedAcceptances, tail);
  assert.deepEqual(notices(), []);
  assert.equal((await expireRecitationAcceptance(db, ref, nowMillis, deps)).length, 2);
  assert.deepEqual(await expireRecitationAcceptance(db, ref, nowMillis, deps), []);
  assert.equal(records.get('users/student').nonComplianceCount, 2);
  assert.equal(records.get(ref.path).pendingAcceptance.assistantUid, 'next');
  assert.equal(notices().length, 2);
});

test('overlapping expiry scans persist one cancellation notice', async () => {
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student', createdAt: 0, availableUntil: nowMillis - 1,
  });
  assert.ok(await cancelExpiredOpenRequest(db, ref, nowMillis, 'age', deps));
  assert.equal(await cancelExpiredOpenRequest(db, ref, nowMillis, 'availability', deps), null);
  assert.equal(records.get(ref.path).status, 'cancelled');
  assert.equal(notices().length, 1);
  assert.equal(notices()[0].recipientUid, 'student');
});

test('N-03: an unlinked queue head is skipped and the next linked assistant is promoted', async () => {
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student',
    pendingAcceptance: { assistantUid: 'pending', expiresAt: nowMillis - 1 },
    queuedAcceptances: [{ assistantUid: 'unlinked' }, { assistantUid: 'linked' }],
  }, { nonComplianceCount: 1, assistants: ['linked'] });

  const result = await expireRecitationAcceptance(db, ref, nowMillis, deps);
  assert.deepEqual(result.map((notice) => notice.title), ['تحذير الإهمال', 'انتهاء وقت الانتظار']);
  assert.deepEqual(records.get(ref.path).pendingAcceptance,
    { assistantUid: 'linked', expiresAt: nowMillis + 5 * 60 * 1000 });
  assert.deepEqual(records.get(ref.path).queuedAcceptances, []);
  assert.deepEqual(notices().map((notice) => notice.recipientUid), ['student', 'pending']);
});

test('N-03: no linked candidate clears pendingAcceptance and drops the whole queue', async () => {
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student',
    pendingAcceptance: { assistantUid: 'pending', expiresAt: nowMillis - 1 },
    queuedAcceptances: [{ assistantUid: 'other' }, { assistantUid: 'third' }],
  }, { nonComplianceCount: 1, assistants: [] });

  assert.equal((await expireRecitationAcceptance(db, ref, nowMillis, deps)).length, 2);
  assert.equal(records.get(ref.path).pendingAcceptance, null);
  assert.deepEqual(records.get(ref.path).queuedAcceptances, []);
  assert.deepEqual(notices().map((notice) => notice.recipientUid), ['student', 'pending']);
});

test('N-03: a missing student document promotes nobody and applies no penalty', async () => {
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student',
    pendingAcceptance: { assistantUid: 'pending', expiresAt: nowMillis - 1 },
    queuedAcceptances: [{ assistantUid: 'candidate' }],
  }, false);

  const result = await expireRecitationAcceptance(db, ref, nowMillis, deps);
  assert.deepEqual(result.map((notice) => notice.recipientUid), ['pending']);
  assert.equal(records.get(ref.path).pendingAcceptance, null);
  assert.deepEqual(records.get(ref.path).queuedAcceptances, []);
  assert.equal(records.has('users/student'), false);
  assert.deepEqual(notices().map((notice) => notice.recipientUid), ['pending']);
});

test('N-03: the expired pending assistant is notified even when unlinked', async () => {
  const { db, ref, records, deps, notices } = expiryFixture({
    status: 'open', studentUid: 'student',
    pendingAcceptance: { assistantUid: 'unlinked-pending', expiresAt: nowMillis - 1 },
    queuedAcceptances: [],
  }, { nonComplianceCount: 1, assistants: [] });

  const result = await expireRecitationAcceptance(db, ref, nowMillis, deps);
  assert.deepEqual(result.map((notice) => notice.title), ['تحذير الإهمال', 'انتهاء وقت الانتظار']);
  assert.deepEqual(notices().map((notice) => notice.recipientUid), ['student', 'unlinked-pending']);
  assert.equal(records.get('users/student').nonComplianceCount, 2);
});

function pagedQuery(docs, calls) {
  let limitSize = null;
  let after = null;
  const query = {
    limit(n) { calls.push({ method: 'limit', n }); limitSize = n; return query; },
    startAfter(...args) { calls.push({ method: 'startAfter', args }); after = args; return query; },
    async get() {
      let start = 0;
      if (after) start = docs.findIndex((doc) => doc.id === after[0]) + 1;
      return { docs: docs.slice(start, start + (limitSize ?? docs.length)) };
    },
  };
  return query;
}

const pagedDocs = ['r1', 'r2', 'r3', 'r4', 'r5'].map((id) => ({ id }));

test('drainQuery: pages of two process all five docs and report exhausted', async () => {
  const calls = [];
  const handled = [];
  const result = await drainQuery(pagedQuery(pagedDocs, calls), {
    pageSize: 2,
    cursorOf: (doc) => [doc.id],
    handle: async (doc) => { handled.push(doc.id); },
  });
  assert.deepEqual(handled, ['r1', 'r2', 'r3', 'r4', 'r5']);
  assert.deepEqual(result, { processed: 5, exhausted: true, cursor: null });
  assert.deepEqual(calls.filter((call) => call.method === 'limit').map((call) => call.n), [2, 2, 2]);
  assert.deepEqual(calls.filter((call) => call.method === 'startAfter').map((call) => call.args), [['r2'], ['r4']]);
});

test('drainQuery: maxPages stops with a resumable cursor', async () => {
  const result = await drainQuery(pagedQuery(pagedDocs, []), {
    pageSize: 2,
    maxPages: 1,
    cursorOf: (doc) => [doc.id],
    handle: async () => {},
  });
  assert.deepEqual(result, { processed: 2, exhausted: false, cursor: ['r2'] });
});

test('drainQuery: a throwing handle does not stop the other rows', async () => {
  const calls = [];
  const handled = [];
  const errors = [];
  const result = await drainQuery(pagedQuery(pagedDocs, calls), {
    pageSize: 2,
    cursorOf: (doc) => [doc.id],
    handle: async (doc) => {
      handled.push(doc.id);
      if (doc.id === 'r2') throw new Error('bad row');
    },
    logger: { error: (...args) => errors.push(args) },
  });
  assert.deepEqual(handled, ['r1', 'r2', 'r3', 'r4', 'r5']);
  assert.equal(result.processed, 5);
  assert.deepEqual(errors, [['expiry row failed', 'r2', 'bad row']]);
});

test('drainQuery: the deadline is checked per row and stops mid-page', async () => {
  const handled = [];
  let clock = 0;
  const result = await drainQuery(pagedQuery(pagedDocs, []), {
    pageSize: 2,
    deadlineMs: 250,
    nowMs: () => clock,
    cursorOf: (doc) => [doc.id],
    handle: async (doc) => { handled.push(doc.id); clock += 100; },
  });
  assert.deepEqual(handled, ['r1', 'r2', 'r3']);
  assert.deepEqual(result, { processed: 3, exhausted: false, cursor: ['r3'] });
});

test('drainQuery: an already expired deadline starts no query', async () => {
  let queried = false;
  const query = { limit: () => { queried = true; return query; } };
  const result = await drainQuery(query, {
    deadlineMs: 100,
    nowMs: () => 101,
    startAfter: ['kept'],
    cursorOf: (doc) => [doc.id],
    handle: async () => {},
  });
  assert.equal(queried, false);
  assert.deepEqual(result, { processed: 0, exhausted: false, cursor: ['kept'] });
});

function sweepDoc(id, createdAt = 10) {
  const data = { status: 'claimed', createdAt };
  return {
    id,
    ref: { id, path: `recitationRequests/${id}` },
    get: (field) => data[field],
    data: () => data,
  };
}

function sweepDb(docSets, calls) {
  let querySeq = 0;
  const remaining = [...docSets];
  return {
    collection(name) {
      const queryId = (querySeq += 1);
      const docs = name === 'recitationRequests' ? (remaining.shift() || []) : [];
      const record = (method, detail) => calls.push({ queryId, collection: name, method, ...detail });
      const query = {
        where(field, op, value) { record('where', { field, op, value }); return query; },
        orderBy(field) { record('orderBy', { field }); return query; },
        limit(n) { record('limit', { n }); return query; },
        startAfter(...args) { record('startAfter', { args }); return query; },
        async get() {
          const cursors = calls.filter((call) => call.queryId === queryId && call.method === 'startAfter');
          const cursor = cursors[cursors.length - 1];
          let start = 0;
          if (cursor) start = docs.findIndex((doc) => doc.id === cursor.args[cursor.args.length - 1]) + 1;
          const limit = calls.find((call) => call.queryId === queryId && call.method === 'limit');
          return { docs: docs.slice(start, start + (limit ? limit.n : docs.length)) };
        },
        doc(id) { return { id, path: `${name}/${id}` }; },
      };
      return query;
    },
    async runTransaction(work) {
      return work({
        async get(ref) { return { ref, exists: false, data: () => undefined }; },
        update() {},
        create() {},
      });
    },
  };
}

function sweepDeps({ loadedCursor = null, onSave = () => {} } = {}) {
  return {
    fromMillis: (millis) => millis,
    serverTimestamp: () => 0,
    pushNotice: async () => {},
    logger: { error() {} },
    documentIdField: '__name__',
    pageSize: 2,
    maxPages: 2,
    deadlineMs: null,
    nowMs: () => 0,
    cursorStore: {
      load: async () => loadedCursor,
      save: async (cursor) => onSave(cursor),
    },
  };
}

test('runExpirySweep: each query is due-ordered and limited, and a resumable age cursor is saved', async () => {
  const calls = [];
  const saved = [];
  let loads = 0;
  const deps = sweepDeps({
    loadedCursor: { createdAt: 5, docId: 'a0' },
    onSave: (cursor) => saved.push(cursor),
  });
  const originalLoad = deps.cursorStore.load;
  deps.cursorStore.load = async () => { loads += 1; return originalLoad(); };
  const ageDocs = ['a1', 'a2', 'a3', 'a4'].map((id) => sweepDoc(id));

  const result = await runExpirySweep(sweepDb([[], ageDocs, []], calls), { toMillis: () => nowMillis }, deps);
  assert.deepEqual(result, { pending: 0, age: 4, availability: 0 });
  assert.equal(loads, 1);
  assert.deepEqual(saved, [{ createdAt: 10, docId: 'a4' }]);

  const groups = [...new Set(calls.map((call) => call.queryId))]
    .map((id) => calls.filter((call) => call.queryId === id));
  assert.equal(groups.length, 3);
  assert.deepEqual(groups.map((group) => group.filter((call) => call.method === 'orderBy').map((call) => call.field)), [
    ['pendingAcceptance.expiresAt'],
    ['createdAt', '__name__'],
    ['availableUntil'],
  ]);
  for (const [index, field] of ['pendingAcceptance.expiresAt', 'createdAt', 'availableUntil'].entries()) {
    assert.ok(groups[index].some((call) => call.method === 'where' && call.field === field));
    assert.ok(groups[index].some((call) => call.method === 'limit' && call.n === 2));
  }
  assert.deepEqual(groups[1].filter((call) => call.method === 'startAfter').map((call) => call.args),
    [[5, 'a0'], [10, 'a2']]);
});

test('runExpirySweep: an exhausted age drain resets the stored cursor to null', async () => {
  const saved = [];
  const deps = sweepDeps({
    loadedCursor: { createdAt: 5, docId: 'a0' },
    onSave: (cursor) => saved.push(cursor),
  });
  const ageDocs = ['a1', 'a2', 'a3'].map((id) => sweepDoc(id));
  const calls = [];

  const result = await runExpirySweep(sweepDb([[], ageDocs, []], calls), { toMillis: () => nowMillis }, deps);
  assert.deepEqual(result, { pending: 0, age: 3, availability: 0 });
  assert.deepEqual(saved, [null]);
});

test('runExpirySweep: a stored cursor returning no docs resets to null and resumes from the start', async () => {
  const saved = [];
  const calls = [];
  const deps = sweepDeps({
    loadedCursor: { createdAt: 5, docId: 'a0' },
    onSave: (cursor) => saved.push(cursor),
  });

  const result = await runExpirySweep(sweepDb([[], [], []], calls), { toMillis: () => nowMillis }, deps);
  assert.deepEqual(result, { pending: 0, age: 0, availability: 0 });
  assert.deepEqual(saved, [null]);
  const ageQueryId = [...new Set(calls.map((call) => call.queryId))][1];
  assert.deepEqual(calls.filter((call) => call.queryId === ageQueryId && call.method === 'startAfter')
    .map((call) => call.args), [[5, 'a0']]);
});

test('runExpirySweep: a pending backlog cannot use the whole budget; age and availability still run', async () => {
  let clock = 0;
  const deps = sweepDeps();
  deps.pageSize = 200;
  deps.maxPages = 5;
  deps.deadlineMs = 300;
  deps.nowMs = () => clock;
  deps.pushNotice = async () => { clock += 10; };
  const calls = [];
  // Every pending row costs 10 ms; 100 rows would take 1000 ms alone.
  const pendingDocs = Array.from({ length: 100 }, (_, i) => sweepDoc(`p${i}`));
  const db = sweepDb([pendingDocs, [sweepDoc('a1')], [sweepDoc('v1')]], calls);
  const originalTx = db.runTransaction;
  db.runTransaction = async (work) => { clock += 10; return originalTx(work); };

  const result = await runExpirySweep(db, { toMillis: () => nowMillis }, deps);
  assert.ok(result.pending > 0 && result.pending < 100, `pending ${result.pending}`);
  assert.equal(result.age, 1);
  assert.equal(result.availability, 1);
});

test('runExpirySweep: a failed cursor write or query does not skip availability cleanup', async () => {
  const errors = [];
  const deps = sweepDeps({ onSave: () => { throw new Error('write failed'); } });
  deps.logger = { error: (...args) => errors.push(args) };
  const calls = [];
  const db = sweepDb([[], [sweepDoc('a1'), sweepDoc('a2')], [sweepDoc('v1')]], calls);
  const result = await runExpirySweep(db, { toMillis: () => nowMillis }, deps);
  assert.equal(result.availability, 1);
  assert.ok(errors.some((args) => args[0] === 'expiry cursor save failed'));
});
