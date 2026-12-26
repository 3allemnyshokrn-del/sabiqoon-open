const { after, describe, it } = require('node:test');
const assert = require('node:assert/strict');
const admin = require('../firebase_admin_compat');
const { handleRecurringSessionCompletion } = require('../recurring_commands');

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  it('Recurring recovery requires the local demo emulator', { skip: true }, () => {});
  return;
}

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.GCLOUD_PROJECT?.startsWith('demo-')) {
  throw new Error('Recurring recovery emulator tests require only a demo Firestore emulator.');
}

const app = admin.initializeApp({ projectId: process.env.GCLOUD_PROJECT }, `recurring-${process.pid}`);
const db = admin.firestore(app);
const FieldValue = admin.firestore.FieldValue;
const requestId = `recurring-source-${Date.now()}`;
const sessionId = `recurring-session-${Date.now()}`;
const studentUid = `recurring-student-${Date.now()}`;
const assistantUid = `recurring-assistant-${Date.now()}`;
const deps = {
  db,
  FieldValue,
  timestampFromDate: (date) => admin.firestore.Timestamp.fromDate(date),
  nowMillis: () => Date.parse('2026-11-21T00:00:00Z'),
};

after(async () => {
  const refs = [
    db.collection('recitationRequests').doc(requestId),
    db.collection('sessions').doc(sessionId),
    db.collection('users').doc(studentUid),
  ];
  const notifications = await db.collection('notifications')
    .where('referenceId', '==', `weekly-${require('node:crypto').createHash('sha256').update(requestId).digest('hex').slice(0, 32)}`)
    .get();
  refs.push(...notifications.docs.map((doc) => doc.ref));
  const renewalId = `weekly-${require('node:crypto').createHash('sha256').update(requestId).digest('hex').slice(0, 32)}`;
  refs.push(db.collection('recitationRequests').doc(renewalId));
  const batch = db.batch();
  for (const ref of refs) batch.delete(ref);
  await batch.commit();
  await app.delete();
});

describe('weekly recitation recovery against Firestore Emulator', () => {
  it('recovers the next appointment after session save and remains idempotent', async () => {
    const scheduledAt = admin.firestore.Timestamp.fromDate(new Date('2026-11-20T12:00:00Z'));
    const batch = db.batch();
    batch.set(db.collection('recitationRequests').doc(requestId), {
      studentUid,
      assistantUids: [assistantUid],
      claimedBy: assistantUid,
      assistantName: 'Assistant',
      studentName: 'Student',
      status: 'claimed',
      sessionId,
      requestId,
      isRecurring: true,
      scheduledAt,
      segments: [{ partId: 1 }],
      sessionType: 'memorization',
      totalPages: 5,
      planType: 'memorization',
      planSelectionMode: 'none',
    });
    batch.set(db.collection('sessions').doc(sessionId), {
      requestId,
      studentUid,
      assistantUid,
      status: 'completed',
    });
    batch.set(db.collection('users').doc(studentUid), { assistants: [assistantUid] });
    await batch.commit();

    const session = (await db.collection('sessions').doc(sessionId).get()).data();
    const first = await handleRecurringSessionCompletion(session, deps);
    const retry = await handleRecurringSessionCompletion(session, deps);
    assert.equal(first.renewed, true);
    assert.equal(retry.idempotent, true);
    const next = (await db.collection('recitationRequests').doc(first.requestId).get()).data();
    assert.equal(next.recurrenceSourceRequestId, requestId);
    assert.equal(next.scheduledAt.toDate().toISOString(), '2026-11-27T12:00:00.000Z');
    const notifications = await db.collection('notifications')
      .where('referenceId', '==', first.requestId)
      .get();
    assert.equal(notifications.size, 2);
  });
});
