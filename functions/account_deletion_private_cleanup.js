'use strict';

const PAGE_SIZE = 50;
const LEGACY_AVATAR_EXTENSIONS = ['jpg', 'jpeg', 'png', 'webp', 'gif'];
const STAGES = [
  'assistantMirrors', 'receivedNotifications', 'studyPlans',
  'avatars', 'legacyAvatars', 'feedbackImages', 'studentTree', 'userTree',
  'publicProfile',
];

function validPathSegment(value) {
  return typeof value === 'string' && value.length > 0 && value !== '.' &&
    value !== '..' && !value.includes('/') && !/^__.*__$/.test(value);
}

async function removeMatchingDocuments(deps, collection, field, operator, uid, removeMirror) {
  const documents = await deps.db.collection(collection).where(field, operator, uid)
    .limit(PAGE_SIZE).get();
  if (documents.empty) return true;

  const batch = deps.db.batch();
  for (const document of documents.docs) {
    const precondition = {lastUpdateTime: document.updateTime};
    if (removeMirror) {
      batch.update(document.ref, {[field]: deps.arrayRemove(uid)}, precondition);
    } else {
      batch.delete(document.ref, precondition);
    }
  }
  await batch.commit();
  return false;
}

async function removeStoragePage(bucket, prefix) {
  const [files, nextPage] = await bucket.getFiles({
    prefix, maxResults: PAGE_SIZE, autoPaginate: false,
  });
  if (files.length === 0 && nextPage) throw new Error('Storage listing returned an empty partial page.');
  for (const file of files) {
    if (!file.name.startsWith(prefix)) throw new Error('Storage listing escaped the account prefix.');
  }
  await Promise.all(files.map((file) => file.delete({ignoreNotFound: true})));
  return files.length === 0;
}

async function advanceTree(deps, root, cursor) {
  const path = cursor ?? root;
  const segments = path.split('/');
  if ((path !== root && !path.startsWith(`${root}/`)) ||
      segments.length % 2 !== 0 || !segments.every(validPathSegment)) {
    throw new Error('Account cleanup checkpoint escaped its document tree.');
  }

  // The v1 ListDocuments API supports showMissing, including orphaned paths
  // whose parent was removed by previous clients without recursive deletion.
  const parent = `${deps.databasePath}/documents/${path}`;
  const [collections, nextCollectionPage] = await deps.documentApi.listCollectionIds({
    parent, pageSize: 1,
  }, {autoPaginate: false});
  if (collections.length === 0) {
    if (nextCollectionPage) throw new Error('Collection listing returned an empty partial page.');
    await deps.db.doc(path).delete();
    return path === root ? null : segments.slice(0, -2).join('/');
  }

  const [collectionId] = collections;
  if (!validPathSegment(collectionId)) throw new Error('Invalid child collection returned by Firestore.');
  const [children] = await deps.documentApi.listDocuments({
    parent, collectionId, pageSize: 1, showMissing: true,
  }, {autoPaginate: false});
  const prefix = `${parent}/${collectionId}/`;
  const childName = children[0]?.name;
  if (!childName?.startsWith(prefix) || !validPathSegment(childName.slice(prefix.length))) {
    // Refuse to delete the parent when the listing is inconsistent.
    throw new Error('Unable to confirm the next child document.');
  }
  return `${path}/${collectionId}/${childName.slice(prefix.length)}`;
}

// The caller holds the lease and persists each successful checkpoint.
async function advancePrivateAccountCleanup(deps, uid, checkpoint = {stage: STAGES[0]}) {
  if (!validPathSegment(uid)) throw new Error('Invalid account identifier.');
  const {stage, cursor} = checkpoint;
  if (stage === 'privateCleanupComplete') return checkpoint;
  const stageIndex = STAGES.indexOf(stage);
  if (stageIndex < 0 || (cursor !== undefined && typeof cursor !== 'string')) {
    throw new Error('Invalid account cleanup checkpoint.');
  }

  let done = true;
  switch (stage) {
    case 'assistantMirrors':
      done = await removeMatchingDocuments(deps, 'users', 'assistants', 'array-contains', uid, true);
      break;
    case 'receivedNotifications':
      done = await removeMatchingDocuments(deps, 'notifications', 'recipientUid', '==', uid, false);
      break;
    case 'studyPlans':
      done = await removeMatchingDocuments(deps, 'studyPlans', 'studentUid', '==', uid, false);
      break;
    case 'avatars':
      done = await removeStoragePage(deps.bucket, `users/avatars/${uid}/`);
      break;
    case 'legacyAvatars':
      await Promise.all(LEGACY_AVATAR_EXTENSIONS.map((extension) => deps.bucket
        .file(`users/avatars/${uid}.${extension}`).delete({ignoreNotFound: true})));
      break;
    case 'feedbackImages':
      done = await removeStoragePage(deps.bucket, `feedbacks/${uid}/`);
      break;
    case 'studentTree':
    case 'userTree': {
      const collection = stage === 'studentTree' ? 'students' : 'users';
      const nextPath = await advanceTree(deps, `${collection}/${uid}`, cursor);
      if (nextPath !== null) return {stage, cursor: nextPath};
      break;
    }
    case 'publicProfile':
      await deps.db.doc(`publicProfiles/${uid}`).delete();
      break;
  }

  if (!done) return {stage};
  return {stage: STAGES[stageIndex + 1] ?? 'privateCleanupComplete'};
}

module.exports = {advancePrivateAccountCleanup};
