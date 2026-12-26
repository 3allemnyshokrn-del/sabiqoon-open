const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const {
  createClientIncidentHandler,
  createRecentClientIncidentsHandler,
  createWindowRateLimiter,
  getCallableOptions,
  wrapForFunctionsEmulator,
} = require('../client_incident_reporting');

const fixedDate = new Date('2026-11-27T10:15:30.000Z');
const validPayload = {
  schemaVersion: 1,
  platform: 'web',
  release: '1.0.0+1',
  featureCode: 'mushaf',
  severity: 'error',
  errorType: 'TypeError',
  summary: 'Could not render the requested page.',
  stack: 'TypeError: private message\n    at renderPage (https://sabiqoon.web.app/main.dart.js?secret=value:20:4)',
};

function createLogger() {
  return {
    records: [],
    error(message, fields) {
      this.records.push({ message, fields, level: 'error' });
    },
    warn(message, fields) {
      this.records.push({ message, fields, level: 'warn' });
    },
    info(message, fields) {
      this.records.push({ message, fields, level: 'info' });
    },
    debug(message, fields) {
      this.records.push({ message, fields });
    },
  };
}

function createWriteDb({ fail = false } = {}) {
  const writes = [];
  const db = {
    collection(name) {
      assert.equal(name, 'client_incidents');
      return {
        doc(id) {
          return {
            id: id || 'incident-123',
            async create(record) {
              if (fail) throw new Error('database error contains user@example.com');
              writes.push({ id: id || 'incident-123', record });
            },
          };
        },
      };
    },
  };
  return { db, writes };
}

function makeIncidentHandler(options = {}) {
  const { db, writes } = createWriteDb(options);
  const logger = createLogger();
  const handler = createClientIncidentHandler({
    db,
    logger,
    now: () => fixedDate.getTime(),
    allow: () => true,
    createId: () => 'incident-123',
    serverTimestamp: () => 'SERVER_TIMESTAMP',
    timestampFromMillis: (milliseconds) => new Date(milliseconds),
  });
  return { handler, writes, logger };
}

function createIncidentSnapshot(id, timestampParts, overrides = {}) {
  const createdAt = {
    seconds: timestampParts.seconds,
    nanoseconds: timestampParts.nanoseconds,
    toDate: () => new Date(
      timestampParts.seconds * 1000 + Math.floor(timestampParts.nanoseconds / 1_000_000),
    ),
  };
  return {
    id,
    data: () => ({
      fingerprint: 'a'.repeat(32),
      platform: 'web',
      release: '1.0.0+1',
      featureCode: 'mushaf',
      severity: 'error',
      errorType: 'TypeError',
      sanitizedSummary: 'Page could not be rendered.',
      safeStack: '    at renderPage (main.dart.js:20:4)',
      createdAt,
      uid: 'private-user-id',
      email: 'private@example.com',
      ...overrides,
    }),
  };
}

describe('reportClientIncident', () => {
  it('accepts an unauthenticated but App Check verified app and persists bounded fields', async () => {
    const { handler, writes, logger } = makeIncidentHandler();
    const result = await handler({
      app: { appId: 'official-web-app' },
      rawRequest: { ip: '127.0.0.1' },
      data: validPayload,
    });

    assert.match(result.fingerprint, /^[a-f0-9]{32}$/);
    assert.deepEqual(result, {
      incidentId: 'incident-123',
      fingerprint: result.fingerprint,
    });
    assert.equal(writes.length, 1);
    assert.equal(writes[0].record.createdAt, 'SERVER_TIMESTAMP');
    assert.equal(writes[0].record.expiresAt.getTime(), fixedDate.getTime() + 30 * 24 * 60 * 60 * 1000);
    assert.equal('uid' in writes[0].record, false);
    assert.equal('email' in writes[0].record, false);
    assert.equal(logger.records[0].message, 'client_incident_reported');
    assert.equal('uid' in logger.records[0].fields, false);
  });

  it('bypasses App Check only for the Functions Emulator wrapper', async () => {
    assert.deepEqual(getCallableOptions({ FUNCTIONS_EMULATOR: 'true' }), {
      region: 'us-central1',
      enforceAppCheck: false,
    });
    assert.deepEqual(getCallableOptions({ FUNCTIONS_EMULATOR: 'false' }), {
      region: 'us-central1',
      enforceAppCheck: true,
    });

    const { handler, writes } = makeIncidentHandler();
    const localHandler = wrapForFunctionsEmulator(handler, { FUNCTIONS_EMULATOR: 'true' });
    const productionHandler = wrapForFunctionsEmulator(handler, { FUNCTIONS_EMULATOR: 'false' });

    await localHandler({ rawRequest: { ip: '127.0.0.1' }, data: validPayload });
    assert.equal(writes.length, 1);
    await assert.rejects(
      productionHandler({ data: validPayload }),
      (error) => error.code === 'permission-denied',
    );
    assert.equal(writes.length, 1);
  });

  it('requires the verified app context even when no user auth is present', async () => {
    const { handler, writes } = makeIncidentHandler();
    await assert.rejects(
      handler({ data: validPayload }),
      (error) => error.code === 'permission-denied',
    );
    assert.equal(writes.length, 0);
  });

  it('rejects client-supplied identity or unrecognized fields', async () => {
    const { handler, writes } = makeIncidentHandler();
    await assert.rejects(
      handler({ app: { appId: 'official-web-app' }, data: { ...validPayload, uid: 'target' } }),
      (error) => error.code === 'invalid-argument',
    );
    assert.equal(writes.length, 0);
  });

  it('rejects unsupported platform, feature, severity, and oversized text', async () => {
    const { handler } = makeIncidentHandler();
    for (const data of [
      { ...validPayload, platform: 'windows' },
      { ...validPayload, featureCode: 'admin_secret' },
      { ...validPayload, severity: 'debug' },
      { ...validPayload, summary: 'x'.repeat(1300) },
      { ...validPayload, stack: 'x'.repeat(8001) },
    ]) {
      await assert.rejects(
        handler({ app: { appId: 'official-web-app' }, data }),
        (error) => error.code === 'invalid-argument',
      );
    }
  });

  it('redacts emails, bearer tokens, URLs with query strings, and control characters', async () => {
    const { handler, writes, logger } = makeIncidentHandler();
    await handler({
      app: { appId: 'official-web-app' },
      rawRequest: { ip: '127.0.0.1' },
      data: {
        ...validPayload,
        summary: 'permission-denied for Ahmed person@example.com with Bearer abc123.',
        stack: 'Error: hidden text\n    at fetchData (https://host.example/path?token=abc:4:2)',
      },
    });

    const record = writes[0].record;
    assert.equal(record.sanitizedSummary, 'permission-denied');
    assert.equal(record.sanitizedSummary.includes('Ahmed'), false);
    assert.equal(record.sanitizedSummary.includes('person@example.com'), false);
    assert.equal(record.safeStack.includes('?token='), false);
    assert.equal(record.safeStack.includes('https://'), false);
    assert.match(record.safeStack, /at fetchData/);
    assert.match(record.safeStack, /\[web-source\]:4:2/);
    assert.equal(record.safeStack.includes('hidden text'), false);
    assert.equal(logger.records[0].level, 'warn');
  });

  it('applies a per-instance rolling rate limit when an app instance or IP is available', async () => {
    let time = 0;
    const allow = createWindowRateLimiter({
      now: () => time,
      windowMs: 1000,
      maxReports: 2,
      maxKeys: 10,
    });
    const { db, writes } = createWriteDb();
    const handler = createClientIncidentHandler({
      db,
      allow,
      now: () => fixedDate.getTime(),
      createId: () => `incident-${writes.length}`,
      serverTimestamp: () => 'SERVER_TIMESTAMP',
      timestampFromMillis: (milliseconds) => new Date(milliseconds),
    });
    const request = {
      app: { appId: 'official-web-app' },
      rawRequest: { headers: { 'x-firebase-appcheck': 'opaque-token' } },
      data: validPayload,
    };

    await handler(request);
    await handler(request);
    await assert.rejects(handler(request), (error) => error.code === 'resource-exhausted');
    time = 1001;
    await handler(request);
    assert.equal(writes.length, 3);
  });

  it('fails closed when no in-memory rate-limit key can be derived', async () => {
    const { db, writes } = createWriteDb();
    const handler = createClientIncidentHandler({ db, logger: createLogger() });
    await assert.rejects(
      handler({ app: { appId: 'test-app' }, data: validPayload }),
      (error) => error.code === 'resource-exhausted',
    );
    assert.equal(writes.length, 0);
  });

  it('does not expose persistence errors or raw server error messages', async () => {
    const { handler, writes, logger } = makeIncidentHandler({ fail: true });
    await assert.rejects(
      handler({
        app: { appId: 'official-web-app' },
        rawRequest: { ip: '127.0.0.1' },
        data: validPayload,
      }),
      (error) => error.code === 'unavailable' && !error.message.includes('user@example.com'),
    );
    assert.equal(writes.length, 0);
    assert.equal(logger.records[0].message, 'client_incident_write_failed');
  });
});

describe('getRecentClientIncidents', () => {
  function createAdminDb({ profileRole = 'admin', pages = [] } = {}) {
    const state = { whereCalls: [], orderByCalls: [], startAfterCalls: [], limitCalls: [], getCalls: 0 };
    const db = {
      collection(name) {
        if (name === 'users') {
          return {
            doc(uid) {
              assert.equal(uid, 'admin-user');
              return {
                async get() {
                  return { exists: profileRole !== null, data: () => ({ role: profileRole }) };
                },
              };
            },
          };
        }
        assert.equal(name, 'client_incidents');
        const query = {
          where(...args) {
            state.whereCalls.push(args);
            return query;
          },
          orderBy(...args) {
            state.orderByCalls.push(args);
            return query;
          },
          limit(value) {
            state.limitCalls.push(value);
            return query;
          },
          startAfter(...args) {
            state.startAfterCalls.push(args);
            return query;
          },
          async get() {
            const page = pages[state.getCalls] || [];
            state.getCalls += 1;
            return { docs: page };
          },
        };
        return query;
      },
    };
    return { db, state };
  }

  it('requires auth claim and protected profile role before querying incidents', async () => {
    const { db, state } = createAdminDb({ profileRole: 'student' });
    const handler = createRecentClientIncidentsHandler({ db });
    await assert.rejects(
      handler({ auth: { uid: 'admin-user', token: { admin: true } }, data: {} }),
      (error) => error.code === 'permission-denied',
    );
    assert.equal(state.getCalls, 0);
    await assert.rejects(
      handler({ auth: { uid: 'admin-user', token: { admin: false } }, data: {} }),
      (error) => error.code === 'permission-denied',
    );
  });

  it('local emulator App Check bypass still enforces Auth claim and admin profile role', async () => {
    const adminDb = createAdminDb({ profileRole: 'admin' });
    const adminHandler = wrapForFunctionsEmulator(
      createRecentClientIncidentsHandler({ db: adminDb.db }),
      { FUNCTIONS_EMULATOR: 'true' },
    );
    const result = await adminHandler({
      auth: { uid: 'admin-user', token: { admin: true } },
      data: { limit: 10 },
    });
    assert.deepEqual(result, { items: [], nextCursor: null });

    await assert.rejects(
      adminHandler({
        auth: { uid: 'admin-user', token: { admin: false } },
        data: { limit: 10 },
      }),
      (error) => error.code === 'permission-denied',
    );

    const studentDb = createAdminDb({ profileRole: 'student' });
    const studentHandler = wrapForFunctionsEmulator(
      createRecentClientIncidentsHandler({ db: studentDb.db }),
      { FUNCTIONS_EMULATOR: 'true' },
    );
    await assert.rejects(
      studentHandler({
        auth: { uid: 'admin-user', token: { admin: true } },
        data: { limit: 10 },
      }),
      (error) => error.code === 'permission-denied',
    );
  });

  it('paginates equal timestamps with a deterministic timestamp and document id cursor', async () => {
    const at = {
      seconds: Math.floor(Date.parse('2026-11-27T09:00:00Z') / 1000),
      nanoseconds: 123_456_789,
    };
    const first = createIncidentSnapshot('incident-b', at);
    const second = createIncidentSnapshot('incident-a', at);
    const { db, state } = createAdminDb({ pages: [[first, second], [second]] });
    const convertedTimestamps = [];
    const handler = createRecentClientIncidentsHandler({
      db,
      timestampFromParts: (seconds, nanoseconds) => {
        const value = { seconds, nanoseconds };
        convertedTimestamps.push(value);
        return value;
      },
      now: () => fixedDate.getTime(),
    });
    const request = { auth: { uid: 'admin-user', token: { admin: true } } };

    const page1 = await handler({ ...request, data: { limit: 1 } });
    assert.equal(page1.items.length, 1);
    assert.deepEqual(page1.nextCursor, {
      createdAt: '2026-11-27T09:00:00.123456789Z',
      id: 'incident-b',
    });
    assert.equal(page1.items[0].createdAt, '2026-11-27T09:00:00.123456789Z');
    assert.equal('uid' in page1.items[0], false);
    assert.equal('email' in page1.items[0], false);

    const page2 = await handler({
      ...request,
      data: { limit: 1, cursor: page1.nextCursor },
    });
    assert.equal(page2.items[0].fingerprint, 'a'.repeat(32));
    assert.equal(page2.items[0].createdAt, '2026-11-27T09:00:00.123456789Z');
    assert.equal(page2.nextCursor, null);
    assert.deepEqual(convertedTimestamps.at(-1), {
      seconds: at.seconds,
      nanoseconds: at.nanoseconds,
    });
    const cutoffMillis = fixedDate.getTime() - 30 * 24 * 60 * 60 * 1000;
    assert.deepEqual(state.whereCalls[0], [
      'createdAt',
      '>=',
      {
        seconds: Math.floor(cutoffMillis / 1000),
        nanoseconds: (cutoffMillis - Math.floor(cutoffMillis / 1000) * 1000) * 1_000_000,
      },
    ]);
    assert.deepEqual(state.startAfterCalls[0], [
      { seconds: at.seconds, nanoseconds: at.nanoseconds },
      'incident-b',
    ]);
  });

  it('caps query size and rejects malformed cursors', async () => {
    const { db, state } = createAdminDb();
    const handler = createRecentClientIncidentsHandler({ db });
    const request = { auth: { uid: 'admin-user', token: { admin: true } } };
    await assert.rejects(
      handler({ ...request, data: { limit: 101 } }),
      (error) => error.code === 'invalid-argument',
    );
    await assert.rejects(
      handler({ ...request, data: { cursor: { createdAt: 'yesterday', id: 'x' } } }),
      (error) => error.code === 'invalid-argument',
    );
    assert.deepEqual(state.limitCalls, []);
  });
});
