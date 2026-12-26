'use strict';

const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {test} = require('node:test');
const {advancePrivateAccountCleanup} = require('../account_deletion_private_cleanup');

const UID = 'synthetic';
const DATABASE_PATH = 'projects/demo-alsheikh-hifz/databases/(default)';
const DOCUMENT_PREFIX = `${DATABASE_PATH}/documents/`;

function createHarness(entries, objectNames = []) {
  const documents = new Map(Object.entries(entries));
  const objects = new Set(objectNames);
  const batchSizes = [];
  let failCommit = false;
  const ref = (path) => ({path, delete: async () => documents.delete(path)});

  const db = {
    doc: ref,
    collection(collection) {
      return {
        where(field, operator, value) {
          return {
            limit(limit) {
              assert.equal(limit, 50);
              return {async get() {
                const docs = [...documents]
                  .filter(([path, record]) => {
                    if (path.split('/').length !== 2 || !path.startsWith(`${collection}/`)) return false;
                    return operator === '==' ? record[field] === value : record[field]?.includes(value);
                  })
                  .slice(0, limit)
                  .map(([path]) => ({ref: ref(path), updateTime: 'currentVersion'}));
                return {docs, empty: docs.length === 0};
              }};
            },
          };
        },
      };
    },
    batch() {
      const operations = [];
      return {
        delete(document, precondition) {
          assert.deepEqual(precondition, {lastUpdateTime: 'currentVersion'});
          operations.push(() => documents.delete(document.path));
        },
        update(document, changes, precondition) {
          assert.deepEqual(precondition, {lastUpdateTime: 'currentVersion'});
          operations.push(() => {
            const record = documents.get(document.path);
            for (const [field, value] of Object.entries(changes)) {
              record[field] = record[field].filter((item) => item !== value.remove);
            }
          });
        },
        async commit() {
          if (failCommit) throw new Error('Synthetic commit failure');
          batchSizes.push(operations.length);
          for (const operation of operations) operation();
        },
      };
    },
  };

  function descendants(parent) {
    assert.ok(parent.startsWith(DOCUMENT_PREFIX));
    const path = parent.slice(DOCUMENT_PREFIX.length);
    return [...documents.keys()].filter((key) => key.startsWith(`${path}/`))
      .map((key) => key.slice(path.length + 1).split('/'));
  }

  const documentApi = {
    async listCollectionIds({parent, pageSize}, settings) {
      assert.equal(pageSize, 1);
      assert.equal(settings.autoPaginate, false);
      return [descendants(parent).slice(0, pageSize).map(([collection]) => collection)];
    },
    async listDocuments({parent, collectionId, pageSize, showMissing}, settings) {
      assert.equal(pageSize, 1);
      assert.equal(settings.autoPaginate, false);
      assert.equal(showMissing, true);
      return [descendants(parent).filter(([collection]) => collection === collectionId)
        .slice(0, pageSize)
        .map(([collection, id]) => ({name: `${parent}/${collection}/${id}`}))];
    },
  };

  function file(name) {
    return {name, async delete(options) {
      assert.equal(options.ignoreNotFound, true);
      objects.delete(name);
    }};
  }

  const bucket = {
    file,
    async getFiles({prefix, maxResults, autoPaginate}) {
      assert.equal(maxResults, 50);
      assert.equal(autoPaginate, false);
      return [[...objects].filter((name) => name.startsWith(prefix)).slice(0, maxResults).map(file)];
    },
  };

  return {
    documents, objects, batchSizes,
    deps: {db, documentApi, bucket, databasePath: DATABASE_PATH, arrayRemove: (remove) => ({remove})},
    setCommitFailure(value) { failCommit = value; },
  };
}

test('removes only account-owned data and reverse references across bounded pages', async () => {
  const mirrors = Object.fromEntries(Array.from({length: 51}, (_, index) =>
    [`users/peer${index}`, {assistants: [UID, 'keep'], students: ['peer-student']}],
  ));
  const avatars = Array.from({length: 51}, (_, index) => `users/avatars/${UID}/${index}.png`);
  const {deps, documents, objects, batchSizes} = createHarness({
    ...mirrors,
    [`users/${UID}`]: {},
    [`users/${UID}/settings/prefs`]: {},
    [`users/${UID}/fcmTokens/install`]: {},
    [`users/${UID}/notifications/legacy`]: {},
    [`students/${UID}/evaluations/orphan/recitation_history/daily`]: {},
    [`students/${UID}/evaluations/orphan/mistakes/m1`]: {},
    [`students/${UID}/readingStats/thisMonth`]: {},
    'students/participant/readingStats/thisMonth': {},
    'users/assistant': {students: [UID, 'keep']},
    [`publicProfiles/${UID}`]: {},
    'publicProfiles/peer': {},
    'notifications/received': {recipientUid: UID},
    'notifications/sent': {recipientUid: 'peer', senderUid: UID},
    'studyPlans/own': {studentUid: UID},
    'studyPlans/peer': {studentUid: 'peer', assistantUid: UID},
  }, [...avatars, `users/avatars/${UID}.gif`, `feedbacks/${UID}/image.png`,
    `users/avatars/${UID}-other/avatar.png`, `users/avatars/${UID}.gif.backup`,
    'feedbacks/legacy.png']);

  let checkpoint;
  for (let step = 0; step < 100; step++) {
    checkpoint = await advancePrivateAccountCleanup(deps, UID, checkpoint);
    checkpoint = JSON.parse(JSON.stringify(checkpoint));
    if (checkpoint.stage === 'privateCleanupComplete') break;
  }
  assert.deepEqual(checkpoint, {stage: 'privateCleanupComplete'});
  assert.deepEqual(await advancePrivateAccountCleanup(deps, UID, checkpoint), checkpoint);
  assert.equal([...documents.keys()].some((path) => path.split('/')[1] === UID), false);
  assert.deepEqual(batchSizes.slice(0, 2), [50, 1]);
  assert.deepEqual(documents.get('users/peer1'), {assistants: ['keep'], students: ['peer-student']});
  // The legacy students mirror is no longer read or cleaned by account deletion.
  assert.deepEqual(documents.get('users/assistant'), {students: [UID, 'keep']});
  assert.equal(documents.has('students/participant/readingStats/thisMonth'), true);
  assert.equal(documents.has('publicProfiles/peer'), true);
  assert.equal(documents.has('notifications/received'), false);
  assert.equal(documents.has('notifications/sent'), true);
  assert.equal(documents.has('studyPlans/own'), false);
  assert.equal(documents.has('studyPlans/peer'), true);
  assert.deepEqual([...objects], [
    `users/avatars/${UID}-other/avatar.png`, `users/avatars/${UID}.gif.backup`, 'feedbacks/legacy.png',
  ]);
});

test('failures leave the same checkpoint retryable and repeating deletion is safe', async () => {
  const {deps, setCommitFailure, documents} = createHarness({'studyPlans/own': {studentUid: UID}});
  const checkpoint = {stage: 'studyPlans'};
  setCommitFailure(true);
  await assert.rejects(advancePrivateAccountCleanup(deps, UID, checkpoint), /commit failure/);
  assert.equal(documents.has('studyPlans/own'), true);
  setCommitFailure(false);
  assert.deepEqual(await advancePrivateAccountCleanup(deps, UID, checkpoint), checkpoint);
  assert.deepEqual(await advancePrivateAccountCleanup(deps, UID, checkpoint), {stage: 'avatars'});
});

test('rejects paths outside the account tree and unexpected listing results', async () => {
  const {deps, documents} = createHarness({'students/peer': {}, [`students/${UID}/readingStats/a`]: {}});
  await assert.rejects(advancePrivateAccountCleanup(deps, 'uid/other'), /Invalid account/);
  await assert.rejects(advancePrivateAccountCleanup(deps, UID, {
    stage: 'studentTree', cursor: 'students/peer',
  }), /escaped its document tree/);
  deps.documentApi.listDocuments = async () => [[{name: `${DOCUMENT_PREFIX}students/peer`}]];
  await assert.rejects(advancePrivateAccountCleanup(deps, UID, {stage: 'studentTree'}), /next child/);
  assert.equal(documents.has('students/peer'), true);
  assert.equal(documents.has(`students/${UID}/readingStats/a`), true);
});

const emulatorHost = process.env.FIRESTORE_EMULATOR_HOST ?? '';
const emulatorActive = /^127\.0\.0\.1:\d+$/.test(emulatorHost) &&
  process.env.GCLOUD_PROJECT === 'demo-alsheikh-hifz';

test('v1 ShowMissing traverses an orphaned account branch in the local emulator', {
  skip: emulatorActive ? false : 'Requires the local demo Firestore emulator.',
}, async () => {
  const {credentials} = require('@grpc/grpc-js');
  const {Firestore, v1} = require('@google-cloud/firestore');
  const projectId = 'demo-alsheikh-hifz';
  const db = new Firestore({projectId});
  const client = new v1.FirestoreClient({
    servicePath: '127.0.0.1', port: Number(emulatorHost.split(':')[1]),
    sslCreds: credentials.createInsecure(), projectId,
  });
  // Match the high-level SDK's emulator-only Admin authorization header.
  const emulatorAdminOptions = {otherArgs: {headers: {Authorization: 'Bearer owner'}}};
  const documentApi = {
    listCollectionIds: (request, options) => client.listCollectionIds(request, {
      ...options, ...emulatorAdminOptions,
    }),
    listDocuments: (request, options) => client.listDocuments(request, {
      ...options, ...emulatorAdminOptions,
    }),
  };
  const uid = `cleanup-${randomUUID()}`;
  const root = db.doc(`students/${uid}`);
  const history = root.collection('evaluations').doc('orphan')
    .collection('recitation_history').doc('history');
  const deps = {db, documentApi, databasePath: DATABASE_PATH};

  try {
    await history.set({synthetic: true});
    let checkpoint = {stage: 'studentTree'};
    for (let step = 0; step < 8 && checkpoint.stage === 'studentTree'; step++) {
      checkpoint = await advancePrivateAccountCleanup(deps, uid, checkpoint);
    }
    assert.deepEqual(checkpoint, {stage: 'userTree'});
    assert.equal((await history.get()).exists, false);
  } finally {
    await history.delete();
    await Promise.all([client.close(), db.terminate()]);
  }
});
