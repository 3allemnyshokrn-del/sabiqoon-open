'use strict';

const {HttpsError} = require('firebase-functions/v1').https;
const {Timestamp, FieldValue} = require('firebase-admin/firestore');
const {inboxWrite} = require('./notification_inbox');
const {deletionFenceRef} = require('./account_deletion_fence');

async function changeAppointment(db, uid, input, now = Date.now) {
  if (!uid) throw new HttpsError('unauthenticated', 'Sign in first');
  const {requestId, action, at, original} = input || {};
  if (typeof requestId !== 'string' || !/^[\w-]{1,180}$/.test(requestId) ||
      !['propose', 'accept', 'cancel'].includes(action)) {
    throw new HttpsError('invalid-argument', 'Invalid appointment');
  }
  const ref = db.collection('recitationRequests').doc(requestId);
  await db.runTransaction(async tx => {
    const req = (await tx.get(ref)).data();
    const student = req?.studentUid;
    const assistant = req?.claimedBy;
    if (req?.status !== 'scheduled_accepted' || req.sessionId != null ||
        !student || !assistant || student === assistant ||
        uid !== (action === 'accept' ? student : assistant) ||
        !Array.isArray(req.assistantUids) || !req.assistantUids.includes(assistant) ||
        (req.targetAssistantUid && req.targetAssistantUid !== assistant)) {
      throw new HttpsError('permission-denied', 'Unavailable appointment');
    }
    const profile = (await tx.get(db.collection('users').doc(student))).data();
    if (!Array.isArray(profile?.assistants) || !profile.assistants.includes(assistant) ||
        (await tx.get(deletionFenceRef(db, student))).exists ||
        (await tx.get(deletionFenceRef(db, assistant))).exists) {
      throw new HttpsError('permission-denied', 'Unavailable relationship');
    }
    const time = now();
    if (!(req.scheduledAt instanceof Timestamp) || req.scheduledAt.toMillis() !== original ||
        original < time - 3600000) {
      throw new HttpsError('failed-precondition', 'Appointment changed');
    }
    if (action === 'cancel') {
      tx.update(ref, {status: 'cancelled', cancelledAt: FieldValue.serverTimestamp()});
      const cancelled = inboxWrite(db, {
        senderUid: uid, recipientUid: student, type: 'system', referenceId: requestId,
        title: 'تم إلغاء موعد التسميع', body: 'ألغى المساعد الموعد المحدد',
      }, ['recitation-cancelled', requestId], () => FieldValue.serverTimestamp());
      tx.set(cancelled.ref, cancelled.data);
      return;
    }
    if (!Number.isSafeInteger(at) || at <= time || at === original || at > time + 366 * 86400000) {
      throw new HttpsError('invalid-argument', 'Invalid time');
    }
    const proposal = req.assistantProposedTime;
    if (action === 'accept') {
      if (!(proposal instanceof Timestamp) || proposal.toMillis() !== at) {
        throw new HttpsError('failed-precondition', 'Proposal changed');
      }
      tx.update(ref, {scheduledAt: proposal, assistantProposedTime: FieldValue.delete()});
    } else {
      if (proposal instanceof Timestamp && proposal.toMillis() === at) return;
      tx.update(ref, {assistantProposedTime: Timestamp.fromMillis(at)});
    }
    // Update the original inbox entry. A retry never appends another row.
    const proposing = action === 'propose';
    const event = proposing ? ['recitation-accepted', requestId, assistant, 'scheduled']
      : ['recitation-request', requestId];
    const notice = inboxWrite(db, {
      senderUid: uid, recipientUid: proposing ? student : assistant,
      type: proposing ? 'sessionAccepted' : 'directSessionRequest',
      referenceId: requestId,
      title: proposing ? 'اقتراح موعد جديد' : 'تم تعديل الموعد',
      body: proposing ? 'راجع الموعد المقترح للتسميع' : 'وافق الطالب على الموعد المقترح',
    }, event, () => FieldValue.serverTimestamp());
    tx.set(notice.ref, notice.data);
  });
  return {ok: true};
}

module.exports = {changeAppointment};
