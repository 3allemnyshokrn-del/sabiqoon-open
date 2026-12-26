'use strict';

const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { after, it } = require('node:test');

const projectId = 'demo-alsheikh-hifz';
const firestoreHost = '127.0.0.1:18081';
const authHost = '127.0.0.1:19099';
const active = process.env.GCLOUD_PROJECT === projectId &&
  process.env.FIRESTORE_EMULATOR_HOST === firestoreHost &&
  process.env.FIREBASE_AUTH_EMULATOR_HOST === authHost;

if (!active) {
  it('Notification integration requires the local demo Firestore and Auth emulators', {
    skip: 'Run with firebase.local-test.json and --only firestore,auth.',
  }, () => {});
} else {
  // An emulator-only test has no reason to discover a cloud metadata server.
  process.env.METADATA_SERVER_DETECTION = 'none';
  const { initializeApp, deleteApp } = require('firebase-admin/app');
  const { getAuth } = require('firebase-admin/auth');
  const { FieldValue, Timestamp, getFirestore } = require('firebase-admin/firestore');
  const { createSocialQuotaHandlers, sendUserNotifications } = require('../social_quota');

  const app = initializeApp({ projectId });
  const db = getFirestore(app);
  const auth = getAuth(app);
  const documents = `http://${firestoreHost}/v1/projects/${projectId}/databases/(default)/documents`;
  const quotaDay = '20261203';
  const quotaTime = Date.UTC(2026, 11, 3, 23, 59);
  const dayMs = 24 * 60 * 60 * 1000;

  after(() => deleteApp(app));

  async function user(t, { fullName = 'أحمد محمد', role = 'student', adminClaim = false } = {}) {
    const uid = `notification-test-${randomUUID()}`;
    const email = `${uid}@example.test`;
    const password = randomUUID();
    const ref = db.collection('users').doc(uid);
    await auth.createUser({ uid, email, password });
    t.after(() => Promise.all([auth.deleteUser(uid), ref.delete()]));
    await ref.set({ fullName, role });
    if (adminClaim) await auth.setCustomUserClaims(uid, { admin: true });

    const response = await fetch(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
      signal: AbortSignal.timeout(30000),
    });
    assert.equal(response.status, 200, 'Sign in to the Auth emulator');
    const { idToken } = await response.json();
    const token = await auth.verifyIdToken(idToken);
    assert.equal(token.uid, uid);
    return { uid, fullName, idToken, context: { auth: { uid, token } } };
  }

  function sentBy(sender) {
    return db.collection('notifications').where('senderUid', '==', sender.uid);
  }

  function senderQuota(sender, day) {
    return db.collection('socialQuotas').doc(`n_${sender.uid}_${day}`);
  }

  function pairQuota(sender, recipient, day) {
    return db.collection('socialQuotas').doc(`p_${sender.uid}_${recipient.uid}_${day}`);
  }

  function watchWrites(t, sender, recipients, days = []) {
    const quotaRefs = days.flatMap((day) => [senderQuota(sender, day),
      ...recipients.map((recipient) => pairQuota(sender, recipient, day))]);
    t.after(async () => {
      const snapshot = await sentBy(sender).get();
      const refs = snapshot.docs.map((doc) => doc.ref).concat(quotaRefs);
      const batch = db.batch();
      refs.forEach((ref) => batch.delete(ref));
      if (refs.length > 0) await batch.commit();
    });
  }

  function currentDays() {
    const now = Date.now();
    return [now, now + dayMs].map((time) =>
      new Date(time).toISOString().slice(0, 10).replaceAll('-', ''));
  }

  function notification(recipient, referenceId, fields = {}) {
    return {
      recipientUid: recipient.uid,
      referenceId,
      type: 'sessionAccepted',
      title: 'تم قبول طلب التسميع',
      body: 'وافق المساعد على طلب التسميع.',
      ...fields,
    };
  }

  function cancellation(sender, recipient) {
    // The exact copy used in FirestoreService.studentRejectsHelper.
    return notification(recipient, `request-${randomUUID()}`, {
      type: 'system',
      title: 'إلغاء طلب التسميع',
      body: `طالب التسميع ${sender.fullName} ألغى الطلب. سيتم احتساب ذلك في رصيد حالات عدم الالتزام الخاصة به.`,
    });
  }

  function send(sender, ...notifications) {
    return sendUserNotifications.run({ notifications }, sender.context);
  }

  function clientRequest(user, path, method, body) {
    return fetch(`${documents}${path}`, {
      method,
      headers: { Authorization: `Bearer ${user.idToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(30000),
    });
  }

  async function cancelSession(t, actor, student, assistant) {
    const session = db.collection('sessions').doc(`notification-test-${randomUUID()}`);
    t.after(() => session.delete());
    await session.set({ studentUid: student.uid, assistantUid: assistant.uid, status: 'active' });
    const response = await clientRequest(actor,
      `/sessions/${session.id}?updateMask.fieldPaths=status&updateMask.fieldPaths=cancelledBy`, 'PATCH', {
        fields: { status: { stringValue: 'cancelled' }, cancelledBy: { stringValue: actor.uid } },
      });
    assert.equal(response.status, 200, 'Session actor records cancellation');
    assert.equal((await session.get()).get('status'), 'cancelled');
    return notification(student, session.id, {
      type: 'sessionEnded', title: 'تم إلغاء جلسة التسميع', body: `ألغى ${assistant.fullName} جلسة التسميع`,
    });
  }

  async function inbox(recipient) {
    const response = await clientRequest(recipient, ':runQuery', 'POST', {
      structuredQuery: {
        from: [{ collectionId: 'notifications' }],
        where: {
          fieldFilter: { field: { fieldPath: 'recipientUid' }, op: 'EQUAL', value: { stringValue: recipient.uid } },
        },
      },
    });
    assert.equal(response.status, 200, 'Recipient inbox query');
    return (await response.json()).flatMap((entry) => entry.document ? [entry.document] : []);
  }

  it('accepts the client cancellation copy and lets only the recipient read and mark it', async (t) => {
    const sender = await user(t);
    const recipient = await user(t, { role: 'assistant' });
    watchWrites(t, sender, [recipient], currentDays());
    const item = cancellation(sender, recipient);

    // The application must use the server endpoint even for legitimate notices.
    const direct = await clientRequest(sender, `/notifications/${item.referenceId}?currentDocument.exists=false`, 'PATCH', {
      fields: Object.fromEntries(Object.entries({ ...item, senderUid: sender.uid, status: 'unread' })
        .map(([field, value]) => [field, { stringValue: value }])),
    });
    assert.equal(direct.status, 403);
    assert.deepEqual(await send(sender, item), { created: 1 });

    const [stored] = (await sentBy(sender).get()).docs;
    const { createdAt, ...data } = stored.data();
    assert.ok(createdAt instanceof Timestamp);
    assert.deepEqual(data, { ...item, senderUid: sender.uid, senderName: sender.fullName, status: 'unread' });
    const [received] = await inbox(recipient);
    assert.equal(received.name.split('/').at(-1), stored.id);
    assert.equal(received.fields.body.stringValue, item.body);
    assert.equal((await clientRequest(sender, `/notifications/${stored.id}`, 'GET')).status, 403);

    const read = await clientRequest(recipient, `/notifications/${stored.id}?updateMask.fieldPaths=status`, 'PATCH', {
      fields: { status: { stringValue: 'read' } },
    });
    assert.equal(read.status, 200);
    assert.equal((await stored.ref.get()).get('status'), 'read');
  });

  it('delivers the ordinary cancellation notice when the assistant cancels', async (t) => {
    const student = await user(t);
    const assistant = await user(t, { role: 'assistant' });
    watchWrites(t, assistant, [student], currentDays());
    const item = await cancelSession(t, assistant, student, assistant);

    assert.deepEqual(await send(assistant, item), { created: 1 });
    const notices = await inbox(student);
    assert.equal(notices.length, 1);
    assert.equal(notices[0].fields.referenceId.stringValue, item.referenceId);
  });

  it('rejects a notice addressed to the signed-in student after their ordinary cancellation commits', async (t) => {
    const student = await user(t);
    const assistant = await user(t, { role: 'assistant' });
    watchWrites(t, student, [student], currentDays());
    const item = await cancelSession(t, student, student, assistant);

    // The client currently supplies its own UID as recipient on this branch.
    await assert.rejects(send(student, item), { code: 'invalid-argument' });
    assert.deepEqual(await inbox(student), []);
    assert.deepEqual(await inbox(assistant), []);
  });

  it('rejects an external link in a notice and writes neither item from the batch', async (t) => {
    const sender = await user(t);
    const recipient = await user(t);
    const days = currentDays();
    watchWrites(t, sender, [recipient], days);

    await assert.rejects(send(sender, cancellation(sender, recipient),
      notification(recipient, 'external-link', { body: 'الموعد على https://example.test/calendar' })),
    { code: 'invalid-argument' });
    assert.deepEqual(await inbox(recipient), []);
    assert.equal((await senderQuota(sender, days[0]).get()).exists, false);
    assert.equal((await pairQuota(sender, recipient, days[0]).get()).exists, false);
  });

  it('rejects an unsupported notification type and leaves the recipient inbox empty', async (t) => {
    const sender = await user(t);
    const recipient = await user(t);
    watchWrites(t, sender, [recipient], currentDays());

    await assert.rejects(send(sender, notification(recipient, 'unknown-type', { type: 'unknown' })),
      { code: 'invalid-argument' });
    assert.deepEqual(await inbox(recipient), []);
  });

  it('allows 20 recipient notices per sender and day and rejects an overflowing batch atomically', async (t) => {
    const sender = await user(t);
    const recipient = await user(t);
    const other = await user(t);
    watchWrites(t, sender, [recipient, other], [quotaDay]);
    const { sendUserNotifications: sendAt } = createSocialQuotaHandlers({
      db, FieldValue, Timestamp, now: () => quotaTime,
    });
    const notifications = Array.from({ length: 20 }, (_, index) => notification(recipient, `quota-${index}`));

    assert.deepEqual(await sendAt({ notifications }, sender.context), { created: 20 });
    await assert.rejects(sendAt({ notifications: [
      notification(other, 'within-limit'), notification(recipient, 'over-limit'),
    ] }, sender.context), { code: 'resource-exhausted' });
    assert.equal((await inbox(recipient)).length, 20);
    assert.deepEqual(await inbox(other), []);
    assert.equal((await senderQuota(sender, quotaDay).get()).get('count'), 20);
    assert.equal((await pairQuota(sender, recipient, quotaDay).get()).get('count'), 20);
    assert.equal((await pairQuota(sender, other, quotaDay).get()).exists, false);
  });

  it('enforces the total sender limit of 200 and starts a new quota on the next UTC day', async (t) => {
    const sender = await user(t);
    const recipient = await user(t);
    const nextDay = '20261204';
    watchWrites(t, sender, [recipient], [quotaDay, nextDay]);
    const total = senderQuota(sender, quotaDay);
    await total.set({ count: 199, expiresAt: Timestamp.fromMillis(quotaTime + dayMs) });
    let now = quotaTime;
    const { sendUserNotifications: sendAt } = createSocialQuotaHandlers({
      db, FieldValue, Timestamp, now: () => now,
    });
    const first = notification(recipient, 'total-200');
    const next = notification(recipient, 'total-next');

    assert.deepEqual(await sendAt({ notifications: [first] }, sender.context), { created: 1 });
    await assert.rejects(sendAt({ notifications: [next] }, sender.context), { code: 'resource-exhausted' });
    assert.equal((await total.get()).get('count'), 200);
    assert.equal((await pairQuota(sender, recipient, quotaDay).get()).get('count'), 1);
    assert.equal((await inbox(recipient)).length, 1);

    now += 60_000;
    assert.deepEqual(await sendAt({ notifications: [next] }, sender.context), { created: 1 });
    assert.equal((await senderQuota(sender, nextDay).get()).get('count'), 1);
    assert.equal((await pairQuota(sender, recipient, nextDay).get()).get('count'), 1);
    assert.equal((await total.get()).get('count'), 200);
    assert.equal((await inbox(recipient)).length, 2);
  });

  it('delivers a supervisor system notice only with a stored admin role and Auth admin claim', async (t) => {
    const supervisor = await user(t, { fullName: 'مشرف الاختبار', role: 'admin', adminClaim: true });
    const roleOnly = await user(t, { role: 'admin' });
    const claimOnly = await user(t, { adminClaim: true });
    const recipient = await user(t);
    const days = currentDays();
    for (const sender of [supervisor, roleOnly, claimOnly]) watchWrites(t, sender, [recipient], days);
    const item = notification(recipient, 'supervisor-note', {
      type: 'system', title: 'تنبيه إداري', body: 'ستقام جلسة عامة اليوم.',
    });

    for (const sender of [roleOnly, claimOnly]) {
      await assert.rejects(send(sender, item), { code: 'invalid-argument' });
    }
    assert.deepEqual(await inbox(recipient), []);
    assert.deepEqual(await send(supervisor, item), { created: 1 });
    const notices = await inbox(recipient);
    assert.equal(notices.length, 1);
    assert.equal(notices[0].fields.senderUid.stringValue, supervisor.uid);
    assert.equal(notices[0].fields.senderName.stringValue, supervisor.fullName);
    assert.equal(notices[0].fields.body.stringValue, item.body);
  });

  it('delivers a student cancellation notice only to the ordinary session assistant', async (t) => {
    const student = await user(t);
    const assistant = await user(t, { role: 'assistant' });
    watchWrites(t, student, [assistant], currentDays());
    const { referenceId } = await cancelSession(t, student, student, assistant);
    const item = notification(assistant, referenceId, {
      type: 'sessionEnded',
      title: 'تم إلغاء جلسة التسميع',
      body: `ألغى ${student.fullName} جلسة التسميع`,
    });

    assert.deepEqual(await send(student, item), { created: 1 });
    const notices = await inbox(assistant);
    assert.equal(notices.length, 1);
    assert.equal(notices[0].fields.referenceId.stringValue, referenceId);
    assert.equal(notices[0].fields.senderUid.stringValue, student.uid);
    assert.equal(notices[0].fields.body.stringValue, item.body);
    assert.deepEqual(await inbox(student), []);
  });

  for (const { label, targetField, expectedRecipients } of [
    { label: 'a specific assistant', targetField: (uid) => ({ stringValue: uid }), expectedRecipients: [1] },
    { label: 'no target field', expectedRecipients: [0, 1] },
    { label: 'a null target', targetField: () => ({ nullValue: null }), expectedRecipients: [0, 1] },
  ]) {
    it(`routes request Push with ${label}`, async (t) => {
      const student = await user(t);
      const assistants = await Promise.all([
        user(t, { role: 'assistant' }),
        user(t, { role: 'assistant' }),
      ]);
      const assistantUids = assistants.map(({ uid }) => uid);
      await db.collection('users').doc(student.uid).update({ assistants: assistantUids });
      const tokens = assistantUids.map((uid) => `synthetic-token-${uid}`);
      await Promise.all(assistantUids.map(async (uid, index) => {
        const ref = db.collection('users').doc(uid).collection('fcmTokens').doc('test');
        t.after(() => ref.delete());
        await ref.set({ token: tokens[index], updatedAt: require('firebase-admin/firestore').FieldValue.serverTimestamp() });
      }));

      const request = db.collection('recitationRequests').doc();
      t.after(() => request.delete());
      const response = await clientRequest(student,
        `/recitationRequests/${request.id}?currentDocument.exists=false`, 'PATCH', {
          fields: {
            studentUid: { stringValue: student.uid },
            studentName: { stringValue: student.fullName },
            assistantUids: { arrayValue: { values: assistantUids.map((uid) => ({ stringValue: uid })) } },
            status: { stringValue: 'open' },
            totalPages: { integerValue: '1' },
            ...(targetField && { targetAssistantUid: targetField(assistantUids[1]) }),
          },
        });
      assert.equal(response.status, 200, 'Student creates the recitation request');

      const admin = require('../firebase_admin_compat');
      // Reuse the demo app and intercept FCM before loading the entry point.
      t.mock.method(admin, 'initializeApp', () => app);
      const messages = [];
      t.mock.method(admin, 'messaging', () => ({
        async sendEachForMulticast(message) {
          messages.push(message);
          return { successCount: message.tokens.length };
        },
      }));
      const { sendRecitationRequestPush } = require('../index');
      assert.deepEqual(await sendRecitationRequestPush.run(
        await request.get(), { params: { requestId: request.id } },
      ), { success: true });
      assert.deepEqual(messages.map(({ tokens }) => tokens), expectedRecipients.map((index) => [tokens[index]]));
      for (const { data } of messages) {
        assert.equal(data.type, 'directSessionRequest');
        assert.equal(data.referenceId, request.id);
      }
    });
  }

  it('delivers recitation and relationship inbox notices with their corresponding pushes', async (t) => {
    const student = await user(t);
    const assistant = await user(t);
    for (const account of [student, assistant]) {
      const ref = db.collection('users').doc(account.uid).collection('fcmTokens').doc('test');
      t.after(() => ref.delete());
      await ref.set({ token: `synthetic-token-${account.uid}`, updatedAt: require('firebase-admin/firestore').FieldValue.serverTimestamp() });
    }

    const admin = require('../firebase_admin_compat');
    t.mock.method(admin, 'initializeApp', () => app);
    const messages = [];
    t.mock.method(admin, 'messaging', () => ({
      async sendEachForMulticast(message) {
        messages.push(message);
        return { successCount: message.tokens.length };
      },
    }));
    const {
      sendRecitationRequestPush,
      sendRecitationAcceptancePush,
      sendStudentRequestPush,
      sendStudentRequestAcceptancePush,
    } = require('../index');
    const snapshot = (data) => ({ data: () => data });
    const recitation = {
      studentUid: student.uid, studentName: student.fullName,
      assistantUids: [assistant.uid], targetAssistantUid: assistant.uid,
      status: 'open', totalPages: 1,
    };
    const relationship = {
      studentUid: student.uid, studentName: student.fullName,
      assistantUid: assistant.uid, assistantName: assistant.fullName,
      initiatorUid: student.uid, type: 'relationship', status: 'pending',
    };
    const recitationAcceptance = {
      before: snapshot(recitation),
      after: snapshot({ ...recitation, pendingAcceptance: {
        assistantUid: assistant.uid,
        assistantName: assistant.fullName,
        acceptedAt: new Date(),
      } }),
    };
    const relationshipAcceptance = {
      before: snapshot(relationship),
      after: snapshot({ ...relationship, status: 'accepted' }),
    };
    const exercise = async (requestId) => {
      const context = { params: { requestId } };
      await sendRecitationRequestPush.run(snapshot(recitation), context);
      await sendRecitationAcceptancePush.run(recitationAcceptance, context);
      await sendStudentRequestPush.run(snapshot(relationship), context);
      await sendStudentRequestAcceptancePush.run(relationshipAcceptance, context);
    };
    const inboxWrites = (id) => db.collection('notifications').where('referenceId', '==', id).get();
    const requestId = `request-${randomUUID()}`;
    t.after(async () => {
      const rows = await inboxWrites(requestId);
      await Promise.all(rows.docs.map((doc) => doc.ref.delete()));
    });

    await exercise(requestId);
    assert.deepEqual(messages.map(({ data }) => data.type), [
      'directSessionRequest', 'sessionAccepted', 'relationshipRequest', 'relationshipAccepted',
    ]);
    await sendStudentRequestAcceptancePush.run(relationshipAcceptance, { params: { requestId } });
    assert.equal((await inboxWrites(requestId)).size, 4);
  });
}
