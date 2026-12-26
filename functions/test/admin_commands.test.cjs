const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const { handleSetUserRole } = require('../admin_commands');

function createDeps({
  claims = {},
  profileExists = true,
  actorRole = 'admin',
  failProfileWrite = false,
  failClaimWrite = false,
} = {}) {
  const state = {
    claims: { ...claims },
    profile: { role: claims.admin === true ? 'admin' : 'student' },
    profileWrites: 0,
    claimWrites: [],
  };
  const auth = {
    async getUser(uid) {
      return { uid, customClaims: { ...state.claims } };
    },
    async setCustomUserClaims(uid, nextClaims) {
      state.claimWrites.push({ uid, claims: { ...nextClaims } });
      if (failClaimWrite && state.claimWrites.length === 1) {
        throw new Error('claim write failed');
      }
      state.claims = { ...nextClaims };
    },
  };
  const db = {
    collection(name) {
      assert.equal(name, 'users');
      return {
        doc(uid) {
          return {
            async get() {
              if (uid === 'admin-actor') {
                return { exists: true, data: () => ({ role: actorRole }) };
              }
              const snapshotData = { ...state.profile };
              return {
                exists: profileExists,
                data: () => ({ ...snapshotData }),
              };
            },
            async update(fields) {
              state.profileWrites += 1;
              if (failProfileWrite) throw new Error('profile write failed');
              Object.assign(state.profile, fields);
            },
          };
        },
      };
    },
  };
  return { auth, db, state };
}

const adminContext = { auth: { uid: 'admin-actor', token: { admin: true } } };

describe('setUserRole trusted callable', () => {
  it('promotes a user by claim and profile while preserving unrelated claims', async () => {
    const deps = createDeps({ claims: { locale: 'ar', support: true } });
    const result = await handleSetUserRole(
      { uid: 'target', role: 'admin' },
      adminContext,
      deps,
    );

    assert.deepEqual(result, { success: true, uid: 'target', role: 'admin' });
    assert.deepEqual(deps.state.claims, { locale: 'ar', support: true, admin: true });
    assert.equal(deps.state.profile.role, 'admin');
    assert.equal(deps.state.claimWrites.length, 1);
  });

  it('makes a repeated promotion safe and retains all non-admin claims', async () => {
    const deps = createDeps({ claims: { locale: 'ar', support: true } });
    await handleSetUserRole({ uid: 'target', role: 'admin' }, adminContext, deps);
    await handleSetUserRole({ uid: 'target', role: 'admin' }, adminContext, deps);

    assert.deepEqual(deps.state.claims, { locale: 'ar', support: true, admin: true });
    assert.equal(deps.state.profile.role, 'admin');
    assert.equal(deps.state.claimWrites.length, 2);
  });

  it('demotes a user without deleting unrelated claims', async () => {
    const deps = createDeps({ claims: { admin: true, locale: 'ar' } });
    await handleSetUserRole({ uid: 'target', role: 'student' }, adminContext, deps);

    assert.deepEqual(deps.state.claims, { locale: 'ar' });
    assert.equal(deps.state.profile.role, 'student');
  });

  it('denies unauthenticated and non-admin callers', async () => {
    const deps = createDeps();
    await assert.rejects(
      handleSetUserRole({ uid: 'target', role: 'admin' }, {}, deps),
      (error) => error.code === 'unauthenticated',
    );
    await assert.rejects(
      handleSetUserRole(
        { uid: 'target', role: 'admin' },
        { auth: { uid: 'attacker', token: {} } },
        deps,
      ),
      (error) => error.code === 'permission-denied',
    );
    assert.equal(deps.state.claimWrites.length, 0);

    const staleClaim = createDeps({ actorRole: 'student' });
    await assert.rejects(
      handleSetUserRole({ uid: 'target', role: 'admin' }, adminContext, staleClaim),
      (error) => error.code === 'permission-denied',
    );
    assert.equal(staleClaim.state.claimWrites.length, 0);
  });

  it('rejects self-promotion, unknown roles, and missing profiles', async () => {
    const deps = createDeps();
    await assert.rejects(
      handleSetUserRole({ uid: 'admin-actor', role: 'admin' }, adminContext, deps),
      (error) => error.code === 'failed-precondition',
    );
    await assert.rejects(
      handleSetUserRole({ uid: 'target', role: 'assistant' }, adminContext, deps),
      (error) => error.code === 'invalid-argument',
    );
    const missing = createDeps({ profileExists: false });
    await assert.rejects(
      handleSetUserRole({ uid: 'target', role: 'admin' }, adminContext, missing),
      (error) => error.code === 'not-found',
    );
    assert.equal(deps.state.claimWrites.length, 0);
  });

  it('restores the previous profile role if claim assignment fails', async () => {
    const deps = createDeps({ claims: { locale: 'ar' }, failClaimWrite: true });
    await assert.rejects(
      handleSetUserRole({ uid: 'target', role: 'admin' }, adminContext, deps),
      /claim write failed/,
    );
    assert.deepEqual(deps.state.claims, { locale: 'ar' });
    assert.equal(deps.state.profile.role, 'student');
    assert.equal(deps.state.claimWrites.length, 1);
  });

  it('does not grant a claim if the profile write fails', async () => {
    const deps = createDeps({ claims: { locale: 'ar' }, failProfileWrite: true });
    await assert.rejects(
      handleSetUserRole({ uid: 'target', role: 'admin' }, adminContext, deps),
      /profile write failed/,
    );
    assert.deepEqual(deps.state.claims, { locale: 'ar' });
    assert.equal(deps.state.claimWrites.length, 0);
  });
});
