'use strict';

const {onDocumentCreated} = require('firebase-functions/v2/firestore');
const {Timestamp} = require('firebase-admin/firestore');

async function recordChatActivity(message) {
  const {senderUid, createdAt: at} = message.data();
  if (!senderUid || !(at instanceof Timestamp)) return;
  const session = message.ref.parent.parent;
  await session.firestore.runTransaction(async (tx) => {
    const data = (await tx.get(session)).data();
    // Competition rooms name the pair studentId/verifierId.
    if (data?.status !== 'active' ||
        ![data.studentUid ?? data.studentId, data.assistantUid ?? data.verifierId]
          .includes(senderUid)) return;
    // Trigger deliveries can repeat or arrive out of commit order.
    const last = data.chatActivity?.at;
    if (last instanceof Timestamp && last.valueOf() >= at.valueOf()) return;
    tx.update(session, {chatActivity: {senderUid, at}});
  });
}

exports.recordChatActivity = recordChatActivity;
const onChatMessage = (document) => onDocumentCreated({
  document,
  region: 'us-central1',
  retry: true,
}, (event) => recordChatActivity(event.data));
exports.markSessionChatActivity =
    onChatMessage('sessions/{sessionId}/messages/{messageId}');
exports.markCompetitionChatActivity = onChatMessage(
    'competitions/{competitionId}/sessions/{sessionId}/messages/{messageId}');
