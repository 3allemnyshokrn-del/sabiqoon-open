'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const active = /^127\.0\.0\.1:\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST || '') &&
  process.env.GCLOUD_PROJECT === 'demo-alsheikh-hifz';

if (!active) {
  it('tests the inbox only on the isolated demo Firestore emulator', (t) => t.skip('Demo emulator required'));
} else {
  const functions = require('../index');
  const db = require('../firebase_admin_compat').firestore();
  const { Timestamp } = require('firebase-admin/firestore');
  const { randomUUID } = require('node:crypto');
  const triggerContext = (requestId) => ({ params: { requestId } });
  const authContext = (uid) => ({ auth: { uid, token: {} } });
  const notices = (id) => db.collection('notifications').where('referenceId', '==', id).get();

  async function setup(t) {
    const student = randomUUID();
    const assistant = randomUUID();
    const studentRef = db.collection('users').doc(student);
    const assistantRef = db.collection('users').doc(assistant);
    const records = [studentRef, assistantRef];
    const references = new Set();
    t.after(async () => {
      for (const id of references) {
        const rows = await notices(id);
        await Promise.all(rows.docs.map((doc) => doc.ref.delete()));
      }
      await Promise.all(records.map((ref) => ref.delete()));
    });
    await Promise.all([
      studentRef.set({ fullName: 'طالب', assistants: [] }),
      assistantRef.set({ fullName: 'مساعد', students: [] }),
    ]);
    const newRecitation = async (id = randomUUID()) => {
      references.add(id);
      const ref = db.collection('recitationRequests').doc(id);
      records.push(ref);
      await ref.set({
        studentUid: student, studentName: 'طالب', assistantUids: [assistant], targetAssistantUid: assistant,
        status: 'open', totalPages: 2, pendingAcceptance: null,
      });
      return ref;
    };
    return { student, assistant, newRecitation, records, references };
  }

  describe('Bell delivery from trusted recitation and relationship triggers', () => {
    it('deduplicates old create/claim calls against trigger delivery in either order', async (t) => {
      const { student, assistant, newRecitation } = await setup(t);
      const request = await newRecitation();
      const context = triggerContext(request.id);
      const before = await request.get();
      const legacyNotice = (senderUid, recipientUid, type) => functions.sendUserNotifications.run({
        notifications: [{
          recipientUid, type, title: 'طلب تسميع', body: 'بيانات الطلب', referenceId: request.id,
        }],
      }, authContext(senderUid));

      assert.equal((await legacyNotice(student, assistant, 'directSessionRequest')).created, 1);
      await functions.sendRecitationRequestPush.run(before, context);
      const first = (await notices(request.id)).docs[0];
      await first.ref.update({ status: 'read' });
      await functions.sendRecitationRequestPush.run(before, context);
      const requestNotice = await notices(request.id);
      assert.equal(requestNotice.size, 1);
      assert.equal(requestNotice.docs[0].data().status, 'read');
      assert.equal(requestNotice.docs[0].data().recipientUid, assistant);
      assert.equal((await request.get()).data().status, 'open');

      await request.update({
        pendingAcceptance: { assistantUid: assistant, assistantName: 'مساعد', acceptedAt: Timestamp.now() },
      });
      const change = { before, after: await request.get() };
      await functions.sendRecitationAcceptancePush.run(change, context);
      await functions.sendRecitationAcceptancePush.run(change, context);
      assert.equal((await legacyNotice(assistant, student, 'sessionAccepted')).created, 0);
      const rows = (await notices(request.id)).docs.map((doc) => doc.data());
      assert.deepEqual(rows.map(({ type }) => type).sort(), ['directSessionRequest', 'sessionAccepted']);
      assert.equal(rows.find(({ type }) => type === 'sessionAccepted').recipientUid, student);
    });

    it('keeps one relationship request and one acceptance on retry', async (t) => {
      const { student, assistant, records, references } = await setup(t);
      const result = await functions.createStudentRequest.run({
        type: 'relationship', assistantUid: assistant,
      }, authContext(student));
      const id = result.requestId;
      const ref = db.collection('studentRequests').doc(id);
      records.push(ref);
      references.add(id);
      const before = await ref.get();
      const context = triggerContext(id);
      await functions.sendStudentRequestPush.run(before, context);
      await functions.sendStudentRequestPush.run(before, context);
      assert.equal((await notices(id)).size, 1);
      await ref.update({ status: 'accepted' });
      const change = { before, after: await ref.get() };
      await functions.sendStudentRequestAcceptancePush.run(change, context);
      await functions.sendStudentRequestAcceptancePush.run(change, context);
      const rows = (await notices(id)).docs.map((doc) => doc.data());
      assert.deepEqual(rows.map(({ type }) => type).sort(), ['relationshipAccepted', 'relationshipRequest']);
      assert.equal(rows.find(({ type }) => type === 'relationshipAccepted').recipientUid, student);
    });
  });
}
