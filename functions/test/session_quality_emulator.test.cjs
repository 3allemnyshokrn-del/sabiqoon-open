'use strict';

const { after, before, describe, it } = require('node:test');
const assert = require('node:assert/strict');
const { randomBytes } = require('node:crypto');
const admin = require('../firebase_admin_compat');
const { handleRecordSessionQuality } = require('../session_quality');

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  it('Session quality requires the local demo emulator', { skip: true }, () => {});
  return;
}

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.GCLOUD_PROJECT?.startsWith('demo-')) {
  throw new Error('Session quality emulator tests require only a demo Firestore emulator.');
}

const app = admin.initializeApp(
  { projectId: process.env.GCLOUD_PROJECT },
  `session-quality-${process.pid}`,
);
const db = admin.firestore(app);
const settingsRef = db.collection('settings').doc('general');
const createdRefs = [];
const originalSettings = {
  captured: false,
  documentExisted: false,
  thresholdFieldExisted: false,
  thresholdValue: undefined,
};

before(async () => {
  const snapshot = await settingsRef.get();
  originalSettings.captured = true;
  originalSettings.documentExisted = snapshot.exists;
  if (!snapshot.exists) return;

  const settings = snapshot.data() || {};
  originalSettings.thresholdFieldExisted = Object.prototype.hasOwnProperty.call(
    settings,
    'redemptionPerfectSessionsRequired',
  );
  originalSettings.thresholdValue = settings.redemptionPerfectSessionsRequired;
  await settingsRef.set({ redemptionPerfectSessionsRequired: 2 }, { merge: true });
});

after(async () => {
  try {
    if (originalSettings.captured && originalSettings.documentExisted) {
      if (originalSettings.thresholdFieldExisted) {
        await settingsRef.set({
          redemptionPerfectSessionsRequired: originalSettings.thresholdValue,
        }, { merge: true });
      } else {
        await settingsRef.update({
          redemptionPerfectSessionsRequired: admin.firestore.FieldValue.delete(),
        });
      }
    }
  } finally {
    try {
      if (createdRefs.length > 0) {
        const batch = db.batch();
        for (const ref of createdRefs) batch.delete(ref);
        await batch.commit();
      }
    } finally {
      await app.delete();
    }
  }
});

function uniqueIds(label) {
  const suffix = `${process.pid}-${Date.now()}-${randomBytes(6).toString('hex')}`;
  const ids = {
    sessionId: `session-quality-${label}-${suffix}`,
    studentUid: `session-quality-student-${suffix}`,
    assistantUid: `session-quality-assistant-${suffix}`,
  };
  ids.sessionRef = db.collection('sessions').doc(ids.sessionId);
  ids.studentRef = db.collection('users').doc(ids.studentUid);
  ids.recordRef = db.collection('sessionQualityRecords').doc(ids.sessionId);
  createdRefs.push(ids.sessionRef, ids.studentRef, ids.recordRef);
  return ids;
}

const TIMING_START = Date.parse('2026-11-20T12:00:00Z');

async function seedSession(ids, session = {}) {
  await ids.sessionRef.set({
    status: 'completed',
    studentUid: ids.studentUid,
    assistantUid: ids.assistantUid,
    startedAt: TIMING_START,
    endedAt: TIMING_START + 10 * 60 * 1000,
    totalMistakes: 0,
    ...session,
  });
}

async function seedStudent(ids, student = {}) {
  await ids.studentRef.set(student);
}

function request(ids, overrides = {}) {
  return {
    sessionId: ids.sessionId,
    studentUid: ids.studentUid,
    isRushed: false,
    isPerfect: false,
    ...overrides,
  };
}

function context(uid) {
  return { auth: { uid } };
}

const deps = {
  db,
  serverTimestamp: () => admin.firestore.FieldValue.serverTimestamp(),
};

describe('session quality against Firestore Emulator', () => {
  it('assistant records a rushed session once and writes the server-only marker', async () => {
    const ids = uniqueIds('assistant-rushed');
    await seedSession(ids, { endedAt: TIMING_START + 5_000 });
    await seedStudent(ids, { rushedSessionsCount: 0, redemptionProgress: 0 });

    const result = await handleRecordSessionQuality(
      request(ids, { isRushed: true }),
      context(ids.assistantUid),
      deps,
    );

    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 1,
      redemptionProgress: 0,
      isRushed: true,
      isPerfect: false,
    });
    assert.deepEqual((await ids.studentRef.get()).data(), {
      rushedSessionsCount: 1,
      redemptionProgress: 0,
    });
    const marker = (await ids.recordRef.get()).data();
    assert.equal(marker.studentUid, ids.studentUid);
    assert.equal(marker.recordedBy, ids.assistantUid);
    assert.ok(marker.recordedAt instanceof admin.firestore.Timestamp);
  });

  it('a second call for the same session does not change counters', async () => {
    const ids = uniqueIds('idempotent');
    await seedSession(ids, { endedAt: TIMING_START + 5_000 });
    await seedStudent(ids, { rushedSessionsCount: 0, redemptionProgress: 0 });

    const first = await handleRecordSessionQuality(
      request(ids, { isRushed: true }),
      context(ids.assistantUid),
      deps,
    );
    const second = await handleRecordSessionQuality(
      request(ids, { isRushed: true }),
      context(ids.assistantUid),
      deps,
    );

    assert.equal(first.rushedSessionsCount, 1);
    assert.deepEqual(second, { success: true, alreadyRecorded: true });
    assert.deepEqual((await ids.studentRef.get()).data(), {
      rushedSessionsCount: 1,
      redemptionProgress: 0,
    });
  });

  it('student records a perfect session and progress resets the rushed count at the threshold', async () => {
    const ids = uniqueIds('student-perfect');
    await seedSession(ids);
    await seedStudent(ids, { rushedSessionsCount: 1, redemptionProgress: 1 });

    const result = await handleRecordSessionQuality(
      request(ids, { isPerfect: true }),
      context(ids.studentUid),
      deps,
    );

    assert.deepEqual(result, {
      success: true,
      rushedSessionsCount: 0,
      redemptionProgress: 0,
      isRushed: false,
      isPerfect: true,
    });
    assert.deepEqual((await ids.studentRef.get()).data(), {
      rushedSessionsCount: 0,
      redemptionProgress: 0,
    });
    assert.equal((await ids.recordRef.get()).exists, true);
  });

  it('a client-written qualityRecordedAt on the session does not block the server record', async () => {
    const ids = uniqueIds('client-marker');
    await seedSession(ids, { qualityRecordedAt: new Date(), endedAt: TIMING_START + 5_000 });
    await seedStudent(ids, { rushedSessionsCount: 0, redemptionProgress: 0 });

    const result = await handleRecordSessionQuality(
      request(ids, { isRushed: true }),
      context(ids.assistantUid),
      deps,
    );

    assert.equal(result.rushedSessionsCount, 1);
    assert.equal((await ids.recordRef.get()).exists, true);
  });

  it('a non-participant is refused with permission-denied and writes nothing', async () => {
    const ids = uniqueIds('outsider');
    await seedSession(ids);
    await seedStudent(ids, { rushedSessionsCount: 0, redemptionProgress: 0 });

    await assert.rejects(
      handleRecordSessionQuality(request(ids, { isRushed: true }), context('outsider'), deps),
      { code: 'permission-denied' },
    );
    assert.equal((await ids.recordRef.get()).exists, false);
    assert.deepEqual((await ids.studentRef.get()).data(), {
      rushedSessionsCount: 0,
      redemptionProgress: 0,
    });
  });

  it('a session that is not completed is refused with failed-precondition', async () => {
    const ids = uniqueIds('incomplete');
    await seedSession(ids, { status: 'active' });
    await seedStudent(ids, { rushedSessionsCount: 0, redemptionProgress: 0 });

    await assert.rejects(
      handleRecordSessionQuality(request(ids, { isRushed: true }), context(ids.assistantUid), deps),
      { code: 'failed-precondition' },
    );
    assert.equal((await ids.recordRef.get()).exists, false);
  });

  it('invalid input is refused with invalid-argument', async () => {
    const ids = uniqueIds('invalid');

    await assert.rejects(
      handleRecordSessionQuality(
        request(ids, { sessionId: 'bad/path' }),
        context(ids.assistantUid),
        deps,
      ),
      { code: 'invalid-argument' },
    );
    assert.equal((await ids.sessionRef.get()).exists, false);
    assert.equal((await ids.recordRef.get()).exists, false);
  });

  it('a missing student profile is skipped without writing a marker', async () => {
    const ids = uniqueIds('missing-student');
    await seedSession(ids);

    const result = await handleRecordSessionQuality(
      request(ids, { isRushed: true }),
      context(ids.assistantUid),
      deps,
    );

    assert.deepEqual(result, { success: true, skipped: true });
    assert.equal((await ids.recordRef.get()).exists, false);
  });
});
