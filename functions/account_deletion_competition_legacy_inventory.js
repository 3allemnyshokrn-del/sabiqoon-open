'use strict';

const {createHash} = require('node:crypto');
const {MAX_QURAN_PAGE} = require('./tadabbur_competition_domain');

const PAGE_SIZE = 25;
const MAX_TOKEN_BYTES = 8192;
const FIELD_PATHS = ['studentId', 'uid', 'competitionId', 'cycleId', 'pageNumber'];

function validSegment(value) {
  return typeof value === 'string' && value.length > 0 && value.isWellFormed() &&
    Buffer.byteLength(value) <= 1500 && value.trim() === value &&
    !/[\/\x00-\x1f\x7f]/.test(value) && !/^__.*__$/.test(value) &&
    value !== '.' && value !== '..';
}

function collectionFor({type, competitionId, cycleId, uid}) {
  if (type === 'competition-root' && competitionId === undefined &&
      cycleId === undefined && uid === undefined) {
    return ['', 'competitions'];
  }
  if (validSegment(competitionId)) {
    const competition = `competitions/${competitionId}`;
    if (cycleId === undefined && uid === undefined) {
      if (type === 'standard-cycle-root') return [competition, 'cycles'];
      if (type === 'tadabbur-cycle-root') return [competition, 'tadabburCycles'];
    }
    if (type === 'current-progress' && cycleId === undefined && uid === undefined) {
      return [competition, 'progress'];
    }
    if (validSegment(cycleId)) {
      if (type === 'prior-progress' && uid === undefined) {
        return [`${competition}/cycles/${cycleId}`, 'progress'];
      }
      const cycle = `${competition}/tadabburCycles/${cycleId}`;
      if (type === 'attempt-parent' && uid === undefined) return [cycle, 'attempts'];
      if (type === 'attempt-page' && validSegment(uid)) {
        return [`${cycle}/attempts/${uid}`, 'pages'];
      }
    }
  }
  throw new Error('Invalid competition inventory resource.');
}

function validToken(token) {
  return typeof token === 'string' && token.length > 0 &&
    Buffer.byteLength(token) <= MAX_TOKEN_BYTES && !/[\x00-\x1f\x7f]/.test(token);
}

function matchesString(fields, field, expected, required = false) {
  if (!Object.hasOwn(fields, field)) return !required;
  return fields[field]?.stringValue === expected;
}

function childResources(type, id, competitionId) {
  switch (type) {
    case 'competition-root':
      return [
        {type: 'current-progress', competitionId: id},
        {type: 'standard-cycle-root', competitionId: id},
        {type: 'tadabbur-cycle-root', competitionId: id},
      ];
    case 'standard-cycle-root':
      return [{type: 'prior-progress', competitionId, cycleId: id}];
    case 'tadabbur-cycle-root':
      return [{type: 'attempt-parent', competitionId, cycleId: id}];
    default:
      return null;
  }
}

function classify(document, id, resource) {
  const {type, competitionId, cycleId} = resource;
  const uid = type === 'attempt-page' ? resource.uid : id;
  const fields = document.fields ?? {};
  if (typeof fields !== 'object' || Array.isArray(fields) ||
      (document.createTime == null) !== (document.updateTime == null)) {
    return {state: 'conflict', reason: 'invalid-document-metadata'};
  }
  const parentExists = document.createTime != null;
  if (!parentExists && Object.keys(fields).length > 0) {
    return {state: 'conflict', reason: 'invalid-document-metadata'};
  }
  const nextResources = childResources(type, id, competitionId);
  if (nextResources !== null) {
    return {state: 'traverse-ancestor', parentExists, nextResources};
  }
  if (!parentExists) {
    return type === 'attempt-parent'
      ? {state: 'traverse-attempt-pages', parentExists: false}
      : {state: 'conflict', reason: 'missing-leaf-document'};
  }
  const isPage = type === 'attempt-page';
  if (!matchesString(fields, 'studentId', uid) || !matchesString(fields, 'uid', uid, isPage)) {
    return {state: 'conflict', reason: 'unverified-owner'};
  }
  if (!matchesString(fields, 'competitionId', competitionId, isPage)) {
    return {state: 'conflict', reason: 'unverified-competition'};
  }
  if (type === 'current-progress') {
    // This identifies the collection only. The stored cycle need not be active.
    if (Object.hasOwn(fields, 'cycleId') && !validSegment(fields.cycleId?.stringValue)) {
      return {state: 'conflict', reason: 'unverified-cycle'};
    }
  } else if (!matchesString(fields, 'cycleId', cycleId, isPage)) {
    return {state: 'conflict', reason: 'unverified-cycle'};
  }
  if (isPage) {
    const storedPage = fields.pageNumber?.integerValue;
    if (!/^[1-9][0-9]{0,2}$/.test(id) || Number(id) > MAX_QURAN_PAGE ||
        (storedPage !== id && storedPage !== Number(id))) {
      return {state: 'conflict', reason: 'unverified-page'};
    }
  }
  if (type === 'attempt-parent') return {state: 'traverse-attempt-pages', parentExists: true};
  return {state: 'candidate'};
}

// Read one known collection through the v1 FirestoreClient. The checkpoint and
// findings are private backfill inputs. A terminal page only exhausts this
// collection listing. Callers still need reconciliation and coverage checks.
async function inspectLegacyCompetitionInventoryPage({documentApi, databasePath}, input, cursor = null) {
  if (typeof databasePath !== 'string' || databasePath.length > 512 ||
      !/^projects\/[a-z0-9][a-z0-9-]*\/databases\/(?:\(default\)|[a-z0-9][a-z0-9-]*)$/.test(databasePath) ||
      typeof documentApi?.listDocuments !== 'function') {
    throw new Error('Invalid competition inventory database.');
  }
  const {type, competitionId, cycleId, uid} = input ?? {};
  const resource = {type, competitionId, cycleId, uid};
  const [parentPath, collectionId] = collectionFor(resource);
  const parent = parentPath ? `${databasePath}/documents/${parentPath}` : `${databasePath}/documents`;
  const collectionPath = parentPath ? `${parentPath}/${collectionId}` : collectionId;
  const prefix = `${parent}/${collectionId}/`;
  const scope = createHash('sha256').update(`inventory-v1:${prefix}`).digest('hex');
  if (cursor !== null && (cursor?.scope !== scope || !validToken(cursor?.token))) {
    throw new Error('Invalid competition inventory cursor.');
  }
  const pageToken = cursor?.token;
  const request = {
    parent,
    collectionId,
    pageSize: PAGE_SIZE,
    showMissing: true,
    mask: {fieldPaths: [...FIELD_PATHS]},
    ...(cursor === null ? {} : {pageToken}),
  };
  let result;
  try {
    result = await documentApi.listDocuments(request, {autoPaginate: false});
  } catch {
    throw new Error('Competition inventory listing failed.');
  }
  if (!Array.isArray(result) || !Array.isArray(result[0]) || result[0].length > PAGE_SIZE) {
    throw new Error('Invalid competition inventory page.');
  }
  const [documents, nextRequest] = result;
  const token = nextRequest?.pageToken;
  if (nextRequest !== null && (!validToken(token) || token === pageToken)) {
    throw new Error('Invalid competition inventory continuation.');
  }
  const seen = new Set();
  const findings = [];
  for (const document of documents) {
    const name = document?.name;
    const id = typeof name === 'string' && name.startsWith(prefix) ? name.slice(prefix.length) : '';
    if (!validSegment(id) || seen.has(id)) {
      throw new Error('Unexpected competition inventory document path.');
    }
    seen.add(id);
    findings.push({
      type,
      path: `${collectionPath}/${id}`,
      ...classify(document, id, resource),
    });
  }
  return {
    status: findings.some((finding) => finding.state === 'conflict') ? 'conflicts' : 'inspected',
    findings,
    nextCursor: nextRequest === null ? null : {scope, token},
  };
}

module.exports = {inspectLegacyCompetitionInventoryPage};
