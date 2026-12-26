'use strict';

const {Timestamp} = require('firebase-admin/firestore');

const MESSAGE_PAGE_SIZE = 50;
const TERMINAL_STATUSES = new Set(['completed', 'rejected', 'cancelled']);
const ASSISTANT_RESPONSES = new Set(['none', 'accepted', 'rejected', 'rescheduled']);
const PLAN_TYPES = new Set(['memorization', 'reading']);
const PLAN_SELECTION_MODES = new Set(['none', 'scheduled', 'mixed', 'extra_only', 'manual']);
const TIMESTAMP_FIELDS = [
  'requestedAt', 'proposedTime', 'assistantProposedTime', 'startedAt', 'endedAt',
];
const NUMBER_FIELDS = ['partId', 'totalMistakes', 'criticalMistakes', 'currentBoardIndex'];
const SEGMENT_BOARD_FIELDS = new Set([
  'boardIds', 'reviewBoardIds', 'nearReviewBoardIds', 'reinforcementBoardIds',
  'extraNewBoardIds', 'extraReviewBoardIds', 'extraReadingBoardIds',
]);
const SESSION_FIELDS = new Set([
  ...TIMESTAMP_FIELDS, ...NUMBER_FIELDS,
  'studentUid', 'assistantUid', 'status', 'cancelledBy', 'message', 'notes',
  'boardDocId', 'assistantResponse', 'segments', 'completedBoardDocIds',
  'planType', 'planSelectionMode', 'planId', 'requestId', 'chatActivity',
]);

function validIdentifier(value) {
  return typeof value === 'string' && value.length > 0 && !value.includes('/') &&
    value !== '.' && value !== '..';
}

function isSegment(value) {
  return value && typeof value === 'object' && !Array.isArray(value) &&
    Number.isInteger(value.partId) && Object.entries(value).every(([field, fieldValue]) =>
      field === 'partId' || (SEGMENT_BOARD_FIELDS.has(field) &&
        Array.isArray(fieldValue) && fieldValue.every(Number.isInteger)));
}

function validateHistory(data, id, uid, roleField) {
  const isStudent = roleField === 'studentUid';
  const peer = data[isStudent ? 'assistantUid' : 'studentUid'];
  if (data[roleField] !== uid || !validIdentifier(peer) || peer === uid || id.includes(uid)) {
    return 'unverified-participants';
  }
  if (!TERMINAL_STATUSES.has(data.status)) return 'nonterminal-session';
  if (Object.keys(data).some((field) => !SESSION_FIELDS.has(field))) return 'unknown-session-fields';
  if ((data.notes != null && data.notes !== '') ||
      (data.message != null && data.message !== '' &&
        (!isStudent || data.requestId != null || typeof data.message !== 'string'))) {
    return 'ambiguous-session-text';
  }
  if (data.cancelledBy != null && data.cancelledBy !== uid && data.cancelledBy !== peer) {
    return 'unverified-cancellation';
  }
  const safeToRetain = (value) => validIdentifier(value) && !value.includes(uid);
  if (TIMESTAMP_FIELDS.some((field) => data[field] != null && !(data[field] instanceof Timestamp)) ||
      NUMBER_FIELDS.some((field) => data[field] != null && !Number.isInteger(data[field])) ||
      (data.boardDocId != null && !safeToRetain(data.boardDocId)) ||
      (data.planId != null && !isStudent && !safeToRetain(data.planId)) ||
      (data.assistantResponse != null && !ASSISTANT_RESPONSES.has(data.assistantResponse)) ||
      (data.planType != null && !PLAN_TYPES.has(data.planType)) ||
      (data.planSelectionMode != null && !PLAN_SELECTION_MODES.has(data.planSelectionMode)) ||
      (data.segments != null && (!Array.isArray(data.segments) || !data.segments.every(isSegment))) ||
      (data.completedBoardDocIds != null && (!Array.isArray(data.completedBoardDocIds) ||
        !data.completedBoardDocIds.every(safeToRetain)))) {
    return 'unverified-history-fields';
  }
  return null;
}

function redactSession(data, uid, roleField) {
  const history = {...data, [roleField]: ''};
  delete history.chatActivity;
  delete history.message;
  delete history.notes;
  delete history.requestId;
  if (roleField === 'studentUid') delete history.planId;
  if (history.cancelledBy === uid) delete history.cancelledBy;
  return history;
}

// Keep the conservative diagnostic API. A fenced worker can discard unsupported
// fields and close a live session, including one whose peer was deleted first.
async function advanceOrdinarySessionRedaction(db, uid, checkpoint = {stage: 'studentSessions'}, now) {
  if (!validIdentifier(uid)) throw new Error('Invalid account identifier.');
  const {stage} = checkpoint;
  if (stage === 'ordinarySessionsComplete') return checkpoint;
  if (stage !== 'studentSessions' && stage !== 'assistantSessions') {
    throw new Error('Invalid ordinary-session cleanup checkpoint.');
  }
  const roleField = stage === 'studentSessions' ? 'studentUid' : 'assistantUid';
  const sessions = db.collection('sessions').where(roleField, '==', uid).limit(1);

  return db.runTransaction(async (transaction) => {
    const matches = await transaction.get(sessions);
    const session = matches.docs[0];
    if (!session) return {stage: stage === 'studentSessions' ? 'assistantSessions' : 'ordinarySessionsComplete'};

    const data = session.data();
    if (now) {
      for (const key of Object.keys(data)) {
        if (!SESSION_FIELDS.has(key)) delete data[key];
      }
      if (!TERMINAL_STATUSES.has(data.status)) {
        data.status = 'cancelled';
        data.endedAt = Timestamp.fromMillis(now());
      }
      if (data.assistantUid === uid) data.assistantUid = '';
      if (data.studentUid === uid) data.studentUid = '';
      if (![data.studentUid, data.assistantUid].includes(data.cancelledBy)) delete data.cancelledBy;
    }
    const blocked = !now && validateHistory(data, session.id, uid, roleField);
    if (blocked) return {stage, blocked, sessionId: session.id};

    const messages = session.ref.collection('messages').where('senderUid', '==', uid).limit(MESSAGE_PAGE_SIZE);
    const targetMessages = await transaction.get(messages);
    if (targetMessages.empty) {
      transaction.set(session.ref, redactSession(data, uid, roleField));
    } else {
      if (!now && targetMessages.docs.some((message) => message.id.includes(uid) || message.data().senderUid !== uid)) {
        return {stage, blocked: 'unverified-message', sessionId: session.id};
      }
      for (const message of targetMessages.docs) {
        const {createdAt} = message.data();
        if (!now && !(createdAt instanceof Timestamp)) {
          // The chat orders by createdAt and expects a Timestamp. Unknown
          // records need review rather than writing a fabricated timestamp.
          return {stage, blocked: 'unverified-message-timestamp', sessionId: session.id};
        }
      }
      for (const message of targetMessages.docs) {
        transaction.set(message.ref, {
          senderUid: '', text: 'تم حذف الرسالة.', createdAt: message.data().createdAt instanceof Timestamp
            ? message.data().createdAt : message.createTime,
        });
      }
    }
    return {stage};
  });
}

module.exports = {advanceOrdinarySessionRedaction};
