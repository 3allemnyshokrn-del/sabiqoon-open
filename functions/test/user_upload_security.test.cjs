'use strict';

const {describe, it} = require('node:test');
const assert = require('node:assert/strict');
const {validateImageBase64} = require('../image_upload_validation');
const {createTokenBucketLimiter} = require('../rate_limit');
const {createUserUploadHandlers} = require('../user_upload_handlers');

function pngBytes() {
  return Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 0]);
}

function createMemoryDb(initial = {}) {
  const docs = new Map(Object.entries(initial));
  let nextId = 0;
  function ref(path) {
    return {
      path,
      id: path.split('/').at(-1),
      async get() {
        const value = docs.get(path);
        return {exists: value !== undefined, data: () => value && {...value}};
      },
      async update(patch) {
        const old = docs.get(path);
        if (!old) throw Object.assign(new Error('missing'), {code: 5});
        if (db.failUpdates && path.startsWith('users/')) {
          throw Object.assign(new Error('private update failure'), {code: 'unavailable'});
        }
        docs.set(path, {...old, ...patch});
      },
      async create(value) {
        if (docs.has(path)) throw Object.assign(new Error('exists'), {code: 6});
        docs.set(path, {...value});
      },
      async delete() {
        docs.delete(path);
      },
      collection(name) {
        return {doc: (id) => ref(path + '/' + name + '/' + id)};
      },
    };
  }
  const db = {
    docs,
    collection(name) {
      return {doc(id) {
        const docId = id || 'generated-' + (++nextId);
        return ref(name + '/' + docId);
      }};
    },
    async runTransaction(callback) {
      const writes = [];
      const tx = {
        getAll: (...targets) => Promise.all(targets.map((target) => target.get())),
        async get(target) {
          const value = docs.get(target.path);
          return {exists: value !== undefined, data: () => value && {...value}};
        },
        set(target, value, options = {}) {
          writes.push(() => {
            const old = docs.get(target.path) || {};
            docs.set(target.path, options.merge ? {...old, ...value} : {...value});
          });
        },
        create(target, value) {
          writes.push(() => target.create(value));
        },
        update(target, value) {
          writes.push(() => target.update(value));
        },
        delete(target) {
          writes.push(() => target.delete());
        },
      };
      const result = await callback(tx);
      for (const write of writes) await write();
      return result;
    },
  };
  return db;
}

function createMemoryBucket() {
  const files = new Map();
  return {
    name: 'example.appspot.com',
    files,
    file(path) {
      return {
        async save(bytes, options) {
          files.set(path, {bytes: Buffer.from(bytes), options});
        },
        async delete() {
          files.delete(path);
        },
      };
    },
  };
}

describe('validated user image uploads', () => {
  it('accepts only bounded, canonical base64 with a supported image signature', () => {
    const image = validateImageBase64(pngBytes().toString('base64'), 'avatar');
    assert.equal(image.contentType, 'image/png');
    assert.deepEqual(image.bytes, pngBytes());
    assert.throws(() => validateImageBase64('bm90LWEtcG5n', 'avatar'), /نوع الصورة/);
    assert.throws(() => validateImageBase64('!!!!', 'avatar'), /حجم الصورة/);
    assert.throws(() => validateImageBase64('AA==', 'avatar'), /نوع الصورة/);
    const oversized = Buffer.alloc(3 * 1024 * 1024 + 1).toString('base64');
    assert.throws(() => validateImageBase64(oversized, 'avatar'), /حجم الصورة/);
  });

  it('writes a versioned avatar before replacing the profile URL and removes the old owned file', async () => {
    const oldPath = 'users/avatars/alice/old.png';
    const oldUrl = 'https://firebasestorage.googleapis.com/v0/b/example.appspot.com/o/' +
      encodeURIComponent(oldPath) + '?alt=media&token=old-token';
    const db = createMemoryDb({'users/alice': {username: 'أليس', profilePictureUrl: oldUrl}});
    const bucket = createMemoryBucket();
    bucket.files.set(oldPath, {bytes: pngBytes(), options: {}});
    const handlers = createUserUploadHandlers({
      db, bucket, makeId: () => 'avatar-id', makeToken: () => 'fixed-token',
    });
    const result = await handlers.uploadProfilePicture({
      auth: {uid: 'alice'}, data: {imageBase64: pngBytes().toString('base64')},
    });
    const newPath = 'users/avatars/alice/avatar-id.png';
    assert.match(result.downloadUrl, /users%2Favatars%2Falice%2Favatar-id.png/);
    assert.equal(db.docs.get('users/alice').profilePictureUrl, result.downloadUrl);
    assert.equal(bucket.files.get(newPath).options.metadata.metadata.ownerUid, 'alice');
    assert.equal(bucket.files.has(oldPath), false);
  });

  it('preserves the previous avatar when the profile update fails', async () => {
    const oldPath = 'users/avatars/alice/old.png';
    const oldUrl = 'https://firebasestorage.googleapis.com/v0/b/example.appspot.com/o/' +
      encodeURIComponent(oldPath) + '?alt=media&token=old-token';
    const db = createMemoryDb({'users/alice': {profilePictureUrl: oldUrl}});
    db.failUpdates = true;
    const bucket = createMemoryBucket();
    bucket.files.set(oldPath, {bytes: pngBytes(), options: {}});
    const handlers = createUserUploadHandlers({db, bucket, makeId: () => 'new-avatar'});
    await assert.rejects(
      handlers.uploadProfilePicture({
        auth: {uid: 'alice'}, data: {imageBase64: pngBytes().toString('base64')},
      }),
      (error) => error.code === 'internal',
    );
    assert.equal(db.docs.get('users/alice').profilePictureUrl, oldUrl);
    assert.equal(bucket.files.has(oldPath), true);
    assert.equal(bucket.files.has('users/avatars/alice/new-avatar.png'), false);
  });

  it('denies new uploads for a fenced account while an unrelated account can upload', async () => {
    const db = createMemoryDb({'users/alice': {}, 'users/peer': {}, 'accountDeletionFences/alice': {}});
    const bucket = createMemoryBucket();
    const handlers = createUserUploadHandlers({db, bucket, makeId: () => 'avatar-id'});
    const data = {imageBase64: pngBytes().toString('base64')};
    await assert.rejects(handlers.uploadProfilePicture({auth: {uid: 'alice'}, data}),
      {code: 'failed-precondition'});
    await handlers.uploadProfilePicture({auth: {uid: 'peer'}, data});
    assert.deepEqual([...bucket.files.keys()], ['users/avatars/peer/avatar-id.png']);
    assert.equal(db.docs.has('accountDeletionAvatarUploads/alice/active/avatar-id'), false);
    assert.equal(db.docs.has('accountDeletionAvatarUploads/peer/active/avatar-id'), false);
  });

  it('discards an admitted upload that finishes after the fence is set', async () => {
    const db = createMemoryDb({'users/alice': {profilePictureUrl: 'previous'}});
    const bucket = createMemoryBucket();
    const file = bucket.file;
    bucket.file = (path) => {
      const object = file(path);
      return {...object, async save(...args) {
        assert.equal(db.docs.has('accountDeletionAvatarUploads/alice/active/avatar-id'), true);
        db.docs.set('accountDeletionFences/alice', {});
        await object.save(...args);
      }};
    };
    const handlers = createUserUploadHandlers({db, bucket, makeId: () => 'avatar-id'});
    await assert.rejects(handlers.uploadProfilePicture({
      auth: {uid: 'alice'}, data: {imageBase64: pngBytes().toString('base64')},
    }), {code: 'failed-precondition'});
    assert.equal(db.docs.get('users/alice').profilePictureUrl, 'previous');
    assert.equal(db.docs.has('accountDeletionAvatarUploads/alice/active/avatar-id'), false);
    assert.equal(bucket.files.size, 0);
  });

  it('removes a late save after fenced reconciliation released the admission', async () => {
    const db = createMemoryDb({'users/alice': {}});
    const bucket = createMemoryBucket();
    const file = bucket.file;
    bucket.file = (path) => ({...file(path), async save(...args) {
      db.docs.set('accountDeletionFences/alice', {});
      db.docs.delete('accountDeletionAvatarUploads/alice/active/late');
      await file(path).save(...args);
    }});
    const handlers = createUserUploadHandlers({db, bucket, makeId: () => 'late'});
    await assert.rejects(handlers.uploadProfilePicture({
      auth: {uid: 'alice'}, data: {imageBase64: pngBytes().toString('base64')},
    }), {code: 'internal'});
    assert.equal(bucket.files.size, 0);
  });

  it('rejects unauthenticated users and malformed files before Storage writes', async () => {
    const db = createMemoryDb({'users/alice': {}});
    const bucket = createMemoryBucket();
    const handlers = createUserUploadHandlers({db, bucket});
    await assert.rejects(
      handlers.uploadProfilePicture({data: {imageBase64: pngBytes().toString('base64')}}),
      (error) => error.code === 'unauthenticated',
    );
    await assert.rejects(
      handlers.uploadProfilePicture({auth: {uid: 'alice'}, data: {imageBase64: 'bm90LWEtcG5n'}}),
      (error) => error.code === 'invalid-argument',
    );
    assert.equal(bucket.files.size, 0);
  });

  it('stores feedback under the authenticated UID with the server profile name', async () => {
    const db = createMemoryDb({'users/alice': {username: 'اسم موثوق'}});
    const bucket = createMemoryBucket();
    const handlers = createUserUploadHandlers({
      db, bucket, makeId: () => 'feedback-id', makeToken: () => 'image-token',
      serverTimestamp: () => 'server-time',
    });
    const result = await handlers.submitFeedback({
      auth: {uid: 'alice', token: {name: 'untrusted-claim'}},
      data: {text: 'ملاحظة', imageBase64: pngBytes().toString('base64')},
    });
    assert.equal(result.feedbackId, 'generated-1');
    const feedback = db.docs.get('feedbacks/generated-1');
    assert.equal(feedback.userId, 'alice');
    assert.equal(feedback.username, 'اسم موثوق');
    assert.equal(feedback.createdAt, 'server-time');
    assert.equal(bucket.files.has('feedbacks/alice/feedback-id.png'), true);
  });

  it('rejects unsupported feedback fields and rate-limited requests', async () => {
    const db = createMemoryDb({'users/alice': {username: 'أليس'}});
    const bucket = createMemoryBucket();
    const denied = createUserUploadHandlers({
      db, bucket, limitFeedback: async () => ({allowed: false, retryAfterSeconds: 17}),
    });
    await assert.rejects(
      denied.submitFeedback({auth: {uid: 'alice'}, data: {text: 'ملاحظة', userId: 'other'}}),
      (error) => error.code === 'resource-exhausted',
    );
    const handlers = createUserUploadHandlers({db, bucket});
    await assert.rejects(
      handlers.submitFeedback({auth: {uid: 'alice'}, data: {text: 'ملاحظة', extra: true}}),
      (error) => error.code === 'invalid-argument',
    );
    assert.equal(bucket.files.size, 0);
  });

  it('hides backend error details from callable clients', async () => {
    const db = createMemoryDb({'users/alice': {username: 'أليس'}});
    const bucket = createMemoryBucket();
    bucket.file = () => ({
      async save() {
        throw Object.assign(new Error('private storage detail'), {code: 'storage/unauthorized'});
      },
      async delete() {},
    });
    const handlers = createUserUploadHandlers({db, bucket, makeId: () => 'uncertain'});
    await assert.rejects(
      handlers.uploadProfilePicture({auth: {uid: 'alice'}, data: {imageBase64: pngBytes().toString('base64')}}),
      (error) => error.code === 'internal' && !error.message.includes('private storage detail'),
    );
    assert.equal(db.docs.get('accountDeletionAvatarUploads/alice/active/uncertain').state, 'saving');
  });
});

describe('per-user token bucket', () => {
  it('limits each UID independently and refills at the configured interval', async () => {
    const db = createMemoryDb();
    let now = 1000;
    const limit = createTokenBucketLimiter({
      db, scope: 'test', capacity: 2, refillIntervalMs: 5000, now: () => now,
    });
    assert.equal((await limit('alice')).allowed, true);
    assert.equal((await limit('alice')).allowed, true);
    const blocked = await limit('alice');
    assert.equal(blocked.allowed, false);
    assert.equal(blocked.retryAfterSeconds, 5);
    assert.equal((await limit('bob')).allowed, true);
    now += 5000;
    assert.equal((await limit('alice')).allowed, true);
    const keys = [...db.docs.keys()];
    assert.equal(keys.length, 2);
    assert.equal(keys.some((key) => key.includes('alice') || key.includes('bob')), false);
  });
});
