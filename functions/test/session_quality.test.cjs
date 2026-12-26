'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const {
  applySessionQuality,
  deriveSessionQuality,
  handleRecordSessionQuality,
} = require('../session_quality');

function createHarness({ session, student, settings } = {}) {
  const documents = new Map([
    ['sessions/session-1', session],
    ['users/student-1', student],
    ['settings/general', settings],
  ]);
  const timestamp = { serverTimestamp: true };

  function snapshot(path) {
    const value = documents.get(path);
    return {
      exists: value !== undefined,
      data: () => value === undefined ? undefined : { ...value },
    };
  }

  const db = {
    collection(collectionName) {
      return {
        doc(documentId) {
          const path = `${collectionName}/${documentId}`;
          const ref = { path };
          ref.get = async () => snapshot(path);
          return ref;
        },
      };
    },
    async runTransaction(callback) {
      const writes = [];
      const transaction = {
        async get(ref) {
          return snapshot(ref.path);
        },
        set(ref, value, options) {
          writes.push({ ref, value: { ...value }, options });
        },
      };
      const result = await callback(transaction);
      for (const { ref, value, options } of writes) {
        const prior = documents.get(ref.path) || {};
        documents.set(ref.path, options?.merge ? { ...prior, ...value } : value);
      }
      return result;
    },
  };

  return { db, documents, timestamp };
}

const validContext = { auth: { uid: 'assistant-1' } };
const START = Date.parse('2026-11-20T12:00:00Z');
const validSession = {
  status: 'completed',
  studentUid: 'student-1',
  assistantUid: 'assistant-1',
  startedAt: START,
  endedAt: START + 10 * 60 * 1000,
  segments: [],
  totalMistakes: 0,
};

function deps(harness) {
  return { db: harness.db, serverTimestamp: () => harness.timestamp };
}

describe('applySessionQuality', () => {
  it('increments rushed count and resets redemption progress', () => {
    assert.deepEqual(
      applySessionQuality(
        { rushedSessionsCount: 2, redemptionProgress: 1 },
        { isRushed: true, isPerfect: false },
        2,
      ),
      { rushedSessionsCount: 3, redemptionProgress: 0 },
    );
  });

  it('increments progress for a perfect session below the threshold', () => {
    assert.deepEqual(
      applySessionQuality(
        { rushedSessionsCount: 2, redemptionProgress: 0 },
        { isRushed: false, isPerfect: true },
        2,
      ),
      { rushedSessionsCount: 2, redemptionProgress: 1 },
    );
  });

  it('redeems one rushed session at the threshold and resets progress', () => {
    assert.deepEqual(
      applySessionQuality(
        { rushedSessionsCount: 1, redemptionProgress: 1 },
        { isRushed: false, isPerfect: true },
        2,
      ),
      { rushedSessionsCount: 0, redemptionProgress: 0 },
    );
  });

  it('does not decrement a zero rushed count at the threshold', () => {
    assert.deepEqual(
      applySessionQuality(
        { rushedSessionsCount: 0, redemptionProgress: 1 },
        { isRushed: false, isPerfect: true },
        2,
      ),
      { rushedSessionsCount: 0, redemptionProgress: 0 },
    );
  });

  it('leaves counters unchanged for an ordinary session', () => {
    assert.deepEqual(
      applySessionQuality(
        { rushedSessionsCount: 2, redemptionProgress: 1 },
        { isRushed: false, isPerfect: false },
        2,
      ),
      { rushedSessionsCount: 2, redemptionProgress: 1 },
    );
  });
});

describe('deriveSessionQuality', () => {
  it('counts distinct board ids across segment arrays only once', () => {
    const quality = deriveSessionQuality({
      startedAt: START,
      endedAt: START + 100_000,
      segments: [
        { partId: 1, boardIds: [1, 2], reviewBoardIds: [2, 3] },
        { partId: 1, boardIds: [1, 4], extraReadingBoardIds: [4] },
      ],
    }, 10);
    assert.deepEqual(quality, {
      isRushed: false,
      isPerfect: false,
      durationSeconds: 100,
      minSeconds: 40,
      totalBoards: 4,
    });
  });

  it('supports Timestamp-like, Date, and numeric values', () => {
    const base = { totalMistakes: 0, segments: [] };
    assert.equal(deriveSessionQuality({
      ...base,
      startedAt: { toMillis: () => START },
      endedAt: { toMillis: () => START + 100_000 },
    }, 35).isPerfect, true);
    assert.equal(deriveSessionQuality({
      ...base,
      startedAt: new Date(START),
      endedAt: new Date(START + 100_000),
    }, 35).durationSeconds, 100);
    assert.equal(deriveSessionQuality({
      ...base,
      startedAt: START,
      endedAt: START + 100_000,
    }, 35).durationSeconds, 100);
  });

  it('returns null for missing or invalid timing', () => {
    const base = { totalMistakes: 0, segments: [], startedAt: START };
    assert.equal(deriveSessionQuality(base, 35), null);
    assert.equal(deriveSessionQuality({ ...base, endedAt: START - 1 }, 35), null);
    assert.equal(deriveSessionQuality({ ...base, endedAt: 'bad' }, 35), null);
    assert.equal(deriveSessionQuality({ totalMistakes: 0, endedAt: START }, 35), null);
  });

  it('marks a short session as rushed and a long zero-mistake session as perfect', () => {
    const rushed = deriveSessionQuality({
      startedAt: START, endedAt: START + 5_000, totalMistakes: 0, segments: [],
    }, 35);
    assert.equal(rushed.isRushed, true);
    assert.equal(rushed.isPerfect, false);

    const perfect = deriveSessionQuality({
      startedAt: START, endedAt: START + 100_000, totalMistakes: 0, segments: [],
    }, 35);
    assert.equal(perfect.isRushed, false);
    assert.equal(perfect.isPerfect, true);

    const missingMistakes = deriveSessionQuality({
      startedAt: START, endedAt: START + 100_000, segments: [],
    }, 35);
    assert.equal(missingMistakes.isPerfect, false);
  });
});

describe('recordSessionQuality callable handler', () => {
  it('records counters and derived flags for a completed participant session', async () => {
    const harness = createHarness({
      session: validSession,
      student: { rushedSessionsCount: 2, redemptionProgress: 1, name: 'Student' },
      settings: { redemptionPerfectSessionsRequired: 2 },
    });

    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isRushed: false, isPerfect: true },
      validContext,
      deps(harness),
    );

    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 1,
      redemptionProgress: 0,
      isRushed: false,
      isPerfect: true,
    });
    assert.deepEqual(harness.documents.get('users/student-1'), {
      rushedSessionsCount: 1,
      redemptionProgress: 0,
      name: 'Student',
    });
    assert.deepEqual(harness.documents.get('sessionQualityRecords/session-1'), {
      studentUid: 'student-1',
      recordedBy: 'assistant-1',
      recordedAt: harness.timestamp,
      isRushed: false,
      isPerfect: true,
      durationSeconds: 600,
      minSeconds: 35,
    });
  });

  it('ignores client booleans and counts a too-short session as rushed', async () => {
    const harness = createHarness({
      session: { ...validSession, endedAt: START + 5_000 },
      student: { rushedSessionsCount: 0, redemptionProgress: 0 },
      settings: { redemptionPerfectSessionsRequired: 2 },
    });

    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isRushed: false, isPerfect: true },
      validContext,
      deps(harness),
    );

    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 1,
      redemptionProgress: 0,
      isRushed: true,
      isPerfect: false,
    });
    assert.equal(harness.documents.get('sessionQualityRecords/session-1').isRushed, true);
  });

  it('treats a long session with zero mistakes as perfect', async () => {
    const harness = createHarness({
      session: validSession,
      student: { rushedSessionsCount: 0, redemptionProgress: 0 },
      settings: { redemptionPerfectSessionsRequired: 2 },
    });

    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1' },
      validContext,
      deps(harness),
    );

    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 0,
      redemptionProgress: 1,
      isRushed: false,
      isPerfect: true,
    });
  });

  it('does not mark a session perfect when totalMistakes is missing', async () => {
    const { totalMistakes, ...session } = validSession;
    const harness = createHarness({
      session,
      student: { rushedSessionsCount: 0, redemptionProgress: 0 },
      settings: { redemptionPerfectSessionsRequired: 2 },
    });

    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isPerfect: true },
      validContext,
      deps(harness),
    );

    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 0,
      redemptionProgress: 0,
      isRushed: false,
      isPerfect: false,
    });
    assert.equal(harness.documents.get('sessionQualityRecords/session-1').isPerfect, false);
  });

  it('skips without writing when endedAt is missing', async () => {
    const { endedAt, ...session } = validSession;
    const harness = createHarness({
      session,
      student: { rushedSessionsCount: 2, redemptionProgress: 1 },
      settings: { redemptionPerfectSessionsRequired: 2 },
    });

    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isRushed: true, isPerfect: false },
      validContext,
      deps(harness),
    );

    assert.deepEqual(result, { success: true, skipped: true, reason: 'missing-timing' });
    assert.equal(harness.documents.has('sessionQualityRecords/session-1'), false);
    assert.deepEqual(harness.documents.get('users/student-1'), {
      rushedSessionsCount: 2,
      redemptionProgress: 1,
    });
  });

  it('honours a configured zero-second minimum (never rushed)', async () => {
    const harness = createHarness({
      session: { ...validSession, endedAt: START + 1_000, totalMistakes: 0, segments: [{ partId: 1, boardIds: [1, 2] }] },
      student: { rushedSessionsCount: 0, redemptionProgress: 0 },
      settings: { redemptionPerfectSessionsRequired: 2, minRecitationTimePerBoard: 0 },
    });
    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1' },
      validContext,
      deps(harness),
    );
    assert.equal(result.isRushed, false);
    assert.equal(result.isPerfect, true);
  });

  it('honours a custom minRecitationTimePerBoard', async () => {
    const harness = createHarness({
      session: {
        ...validSession,
        endedAt: START + 20_000,
        totalMistakes: undefined,
        segments: [{ partId: 1, boardIds: [1] }],
      },
      student: { rushedSessionsCount: 0, redemptionProgress: 0 },
      settings: { redemptionPerfectSessionsRequired: 2, minRecitationTimePerBoard: 10 },
    });

    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1' },
      validContext,
      deps(harness),
    );

    assert.equal(result.isRushed, false);
    assert.equal(result.isPerfect, false);
    const record = harness.documents.get('sessionQualityRecords/session-1');
    assert.equal(record.minSeconds, 10);
    assert.equal(record.durationSeconds, 20);
  });

  it('accepts a payload without client flags and ignores non-boolean values', async () => {
    for (const flags of [{}, { isRushed: 'yes', isPerfect: null }]) {
      const harness = createHarness({
        session: validSession,
        student: { rushedSessionsCount: 0, redemptionProgress: 0 },
        settings: { redemptionPerfectSessionsRequired: 2 },
      });
      const result = await handleRecordSessionQuality(
        { sessionId: 'session-1', studentUid: 'student-1', ...flags },
        validContext,
        deps(harness),
      );
      assert.equal(result.success, true);
      assert.equal(result.isPerfect, true);
    }
  });

  it('requires an authenticated caller', async () => {
    const harness = createHarness({ session: validSession, student: {} });
    await assert.rejects(
      handleRecordSessionQuality(
        { sessionId: 'session-1', studentUid: 'student-1', isRushed: false, isPerfect: true },
        {},
        deps(harness),
      ),
      { code: 'unauthenticated' },
    );
  });

  it('rejects malformed ids', async () => {
    const harness = createHarness({ session: validSession, student: {} });
    const base = { sessionId: 'session-1', studentUid: 'student-1' };
    for (const data of [
      { ...base, sessionId: '' },
      { ...base, sessionId: 'bad/path' },
      { ...base, sessionId: 'x'.repeat(129) },
      { ...base, studentUid: 7 },
      ['session-1', 'student-1'],
    ]) {
      await assert.rejects(
        handleRecordSessionQuality(data, validContext, deps(harness)),
        { code: 'invalid-argument' },
      );
    }
  });

  it('rejects a missing session', async () => {
    const harness = createHarness({ student: {} });
    await assert.rejects(
      handleRecordSessionQuality(
        { sessionId: 'session-1', studentUid: 'student-1', isRushed: false, isPerfect: true },
        validContext,
        deps(harness),
      ),
      { code: 'not-found' },
    );
  });

  it('rejects a session that has not completed', async () => {
    const harness = createHarness({
      session: { ...validSession, status: 'finalizing' },
      student: {},
    });
    await assert.rejects(
      handleRecordSessionQuality(
        { sessionId: 'session-1', studentUid: 'student-1', isRushed: false, isPerfect: true },
        validContext,
        deps(harness),
      ),
      { code: 'failed-precondition' },
    );
  });

  it('rejects a student uid that does not match the session', async () => {
    const harness = createHarness({ session: validSession, student: {} });
    await assert.rejects(
      handleRecordSessionQuality(
        { sessionId: 'session-1', studentUid: 'different-student', isRushed: false, isPerfect: true },
        validContext,
        deps(harness),
      ),
      { code: 'failed-precondition' },
    );
  });

  it('rejects a caller who is not a participant', async () => {
    const harness = createHarness({ session: validSession, student: {} });
    await assert.rejects(
      handleRecordSessionQuality(
        { sessionId: 'session-1', studentUid: 'student-1', isRushed: false, isPerfect: true },
        { auth: { uid: 'outsider' } },
        deps(harness),
      ),
      { code: 'permission-denied' },
    );
  });

  it('returns safely when the session was already recorded', async () => {
    const harness = createHarness({
      session: validSession,
      student: { rushedSessionsCount: 4, redemptionProgress: 1 },
    });
    harness.documents.set('sessionQualityRecords/session-1', {
      studentUid: 'student-1',
      recordedBy: 'assistant-1',
      recordedAt: new Date(),
    });
    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isRushed: true, isPerfect: false },
      validContext,
      deps(harness),
    );
    assert.deepEqual(result, { success: true, alreadyRecorded: true });
    assert.deepEqual(harness.documents.get('users/student-1'), {
      rushedSessionsCount: 4,
      redemptionProgress: 1,
    });
  });

  it('a client-written session field cannot block the server record', async () => {
    const harness = createHarness({
      session: { ...validSession, qualityRecordedAt: new Date() },
      student: { rushedSessionsCount: 2, redemptionProgress: 0 },
      settings: { redemptionPerfectSessionsRequired: 2 },
    });
    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isRushed: true, isPerfect: false },
      validContext,
      deps(harness),
    );
    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 2,
      redemptionProgress: 1,
      isRushed: false,
      isPerfect: true,
    });
    assert.equal(harness.documents.has('sessionQualityRecords/session-1'), true);
  });

  it('uses the default threshold when the configured value is invalid', async () => {
    const harness = createHarness({
      session: validSession,
      student: { rushedSessionsCount: 1, redemptionProgress: 1 },
      settings: { redemptionPerfectSessionsRequired: '3' },
    });
    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isRushed: false, isPerfect: true },
      validContext,
      deps(harness),
    );
    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 0,
      redemptionProgress: 0,
      isRushed: false,
      isPerfect: true,
    });
  });

  it('skips counter recording when the student profile does not exist', async () => {
    const harness = createHarness({ session: validSession });
    const result = await handleRecordSessionQuality(
      { sessionId: 'session-1', studentUid: 'student-1', isRushed: true, isPerfect: false },
      validContext,
      deps(harness),
    );
    assert.deepEqual(result, { success: true, skipped: true });
    assert.equal(harness.documents.has('sessionQualityRecords/session-1'), false);
  });
});
