const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const {
  handleReactivateCompetition,
  handleResetCompetitionCycleProgress,
} = require('../competition_cycle_commands');
const DELETE = Symbol('delete');

function makeDb(initial = {}) {
  const documents = new Map(Object.entries(initial));
  const ref = (path) => ({
    path,
    id: path.split('/').at(-1),
    collection(name) { return collection(`${path}/${name}`); },
    async get() { return snapshot(path); },
  });
  const snapshot = (path) => {
    const value = documents.get(path);
    return {
      exists: value !== undefined,
      id: path.split('/').at(-1),
      data: () => value,
    };
  };
  const collection = (path) => ({
    path,
    count() { return query(path).count(); },
    doc(id) { return ref(`${path}/${id}`); },
    where(field, operator, value) { return query(path).where(field, operator, value); },
  });
  const query = (path, filters = [], orders = [], max = 1000) => ({
    where(field, operator, value) {
      return query(path, [...filters, [field, operator, value]], orders, max);
    },
    orderBy(field, direction = 'asc') {
      return query(path, filters, [...orders, [field, direction]], max);
    },
    limit(size) { return query(path, filters, orders, size); },
    count() {
      return { get: async () => {
        const { docs } = await this.get();
        return { data: () => ({ count: docs.length }) };
      } };
    },
    async get() {
      const prefix = `${path}/`;
      let entries = [...documents.entries()].filter(([key]) =>
        key.startsWith(prefix) && !key.slice(prefix.length).includes('/'));
      entries = entries.filter(([, data]) => filters.every(([field, operator, value]) => {
        if (operator === '==') return data?.[field] === value;
        if (operator === '>') return data?.[field] > value;
        return true;
      }));
      entries = entries.filter(([, data]) => orders.every(([field]) => data[field] !== undefined));
      entries.sort((a, b) => {
        for (const [field, direction] of orders) {
          const left = a[1]?.[field];
          const right = b[1]?.[field];
          if (left === right) continue;
          const comparison = left > right ? 1 : -1;
          return direction === 'desc' ? -comparison : comparison;
        }
        return a[0].localeCompare(b[0]);
      });
      const docs = entries.slice(0, max).map(([path, data]) => ({
        id: path.split('/').at(-1),
        ref: ref(path),
        data: () => data,
      }));
      return { docs, empty: docs.length === 0 };
    },
  });
  const apply = (write) => {
    const existing = documents.get(write.ref.path);
    if (write.type === 'update' && !existing) throw new Error('missing update target');
    if (write.type === 'delete') {
      documents.delete(write.ref.path);
      return;
    }
    const value = write.merge ? { ...(existing || {}), ...write.data } : { ...write.data };
    for (const [key, item] of Object.entries(value)) {
      if (item === DELETE) delete value[key];
    }
    documents.set(write.ref.path, value);
  };
  return {
    collection,
    documents,
    async runTransaction(callback) {
      const writes = [];
      const transaction = {
        async get(target) {
          if (typeof target.get === 'function' && !target.path?.includes('/')) return target.get();
          if (target && typeof target.get === 'function' && target.path?.includes('/progress')) return target.get();
          if (target && typeof target.get === 'function' && target.path?.endsWith('/progress')) return target.get();
          if (target && typeof target.get === 'function' && target._isQuery) return target.get();
          if (target && typeof target.get === 'function' && !target.id && !target.path) return target.get();
          if (target && typeof target.get === 'function' && target.path && target.id) return snapshot(target.path);
          if (target && typeof target.get === 'function' && target.path) return target.get();
          return snapshot(target.path);
        },
        set(target, data, options = {}) {
          writes.push({ type: 'set', ref: target, data, merge: options.merge === true });
        },
        update(target, data) { writes.push({ type: 'update', ref: target, data, merge: true }); },
        delete(target) { writes.push({ type: 'delete', ref: target }); },
      };
      const result = await callback(transaction);
      for (const write of writes) apply(write);
      return result;
    },
  };
}

function dependencies(db, now) {
  return {
    db,
    now,
    graceMs: 0,
    timestampFromMillis: (value) => new Date(value),
    serverTimestamp: () => new Date(now),
    FieldValue: { delete: () => DELETE, serverTimestamp: () => new Date(now) },
  };
}

describe('bounded competition cycle commands', () => {
  const now = Date.parse('2026-11-26T12:00:00Z');
  const requestId = '0123456789abcdef0123456789abcdef';

  it('allows the verified admin to reactivate and preserves the owner and roster', async () => {
    const db = makeDb({
      'users/admin': { role: 'admin' },
      'competitions/private': {
        creatorId: 'owner', creatorRole: 'assistant', isGlobal: false,
        type: 'hifz', status: 'completed', isRewarded: true,
        startDate: new Date(now - 20 * 86400000), endDate: new Date(now - 5 * 3600000),
        durationDays: 7, cycleId: 'old-cycle', cycleNumber: 2,
        participants: ['owner', 'student'], participantsCount: 2, autoExtend: true,
      },
      'competitions/private/progress/student': {
        cycleId: 'old-cycle', rankScore: 30, completedCount: 3,
        rankTieAt: new Date(now - 1000), completedPages: [1, 2, 3],
      },
    });
    const result = await handleReactivateCompetition(
      { competitionId: 'private', requestId },
      { auth: { uid: 'admin', token: { admin: true } } },
      dependencies(db, now),
    );
    const competition = db.documents.get('competitions/private');
    assert.equal(result.success, true);
    assert.equal(competition.creatorId, 'owner');
    assert.deepEqual(competition.participants, ['owner', 'student']);
    assert.equal(competition.participantsCount, 2);
    assert.equal(competition.status, 'active');
    assert.equal(competition.isRewarded, false);
    assert.equal(competition.autoExtend, false);
    assert.equal(competition.cycleNumber, 3);
    assert.equal(competition.cycleId, result.cycleId);
    assert.equal(db.documents.get(`competitions/private/history/${requestId}`).winners[0].uid, 'student');
  });

  it('rejects a claimed admin whose protected profile role is not admin', async () => {
    const db = makeDb({
      'users/admin': { role: 'student' },
      'competitions/private': {
        creatorId: 'owner', isGlobal: false, type: 'hifz', status: 'completed',
        endDate: new Date(now - 86400000), startDate: new Date(now - 8 * 86400000),
        durationDays: 7, participants: ['owner'],
      },
    });
    await assert.rejects(
      handleReactivateCompetition(
        { competitionId: 'private', requestId },
        { auth: { uid: 'admin', token: { admin: true } } },
        dependencies(db, now),
      ),
      { code: 'permission-denied' },
    );
  });

  it('allows the original private competition owner and rejects students/other assistants', async () => {
    const seed = {
      'competitions/private': {
        creatorId: 'owner', creatorRole: 'assistant', isGlobal: false, type: 'recitation',
        status: 'completed', startDate: new Date(now - 10 * 86400000),
        endDate: new Date(now - 86400000), durationDays: 7, participants: ['owner', 'student'],
      },
    };
    const ownerDb = makeDb(seed);
    const result = await handleReactivateCompetition(
      { competitionId: 'private', requestId },
      { auth: { uid: 'owner', token: {} } },
      dependencies(ownerDb, now),
    );
    assert.equal(result.success, true);

    for (const actor of ['student', 'other-assistant']) {
      const db = makeDb(seed);
      await assert.rejects(
        handleReactivateCompetition(
          { competitionId: 'private', requestId },
          { auth: { uid: actor, token: {} } },
          dependencies(db, now),
        ),
        { code: 'permission-denied' },
      );
    }
  });

  it('is idempotent for a repeated request and refuses Friday/Tadabbur reactivation', async () => {
    const db = makeDb({
      'competitions/private': {
        creatorId: 'owner', isGlobal: false, type: 'hifz', status: 'completed',
        startDate: new Date(now - 8 * 86400000), endDate: new Date(now - 86400000),
        durationDays: 7, participants: ['owner'],
      },
    });
    const call = () => handleReactivateCompetition(
      { competitionId: 'private', requestId },
      { auth: { uid: 'owner', token: {} } }, dependencies(db, now),
    );
    await call();
    assert.equal((await call()).idempotent, true);

    for (const extra of [
      { recurrenceType: 'weekly_friday' },
      { type: 'tadabbur' },
    ]) {
      const blocked = makeDb({ 'competitions/private': {
        creatorId: 'owner', isGlobal: false, type: 'hifz', status: 'completed',
        startDate: new Date(now - 8 * 86400000), endDate: new Date(now - 86400000),
        durationDays: 7, participants: ['owner'], ...extra,
      } });
      await assert.rejects(
        handleReactivateCompetition(
          { competitionId: 'private', requestId },
          { auth: { uid: 'owner', token: {} } }, dependencies(blocked, now),
        ),
        { code: 'failed-precondition' },
      );
    }
  });

  it('archives stale self-reading progress once and resets only the authenticated participant', async () => {
    const db = makeDb({
      'competitions/friday': {
        type: 'recitation', status: 'active', cycleId: 'cycle-new',
        startDate: new Date(now - 1000), endDate: new Date(now + 86400000),
        participants: ['student'], isGlobal: false, creatorId: 'owner',
      },
      'competitions/friday/progress/student': {
        studentId: 'student', cycleId: 'cycle-old', completedPages: [293],
        progressPercent: 10, rankScore: 10, completedCount: 1,
      },
      'competitions/friday/cycles/cycle-old': {
        cycleId: 'cycle-old', endDate: new Date(now - 86400000),
      },
    });
    const call = () => handleResetCompetitionCycleProgress(
      { competitionId: 'friday', expectedCycleId: 'cycle-new' },
      { auth: { uid: 'student', token: {} } }, dependencies(db, now),
    );
    db.documents.set('accountDeletionFences/student', {});
    await assert.rejects(call(), { code: 'failed-precondition' });
    assert.equal(db.documents.has('competitions/friday/cycles/cycle-old/progress/student'), false);
    assert.equal(db.documents.get('competitions/friday/progress/student').cycleId, 'cycle-old');
    db.documents.delete('accountDeletionFences/student');
    assert.equal((await call()).reset, true);
    assert.equal((await call()).alreadyCurrent, true);
    assert.deepEqual(db.documents.get('competitions/friday/progress/student').completedPages, []);
    assert.equal(
      db.documents.get('competitions/friday/cycles/cycle-old/progress/student').completedPages[0],
      293,
    );
    const locators = [...db.documents.entries()].filter(([key]) =>
      key.startsWith('accountDeletionLocators/student/entries/')).map(([, value]) => value);
    assert.deepEqual(locators, [
      { type: 'competition-archived-progress', competitionId: 'friday', cycleId: 'cycle-old' },
      { type: 'competition-progress', competitionId: 'friday' },
    ]);
  });
});
