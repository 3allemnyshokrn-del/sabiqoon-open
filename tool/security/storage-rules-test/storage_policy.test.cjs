'use strict';

const fs = require('node:fs');
const path = require('node:path');
const {after, before, describe, it} = require('node:test');
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require('@firebase/rules-unit-testing');
const {deleteDoc, doc, setDoc} = require('firebase/firestore');
const {deleteObject, getBytes, ref, uploadBytes} = require('firebase/storage');

const projectId = 'demo-alsheikh-hifz';
const bucketUrl = 'gs://' + projectId + '.appspot.com';
const firestoreEndpoint = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:18081';
const storageEndpoint = process.env.FIREBASE_STORAGE_EMULATOR_HOST || '127.0.0.1:19199';
if (!/^127\.0\.0\.1:\d+$/.test(firestoreEndpoint) ||
    !/^127\.0\.0\.1:\d+$/.test(storageEndpoint)) {
  throw new Error('Only isolated loopback Firebase emulators are allowed');
}
const [firestoreHost, firestorePort] = firestoreEndpoint.split(':');
const [storageHost, storagePort] = storageEndpoint.split(':');
const png = Uint8Array.from([137, 80, 78, 71, 13, 10, 26, 10]);
const root = path.resolve(__dirname, '../../..');
let environment;
let studentStorage;
let ownerStorage;
let adminStorage;
let anonymousStorage;

describe('Firebase Storage Rules', () => {
  before(async () => {
    environment = await initializeTestEnvironment({
      projectId,
      firestore: {host: firestoreHost, port: Number(firestorePort)},
      storage: {
        host: storageHost,
        port: Number(storagePort),
        rules: fs.readFileSync(path.join(root, 'storage.rules'), 'utf8'),
      },
    });
    await environment.clearStorage();
    studentStorage = environment.authenticatedContext('student').storage(bucketUrl);
    ownerStorage = environment.authenticatedContext('alice').storage(bucketUrl);
    adminStorage = environment.authenticatedContext('admin', {admin: true}).storage(bucketUrl);
    anonymousStorage = environment.unauthenticatedContext().storage(bucketUrl);

    await environment.withSecurityRulesDisabled(async (context) => {
      const storage = context.storage(bucketUrl);
      await uploadBytes(ref(storage, 'users/avatars/alice/profile'), png, {contentType: 'image/png'});
      await uploadBytes(ref(storage, 'feedbacks/alice/private.png'), png, {contentType: 'image/png'});
      await uploadBytes(ref(storage, 'feedbacks/legacy.png'), png, {contentType: 'image/png'});
    });
  });

  after(async () => {
    await environment?.cleanup();
  });

  it('allows only admin page uploads to the reviewed Quran page path', async () => {
    const allowed = ref(adminStorage, 'quran_pages/madina/001.png');
    await assertSucceeds(uploadBytes(allowed, png, {contentType: 'image/png'}));
    await assertFails(uploadBytes(ref(studentStorage, 'quran_pages/madina/002.png'), png, {contentType: 'image/png'}));
    await assertFails(uploadBytes(ref(adminStorage, 'quran_pages/other/001.png'), png, {contentType: 'image/png'}));
    await assertFails(uploadBytes(ref(adminStorage, 'quran_pages/madina/000.png'), png, {contentType: 'image/png'}));
    await assertFails(uploadBytes(allowed, png, {contentType: 'image/jpeg'}));
  });

  it('lets signed-in users read Quran pages but blocks guests', async () => {
    await assertSucceeds(getBytes(ref(studentStorage, 'quran_pages/madina/001.png')));
    await assertFails(getBytes(ref(anonymousStorage, 'quran_pages/madina/001.png')));
  });

  it('keeps new avatars callable-only and bounds legacy owner uploads', async () => {
    await assertSucceeds(getBytes(ref(studentStorage, 'users/avatars/alice/profile')));
    await assertFails(getBytes(ref(anonymousStorage, 'users/avatars/alice/profile')));
    await assertFails(uploadBytes(ref(ownerStorage, 'users/avatars/alice/profile'), png, {contentType: 'image/png'}));
    await assertSucceeds(uploadBytes(ref(ownerStorage, 'users/avatars/alice.png'), png, {contentType: 'image/png'}));
    await assertFails(uploadBytes(ref(ownerStorage, 'users/avatars/student.png'), png, {contentType: 'image/png'}));
    await assertFails(uploadBytes(ref(ownerStorage, 'users/avatars/alice.jpg'), png, {contentType: 'image/png'}));
    await assertFails(uploadBytes(ref(ownerStorage, 'users/avatars/alice.svg'), png, {contentType: 'image/svg+xml'}));
    const oversized = new Uint8Array(3 * 1024 * 1024 + 1);
    await assertFails(uploadBytes(ref(ownerStorage, 'users/avatars/alice.png'), oversized, {contentType: 'image/png'}));
    await assertSucceeds(deleteObject(ref(ownerStorage, 'users/avatars/alice/profile')));
  });

  it('denies legacy avatar creation and replacement after the owner is fenced', async () => {
    const uid = 'deletion-avatar-fixture';
    const storage = environment.authenticatedContext(uid).storage(bucketUrl);
    const existing = ref(storage, `users/avatars/${uid}.png`);
    const missing = ref(storage, `users/avatars/${uid}.gif`);
    const pngMetadata = {contentType: 'image/png'};
    const gifMetadata = {contentType: 'image/gif'};
    const gif = Uint8Array.from([71, 73, 70, 56, 57, 97]);
    const updateFence = (callback) => environment.withSecurityRulesDisabled((context) =>
      callback(doc(context.firestore(), 'accountDeletionFences', uid)));

    await assertSucceeds(uploadBytes(existing, png, pngMetadata));
    await updateFence((fence) => setDoc(fence, {fixture: true}));
    try {
      await assertFails(uploadBytes(existing, png, pngMetadata));
      await assertFails(uploadBytes(missing, gif, gifMetadata));
      await assertSucceeds(uploadBytes(ref(studentStorage, 'users/avatars/student.png'), png, pngMetadata));
    } finally {
      await updateFence(deleteDoc);
    }
    await assertSucceeds(uploadBytes(existing, png, pngMetadata));
    await assertSucceeds(uploadBytes(missing, gif, gifMetadata));
  });

  it('restricts feedback images to their owner and admins', async () => {
    await assertSucceeds(getBytes(ref(ownerStorage, 'feedbacks/alice/private.png')));
    await assertFails(getBytes(ref(studentStorage, 'feedbacks/alice/private.png')));
    await assertSucceeds(getBytes(ref(adminStorage, 'feedbacks/alice/private.png')));
    await assertFails(uploadBytes(ref(ownerStorage, 'feedbacks/alice/new.png'), png, {contentType: 'image/png'}));
  });

  it('restricts legacy feedback images to admins and blocks unreviewed paths', async () => {
    await assertSucceeds(getBytes(ref(adminStorage, 'feedbacks/legacy.png')));
    await assertFails(getBytes(ref(ownerStorage, 'feedbacks/legacy.png')));
    await assertFails(uploadBytes(ref(adminStorage, 'unreviewed/file.png'), png, {contentType: 'image/png'}));
  });

  it('blocks regular users from deleting Quran pages and allows admins', async () => {
    await assertFails(deleteObject(ref(studentStorage, 'quran_pages/madina/001.png')));
    await assertSucceeds(deleteObject(ref(adminStorage, 'quran_pages/madina/001.png')));
  });
});
