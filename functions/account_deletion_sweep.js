'use strict';

const {createHash, createHmac} = require('node:crypto');
const {isDeepStrictEqual} = require('node:util');
const {FieldPath, FieldValue, Timestamp} = require('firebase-admin/firestore');

const PAGE = 50;
const ERASE = Symbol('delete');
const NAME = 'حساب محذوف';
const without = (items, uid) => (items || []).filter(item => item !== uid);

// Scan only when the identifier lives in a document key or inside a list of
// maps. Use a path cursor so even a page with no matches makes progress.
async function page(db, query, cursor, transform) {
  query = query.orderBy(FieldPath.documentId());
  if (cursor) query = query.startAfter(db.doc(cursor));
  const snap = await query.limit(PAGE).get();
  const batch = db.batch();
  let changed = false;
  for (const doc of snap.docs) {
    const patch = transform(doc.data(), doc);
    if (!patch) continue;
    const guard = {lastUpdateTime: doc.updateTime};
    if (patch === ERASE) batch.delete(doc.ref, guard);
    else batch.update(doc.ref, patch, guard);
    changed = true;
  }
  if (changed) await batch.commit();
  return snap.size === PAGE ? snap.docs.at(-1).ref.path : null;
}

function recitation(data, uid, now) {
  if (data.studentUid === uid) return ERASE;
  const candidates = without(data.assistantUids, uid);
  const targeted = data.targetAssistantUid === uid;
  const claimed = data.claimedBy === uid;
  const pending = data.pendingAcceptance?.assistantUid === uid;
  const queue = data.queuedAcceptances || [];
  if (!targeted && !claimed && !pending && !data.assistantUids?.includes(uid) &&
      !queue.some(entry => entry.assistantUid === uid)) return;
  if (!candidates.length) return ERASE;
  const patch = {assistantUids: candidates,
    queuedAcceptances: queue.filter(entry => entry.assistantUid !== uid)};
  if (targeted) patch.targetAssistantUid = null;
  if (targeted && data.isRecurring) patch.isRecurring = false;
  if (claimed) {
    Object.assign(patch, {claimedBy: null, assistantName: FieldValue.delete(),
      assistantProposedTime: FieldValue.delete(), sessionId: null, isRecurring: false});
    if (['scheduled_accepted', 'claimed'].includes(data.status)) patch.status = 'open';
  }
  if (pending) {
    patch.queuedAcceptances = patch.queuedAcceptances.filter(entry =>
      candidates.includes(entry.assistantUid) &&
      (targeted || !data.targetAssistantUid || data.targetAssistantUid === entry.assistantUid));
    const next = patch.queuedAcceptances.shift();
    patch.pendingAcceptance = next ? {...next, expiresAt: Timestamp.fromMillis(now() + 300000)} : null;
  }
  return patch;
}

function isQuota(key, uid) {
  if (key === 's_' + uid) return true;
  if (!/_\d{8}$/.test(key)) return false;
  const parties = key.slice(2, -9);
  // Pair keys join two IDs with '_'. Skip ambiguous ones: they expire with the day.
  if (key.startsWith('p_')) return parties.split('_').length === 2 && parties.split('_').includes(uid);
  return /^[nr]_/.test(key) && parties === uid;
}

const owned = {
  profileUsernames: ['uid'], feedbacks: ['userId'], appeals: ['studentUid'],
  sessionChatReports: ['reporterUid', 'senderUid'], sessionQualityRecords: ['studentUid'],
  studentRequests: ['studentUid', 'assistantUid', 'initiatorUid'],
  client_incidents: ['uid', 'userId'], ai_gateway_events: ['uid', 'userId'],
};
const peerRecords = ['evaluations', 'recitation_history', 'memorizationProgressEvents',
  'extraAchievements', 'mistakes'];

// Older apps stored feedback images flat; only the document records the owner.
function flatFeedbackImage(url, bucketName) {
  const match = /\/b\/([^/]+)\/o\/([^?#]+)/.exec(typeof url === 'string' ? url : '');
  if (!match || (bucketName && match[1] !== bucketName)) return;
  const path = decodeURIComponent(match[2]);
  return /^feedbacks\/[^/]+$/.test(path) ? path : undefined;
}

async function advanceShared({db, now, bucket}, uid, cp) {
  const stages = {};
  const add = (name, query, action = () => ERASE) => {
    stages[name] = () => page(db, query, cp.cursor, action);
  };
  // Must run before the feedback documents (the only ownership proof) are erased.
  stages.feedbackFiles = async () => {
    const paths = [];
    const cursor = await page(db, db.collection('feedbacks').where('userId', '==', uid), cp.cursor,
      data => { paths.push(flatFeedbackImage(data.imageUrl, bucket.name)); });
    await Promise.all(paths.filter(Boolean)
      .map(path => bucket.file(path).delete({ignoreNotFound: true})));
    return cursor;
  };
  for (const [collection, fields] of Object.entries(owned)) {
    for (const field of fields) add(collection + '.' + field, db.collection(collection).where(field, '==', uid));
  }
  add('resolve', db.collection('appeals').where('resolvedBy', '==', uid),
    () => ({resolvedBy: '', resolvedByName: FieldValue.delete()}));
  // A peer's record stays; only the deleted recorder is removed.
  add('recorder', db.collection('sessionQualityRecords').where('recordedBy', '==', uid),
    () => ({recordedBy: ''}));
  add('students', db.collection('users').where('students', 'array-contains', uid),
    () => ({students: FieldValue.arrayRemove(uid)}));
  add('blocks', db.collectionGroup('blockedUsers'), (_, doc) =>
    doc.id === uid && /^users\/[^/]+\/blockedUsers\//.test(doc.ref.path) && ERASE);
  add('quota', db.collection('socialQuotas'), (_, doc) => isQuota(doc.id, uid) && ERASE);
  add('requests', db.collection('recitationRequests'), data => recitation(data, uid, now));
  for (const field of ['senderUid', 'recipientUid', 'studentUid', 'assistantUid', 'referenceId']) {
    add('notifications.' + field, db.collectionGroup('notifications').where(field, '==', uid));
  }
  for (const group of peerRecords) {
    add(group, db.collectionGroup(group).where('assistantUid', '==', uid), (data, doc) => {
      if (!doc.ref.path.startsWith('students/')) return;
      return {assistantUid: '', ...('assistantName' in data && {assistantName: ''})};
    });
  }
  add('messages', db.collectionGroup('messages').where('senderUid', '==', uid), (data, doc) => {
    if (doc.ref.path.startsWith('competitions/')) return ERASE;
    if (!doc.ref.path.startsWith('sessions/')) return;
    return {senderUid: '', text: 'تم حذف الرسالة.',
      createdAt: data.createdAt instanceof Timestamp ? data.createdAt : doc.createTime,
      ...Object.fromEntries(Object.keys(data).filter(key => !['senderUid', 'text', 'createdAt'].includes(key))
        .map(key => [key, FieldValue.delete()]))};
  });
  add('receipts', db.collectionGroup('reactivationRequests').where('actor', '==', uid));
  add('invites', db.collectionGroup('invitations').where('invitedUid', '==', uid));
  add('oldEntries', db.collection('accountDeletionLocators').doc(uid).collection('entries'));
  stages.keys = async () => {
    const hash = createHash('sha256').update(uid).digest('hex');
    const batch = db.batch();
    for (const scope of ['avatar', 'feedback', 'ai', 'session_chat_report']) {
      batch.delete(db.collection('serverRateLimits').doc(scope + '_' + hash));
    }
    batch.delete(db.collection('appealLocks').doc(uid));
    batch.delete(db.collection('accountDeletionLocators').doc(uid));
    await batch.commit();
  };
  const names = Object.keys(stages);
  const key = cp.key ?? names[0];
  if (!Object.hasOwn(stages, key)) throw new Error('Unknown shared cleanup stage');
  const cursor = await stages[key]();
  if (cursor) return {...cp, key, cursor};
  const next = names[names.indexOf(key) + 1];
  return next ? {stage: 'shared', key: next} : {stage: 'sessions'};
}

// The request's private random seed makes retries and both passes agree.
// No mapping or seed survives completion.
function anonymousId(secret, competition) {
  return 'deleted-' + createHmac('sha256', secret).update(competition).digest('hex').slice(0, 32);
}

// The live leaderboard's last tie breaker is the document ID. When the
// random ID would cross a tied neighbour, select a prefix between the two
// neighbours. Never embed an account ID in the replacement.
async function orderedAlias(doc, random) {
  const data = doc.data();
  if (!data.cycleId || !(data.rankTieAt instanceof Timestamp) ||
      !Number.isFinite(data.rankScore) || !Number.isFinite(data.completedCount)) return random;
  const board = doc.ref.parent.where('cycleId', '==', data.cycleId)
    .orderBy('rankScore', 'desc').orderBy('completedCount', 'desc').orderBy('rankTieAt');
  const tied = other => other && other.get('rankScore') === data.rankScore &&
    other.get('completedCount') === data.completedCount && data.rankTieAt.isEqual(other.get('rankTieAt'));
  const [before, after] = await Promise.all([
    board.endBefore(doc).limitToLast(1).get(), board.startAfter(doc).limit(1).get(),
  ]);
  const low = tied(before.docs[0]) ? before.docs[0].id : '';
  const high = tied(after.docs[0]) ? after.docs[0].id : '\uffff';
  if (low < random && random < high) return random;
  for (let i = 0; i < 128; i++) {
    const prefix = low.slice(0, i);
    const choices = [...'!-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz~']
      .map(c => prefix + c + '-' + random)
      .filter(id => low < id && id < high && !id.includes(doc.id) && (!low || !id.includes(low)));
    if (choices.length) return choices[parseInt(random.slice(-4), 16) % choices.length];
  }
  // Exact ties have no meaningful order; never strand a half-erased account.
  return random;
}

const personal = /avatar|photo|picture|email|phone|contact|username|message|notes?|comment|bio|freeText|^text$|^description$|^profile$/i;
const names = /^(?:display|full|student|participant|user)?name$/i;
const identityFields = ['uid', 'studentId', 'studentUid', 'userId', 'userUid', 'participantId', 'participantUid'];
function anonymize(value, uid, alias, own = false) {
  if (value === uid) return alias;
  if (Array.isArray(value)) return value.map(item => anonymize(item, uid, alias));
  if (!value || Object.getPrototypeOf(value) !== Object.prototype) return value;
  const subject = own || value.id === uid || identityFields.some(key => value[key] === uid);
  const result = [];
  for (const [key, item] of Object.entries(value)) {
    if (subject && personal.test(key)) continue;
    if (subject && names.test(key)) result.push([key, NAME]);
    else result.push([key === uid ? alias : key, anonymize(item, uid, alias, key === uid)]);
  }
  if (subject) result.push(['displayName', NAME]);
  return Object.fromEntries(result);
}

function competitionRoot(data, uid, alias, now) {
  const owned = data.creatorId === uid;
  const next = {...data};
  for (const field of ['participants', 'allowedUids', 'invitedUids', 'assistantUids', 'participantIds',
    'allowedParticipants', 'invitedParticipants', 'allowedStudentIds', 'assistants']) {
    if (!Array.isArray(data[field]) || !data[field].includes(uid)) continue;
    next[field] = without(data[field], uid);
    if (field === 'participants') next.participantsCount = next.participants.length;
  }
  if (data.designatedAssistantId === uid) next.designatedAssistantId = null;
  if (owned) {
    next.creatorName = NAME;
    for (const key of Object.keys(next)) {
      if (personal.test(key)) delete next[key];
    }
    if (data.status === 'active' || data.status === 'finalizing') {
      // isRewarded stays unset so an admin can still honour the winners.
      next.status = 'completed';
      next.endDate = Timestamp.fromMillis(Math.min(now(), data.endDate?.toMillis?.() ?? Infinity));
    }
    next.autoExtend = false;
    delete next.recurrenceType;
    delete next.recurrenceTimeZone;
    delete next.recurrenceCycleKey;
    delete next.renewalState;
  }
  return anonymize(next, uid, alias);
}

function competitionSession(data, uid, now) {
  const roles = ['studentId', 'verifierId', 'studentUid', 'assistantUid', 'targetPeerUid', 'targetAssistantUid'];
  if (!roles.some(key => data[key] === uid) && data.cancelledBy !== uid) return data;
  const next = {...data};
  for (const key of roles) if (next[key] === uid) next[key] = '';
  for (const key of Object.keys(next)) {
    if (personal.test(key) || /Name$/.test(key) || ['requestId', 'chatActivity'].includes(key) ||
        next[key] === uid) delete next[key];
  }
  if (!['completed', 'cancelled', 'rejected'].includes(next.status)) {
    next.status = 'cancelled';
    next.endedAt = Timestamp.fromMillis(now());
  }
  return anonymize(next, uid, '');
}

// Collection-group document-ID cursors include descendants of missing parents.
// Only the explicitly recognized competition paths are allowed to change.
const paths = {
  // Move live rows first. Their anonymous suffix lets all later snapshots
  // reuse the same order-preserving alias without storing the old identity.
  live: /^competitions\/[^/]+\/progress\/[^/]+$/,
  competitions: /^competitions\/[^/]+$/,
  cycles: /^competitions\/[^/]+\/cycles\/[^/]+$/,
  history: /^competitions\/[^/]+\/history\/[^/]+$/,
  progress: /^competitions\/[^/]+\/cycles\/[^/]+\/progress\/[^/]+$/,
  participants: /^competitions\/[^/]+\/(?:cycles\/[^/]+\/)?participants\/[^/]+$/,
  winners: /^competitions\/[^/]+\/(?:cycles\/[^/]+\/)?winners\/[^/]+$/,
  rankings: /^competitions\/[^/]+\/(?:cycles\/[^/]+\/)?rankings\/[^/]+$/,
  sessions: /^competitions\/[^/]+\/sessions\/[^/]+$/,
  attempts: /^competitions\/[^/]+\/tadabburCycles\/[^/]+\/attempts\/[^/]+$/,
  pages: /^competitions\/[^/]+\/tadabburCycles\/[^/]+\/attempts\/[^/]+\/pages\/[^/]+$/,
};

async function advanceCompetitions({db, now}, {uid, secret, checkpoint}) {
  const {key = 'live', cursor} = checkpoint;
  if (!Object.hasOwn(paths, key)) throw new Error('Unknown competition cleanup stage');
  let query = (key === 'competitions' ? db.collection(key) : db.collectionGroup(key === 'live' ? 'progress' : key))
    .orderBy(FieldPath.documentId());
  if (cursor) query = query.startAfter(db.doc(cursor));
  const limit = key === 'live' ? 15 : 25;
  const docs = (await query.limit(limit).get()).docs;
  const batch = db.batch();
  let changed = false;
  for (const doc of docs) {
    const path = doc.ref.path;
    if (!paths[key].test(path)) continue;
    const parts = path.split('/');
    const random = anonymousId(secret, parts[1]);
    const data = doc.data();
    const guard = {lastUpdateTime: doc.updateTime};
    if (key === 'pages' || key === 'attempts') {
      if (parts[5] !== uid) continue;
      if (data.uid && data.uid !== uid) throw new Error('conflicting attempt owner');
      batch.delete(doc.ref, guard);
    } else {
      const move = ['live', 'participants', 'progress', 'winners', 'rankings'].includes(key) && doc.id === uid;
      if (move && identityFields.some(field => data[field] && data[field] !== uid)) {
        throw new Error('conflicting result owner');
      }
      if (!move && !JSON.stringify(data).includes(JSON.stringify(uid))) continue;
      let alias = random;
      if (key === 'live' && move) {
        alias = await orderedAlias(doc, random);
      } else if (key !== 'sessions') {
        const tied = await db.collection('competitions').doc(parts[1]).collection('progress')
          .where('anonymousSuffix', '==', random).limit(1).get();
        if (!tied.empty) alias = tied.docs[0].id;
      }
      const next = key === 'competitions' ? competitionRoot(data, uid, alias, now) :
        key === 'sessions' ? competitionSession(data, uid, now) : anonymize(data, uid, alias, move);
      if (move) {
        if (key === 'live' && alias !== random) next.anonymousSuffix = random;
        batch.create(doc.ref.parent.doc(alias), next);
        batch.delete(doc.ref, guard);
      } else {
        if (isDeepStrictEqual(data, next)) continue;
        const patch = {};
        for (const field of new Set([...Object.keys(data), ...Object.keys(next)])) {
          if (!isDeepStrictEqual(data[field], next[field])) {
            patch[field] = Object.hasOwn(next, field) ? next[field] : FieldValue.delete();
          }
        }
        batch.update(doc.ref, patch, guard);
      }
    }
    changed = true;
  }
  if (changed) await batch.commit();
  if (docs.length === limit) return {stage: 'competitions', key, cursor: docs.at(-1).ref.path};
  const groups = Object.keys(paths);
  const next = groups[groups.indexOf(key) + 1];
  return next ? {stage: 'competitions', key: next} : {stage: 'private'};
}

module.exports = {advanceShared, advanceCompetitions};
