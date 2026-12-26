'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const {
  buildPublicProfile,
  handleSyncPublicProfile,
  handleBackfillPublicProfiles,
} = require('../public_profiles');

function createHarness({ users = {}, fenced = [] } = {}) {
  const userDocuments = new Map(Object.entries(users));
  const profiles = new Map();
  const fences = new Map(fenced.map((uid) => [uid, {}]));
  const timestamp = { serverTimestamp: true };

  function snapshot(documents, id) {
    const value = documents.get(id);
    return {
      exists: value !== undefined,
      data: () => value === undefined ? undefined : { ...value },
    };
  }

  function documentRef(collectionName, id) {
    const documents = {
      users: userDocuments, publicProfiles: profiles,
      accountDeletionFences: fences,
    }[collectionName];
    return {
      id,
      get: async () => snapshot(documents, id),
      set: async (value) => documents.set(id, { ...value }),
      delete: async () => documents.delete(id),
    };
  }

  const db = {
    collection(collectionName) {
      return {
        doc(id) {
          return documentRef(collectionName, id);
        },
        orderBy() {
          let cursor = null;
          let count = Infinity;
          const query = {
            startAfter(value) {
              cursor = value;
              return query;
            },
            limit(value) {
              count = value;
              return query;
            },
            async get() {
              const docs = [...userDocuments.entries()]
                .map(([id, value]) => ({
                  id,
                  data: () => ({ ...value }),
                }))
                .sort((left, right) => left.id.localeCompare(right.id))
                .filter((doc) => cursor === null || doc.id > cursor)
                .slice(0, count);
              return { docs };
            },
          };
          return query;
        },
      };
    },
    async runTransaction(callback) {
      const writes = [];
      await callback({
        getAll: (...refs) => Promise.all(refs.map((ref) => ref.get())),
        set(ref, value) {
          writes.push(() => ref.set(value));
        },
        delete(ref) {
          writes.push(() => ref.delete());
        },
      });
      for (const write of writes) await write();
    },
  };

  return {
    db,
    users: userDocuments,
    profiles,
    fences,
    timestamp,
    deps: {
      db,
      documentIdField: '__name__',
      serverTimestamp: () => timestamp,
    },
  };
}

const adminContext = { auth: { uid: 'admin', token: { admin: true } } };

describe('public profile builder', () => {
  it('public profile keeps only the whitelisted fields', () => {
    const profile = buildPublicProfile('user-1', {
      fullName: 'Test User',
      username: 'TESTUSER',
      profilePictureUrl: 'https://example.com/profile.png',
      isPublicAssistant: true,
      gender: 'female',
      badgesCount: 12,
      quranicCv: 'Quran teacher profile',
      email: 'private@example.com',
      role: 'admin',
      assistants: ['assistant-1'],
      students: ['student-1'],
      isAdmin: true,
      isSuspended: true,
      warningCount: 4,
      badges: ['private-badge'],
    });

    assert.deepEqual(profile, {
      uid: 'user-1',
      fullName: 'Test User',
      nameWords: ['test', 'user'],
      username: 'testuser',
      profilePictureUrl: 'https://example.com/profile.png',
      isPublicAssistant: true,
      gender: 'female',
      badgesCount: 12,
      quranicCv: 'Quran teacher profile',
    });
    assert.equal(Object.hasOwn(profile, 'email'), false);
  });

  it('quranicCv is copied only for public assistants', () => {
    const privateAssistant = buildPublicProfile('user-3', {
      isPublicAssistant: false,
      quranicCv: 'Should not be public',
    });
    const publicAssistant = buildPublicProfile('user-4', {
      isPublicAssistant: true,
      quranicCv: 'Public Quranic CV',
    });

    assert.equal(privateAssistant.quranicCv, '');
    assert.equal(publicAssistant.quranicCv, 'Public Quranic CV');
  });

  it('badgesCount falls back to zero for invalid values', () => {
    for (const value of [-3, '5', 1.5, null]) {
      assert.equal(buildPublicProfile('user-5', { badgesCount: value }).badgesCount, 0);
    }
  });

  it('indexes each public name word for Arabic lookup', () => {
    assert.deepEqual(buildPublicProfile('u', {fullName: ' طالب   ج '}).nameWords, ['طالب', 'ج']);
  });

  it('missing user fields fall back to safe defaults', () => {
    assert.deepEqual(buildPublicProfile('user-2', {}), {
      uid: 'user-2',
      fullName: '',
      nameWords: [],
      username: '',
      profilePictureUrl: null,
      isPublicAssistant: false,
      gender: '',
      badgesCount: 0,
      quranicCv: '',
    });
  });
});

describe('public profile synchronization', () => {
  it('sync writes the public profile and deletes it when the user is removed', async () => {
    const harness = createHarness({users: {'user-1': {
      fullName: 'Test User',
      username: 'TestUser',
      email: 'private@example.com',
      role: 'student',
    }}});
    await handleSyncPublicProfile('user-1', harness.deps);

    assert.deepEqual(harness.profiles.get('user-1'), {
      uid: 'user-1',
      fullName: 'Test User',
      nameWords: ['test', 'user'],
      username: 'testuser',
      profilePictureUrl: null,
      isPublicAssistant: false,
      gender: '',
      badgesCount: 0,
      quranicCv: '',
      updatedAt: harness.timestamp,
    });

    harness.users.delete('user-1');
    await handleSyncPublicProfile('user-1', harness.deps);
    assert.equal(harness.profiles.has('user-1'), false);
    await handleSyncPublicProfile('user-1', harness.deps);
    assert.equal(harness.profiles.has('user-1'), false);
  });

  it('suppresses an old user event once the deletion fence exists', async () => {
    const harness = createHarness({users: {target: {fullName: 'Target'}, peer: {fullName: 'Peer'}}});
    await handleSyncPublicProfile('target', harness.deps);
    harness.fences.set('target', {});
    await handleSyncPublicProfile('target', harness.deps);
    await handleSyncPublicProfile('peer', harness.deps);
    assert.equal(harness.profiles.has('target'), false);
    assert.equal(harness.profiles.get('peer').fullName, 'Peer');
  });
});

describe('public profile backfill handler', () => {
  it('does not restore a profile for a fenced account still in the user page', async () => {
    const harness = createHarness({
      users: {admin: {role: 'admin'}, target: {fullName: 'Target'}, peer: {fullName: 'Peer'}},
      fenced: ['target'],
    });
    harness.profiles.set('target', {fullName: 'Old projection'});
    await handleBackfillPublicProfiles({}, adminContext, harness.deps);
    assert.equal(harness.profiles.has('target'), false);
    assert.equal(harness.profiles.get('peer').fullName, 'Peer');
  });
  it('backfill is refused for a non-admin caller with permission-denied', async () => {
    const harness = createHarness({ users: { caller: { role: 'student' } } });
    await assert.rejects(
      handleBackfillPublicProfiles({}, {
        auth: { uid: 'caller', token: { admin: true } },
      }, harness.deps),
      { code: 'permission-denied' },
    );

    const missingClaim = createHarness({ users: { caller: { role: 'admin' } } });
    await assert.rejects(
      handleBackfillPublicProfiles({}, {
        auth: { uid: 'caller', token: { admin: false } },
      }, missingClaim.deps),
      { code: 'permission-denied' },
    );
  });

  it('backfill is refused without authentication with unauthenticated', async () => {
    const harness = createHarness();
    await assert.rejects(
      handleBackfillPublicProfiles({}, {}, harness.deps),
      { code: 'unauthenticated' },
    );
  });

  it('backfill pages through users and reports nextStartAfterUid', async () => {
    const harness = createHarness({
      users: {
        admin: { role: 'admin' },
        alpha: { fullName: 'Alpha' },
        bravo: { fullName: 'Bravo' },
      },
    });

    const firstPage = await handleBackfillPublicProfiles(
      { limit: 2 }, adminContext, harness.deps,
    );
    assert.deepEqual(firstPage, {
      processed: 2,
      nextStartAfterUid: 'alpha',
      done: false,
    });

    const secondPage = await handleBackfillPublicProfiles(
      { limit: 2, startAfterUid: firstPage.nextStartAfterUid },
      adminContext,
      harness.deps,
    );
    assert.deepEqual(secondPage, {
      processed: 1,
      nextStartAfterUid: 'bravo',
      done: true,
    });

    const defaultPageHarness = createHarness({
      users: {
        admin: { role: 'admin' },
        alpha: { fullName: 'Alpha' },
        bravo: { fullName: 'Bravo' },
      },
    });
    const defaultPage = await handleBackfillPublicProfiles(
      {}, adminContext, defaultPageHarness.deps,
    );
    assert.deepEqual(defaultPage, {
      processed: 3,
      nextStartAfterUid: 'bravo',
      done: true,
    });
  });

  it('backfill is idempotent: running the same page twice produces the same documents', async () => {
    const harness = createHarness({
      users: {
        admin: { role: 'admin', email: 'private@example.com' },
        student: { fullName: 'Student', username: 'STUDENT' },
      },
    });

    await handleBackfillPublicProfiles({ limit: 2 }, adminContext, harness.deps);
    const firstRun = [...harness.profiles.entries()];
    await handleBackfillPublicProfiles({ limit: 2 }, adminContext, harness.deps);
    assert.deepEqual([...harness.profiles.entries()], firstRun);
    assert.equal(harness.profiles.get('admin').email, undefined);
  });

  it('invalid backfill input is refused with invalid-argument', async () => {
    const harness = createHarness({ users: { admin: { role: 'admin' } } });
    for (const input of [
      { limit: 0 },
      { limit: 501 },
      { limit: 1.5 },
      { startAfterUid: { uid: 'student' } },
    ]) {
      await assert.rejects(
        handleBackfillPublicProfiles(input, adminContext, harness.deps),
        { code: 'invalid-argument' },
      );
    }
  });
});
