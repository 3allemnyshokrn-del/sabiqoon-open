'use strict';

const {createHash, createHmac, randomBytes} = require('node:crypto');
const {isIPv6} = require('node:net');
const {FieldValue} = require('firebase-admin/firestore');
const {HttpsError, onCall} = require('firebase-functions/v2/https');
const admin = require('./firebase_admin_compat');
const {deletionFenceRef} = require('./account_deletion_fence');
const {createWindowRateLimiter} = require('./client_incident_reporting');
const {isValidUsername, usernameAliasEmail} = require('./username_alias');

function invalidProfile() {
  return new HttpsError('invalid-argument', 'Invalid profile data.');
}

function normalizeUsername(value) {
  const username = typeof value === 'string' ? value.trim().toLowerCase() : '';
  if (!username || username.includes(' ') || Buffer.byteLength(username) > 1500) {
    throw invalidProfile();
  }
  return username;
}

function usernameRef(db, username) {
  const key = createHash('sha256').update(username).digest('hex');
  return db.collection('profileUsernames').doc(key);
}

async function usernameTaken(db, read, username, uid) {
  const users = db.collection('users');
  const [claim, candidates] = await Promise.all([
    read(usernameRef(db, username)),
    // Check the source for accounts created before username reservations.
    read(users.where('username', '==', username).limit(2)),
  ]);
  if (candidates.docs.some((doc) => doc.id !== uid)) return true;
  const owner = claim.data();
  if (!owner || owner.uid === uid || !owner.loginAlias) return false;
  return (await read(users.doc(owner.uid))).exists;
}

// Suggestions for a taken username: up to three of username1..username5.
const suggestionLimit = 3;
const suggestionCandidates = 5;

async function suggestUsernames(db, read, username, uid) {
  const candidates = [];
  for (let i = 1; i <= suggestionCandidates; i++) {
    if (isValidUsername(`${username}${i}`)) candidates.push(`${username}${i}`);
  }
  const suggestions = [];
  // Check the first three together, and the rest only if some were taken.
  for (const batch of [candidates.slice(0, suggestionLimit), candidates.slice(suggestionLimit)]) {
    const needed = suggestionLimit - suggestions.length;
    if (needed <= 0) break;
    const taken = await Promise.all(batch.map((name) => usernameTaken(db, read, name, uid)));
    suggestions.push(...batch.filter((_, i) => !taken[i]).slice(0, needed));
  }
  return suggestions;
}

async function handleCheckProfileUsername(request, db) {
  const username = normalizeUsername(request.data?.username);
  if (!isValidUsername(username)) return {available: false, valid: false};
  const uid = request.auth?.uid;
  const read = (ref) => ref.get();
  if (!await usernameTaken(db, read, username, uid)) return {available: true};
  // Older clients send only a username and look for their own suggestions.
  if (request.data?.suggest !== true) return {available: false};
  return {available: false, suggestions: await suggestUsernames(db, read, username, uid)};
}

async function handleSaveAccountProfile(request, db) {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Sign-in is required.');
  const data = request.data;
  const registering = data?.operation === 'register';
  if (!registering && data?.operation !== 'edit') throw invalidProfile();
  const fields = registering
    ? ['operation', 'username', 'fullName', 'gender', 'isPublicAssistant', 'quranicCv']
    : ['operation', 'username', 'isPublicAssistant', 'quranicCv', 'profilePictureUrl'];
  if (Object.keys(data).some((key) => !fields.includes(key)) ||
      typeof data.isPublicAssistant !== 'boolean' || typeof data.quranicCv !== 'string' ||
      (data.profilePictureUrl !== undefined && typeof data.profilePictureUrl !== 'string')) {
    throw invalidProfile();
  }
  const {isPublicAssistant, quranicCv} = data;
  if (registering && (typeof data.fullName !== 'string' || !['ذكر', 'أنثى'].includes(data.gender) ||
      (isPublicAssistant && (quranicCv.length < 30 || quranicCv.length > 500)))) {
    throw invalidProfile();
  }
  const username = normalizeUsername(data.username);
  const email = request.auth.token?.email?.toLowerCase() ?? '';
  const passwordSession = request.auth.token?.firebase?.sign_in_provider === 'password';
  const loginAlias = passwordSession && email === usernameAliasEmail(username);
  if (registering && passwordSession && !loginAlias && !/^[^@\s]+@gmail\.com$/.test(email)) {
    throw invalidProfile();
  }

  const profile = db.collection('users').doc(uid);
  await db.runTransaction(async (transaction) => {
    const [current, fence] = await transaction.getAll(profile, deletionFenceRef(db, uid));
    if (fence.exists) throw new HttpsError('permission-denied', 'Profile updates are disabled.');
    const currentUsername = current.get('username');
    if (registering && currentUsername) return; // A retry must not overwrite a finished profile.
    if (!registering && !currentUsername) {
      throw new HttpsError('failed-precondition', 'Complete registration first.');
    }
    if (username !== currentUsername) {
      // A new username follows the shared rule; an older unchanged one stays.
      if (!isValidUsername(username)) throw invalidProfile();
      if (await usernameTaken(db, (ref) => transaction.get(ref), username, uid)) {
        throw new HttpsError('already-exists', 'This username is unavailable.');
      }
      transaction.set(usernameRef(db, username), {uid, loginAlias});
    }

    const update = {username, isPublicAssistant, quranicCv};
    if (registering) {
      Object.assign(update, {
        uid, fullName: data.fullName.trim(), gender: data.gender,
        assistants: current.get('assistants') ?? [], students: current.get('students') ?? [],
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    if (data.profilePictureUrl !== undefined) update.profilePictureUrl = data.profilePictureUrl;
    transaction.set(profile, update, {merge: true});
  });
}

// Google Play Integrity never issues a valid App Check token to some genuine
// devices (seen on a Huawei tablet), so sign-up must not require one. Requests
// without a valid token are limited instead; verified apps are not affected.
const checksPerMinute = 30;
const savesPerMinute = 10;

/// One IPv6 customer holds a whole /64, so its addresses count as one network.
function ipv6Network(address) {
  // URL gives one spelling: compressed, in hexadecimal and without a zone.
  const canonical = new URL(`http://[${address.split('%')[0]}]`).hostname.slice(1, -1);
  const [head, tail = []] = canonical.split('::').map((part) => part ? part.split(':') : []);
  const groups = [...head, ...Array(8 - head.length - tail.length).fill('0'), ...tail];
  // An IPv4 address written as IPv6 is one caller, not part of a /64.
  if (groups.slice(0, 6).join(':') === '0:0:0:0:0:ffff') {
    return groups.slice(6).map((group) => parseInt(group, 16))
      .flatMap((value) => [value >> 8, value & 255]).join('.');
  }
  return groups.slice(0, 4).join(':');
}

function callerNetwork(rawRequest) {
  // Google's front end appends the real address; earlier entries are the caller's own.
  const forwarded = String(rawRequest?.headers?.['x-forwarded-for'] ?? '').split(',').pop().trim();
  const address = forwarded || rawRequest?.ip || 'unknown';
  return isIPv6(address) ? ipv6Network(address) : address;
}

// The limiter keeps its keys in memory, so it gets a digest and never an address.
const networkSecret = randomBytes(32);
const networkKey = (rawRequest) =>
  createHmac('sha256', networkSecret).update(callerNetwork(rawRequest)).digest('hex');

function limitUnverified(request, allow, getKey) {
  if (request.app?.appId || allow(getKey())) return;
  throw new HttpsError('resource-exhausted', 'Too many attempts. Try again in a minute.');
}

function createAccountProfileHandlers({
  getDb = () => admin.firestore(),
  allowCheck = createWindowRateLimiter({maxReports: checksPerMinute}),
  allowSave = createWindowRateLimiter({maxReports: savesPerMinute}),
} = {}) {
  return {
    checkProfileUsername: (request) => {
      limitUnverified(request, allowCheck, () => networkKey(request.rawRequest));
      return handleCheckProfileUsername(request, getDb());
    },
    saveAccountProfile: (request) => {
      // Signed-out requests have no account to count and are refused by the handler.
      if (request.auth?.uid) limitUnverified(request, allowSave, () => request.auth.uid);
      return handleSaveAccountProfile(request, getDb());
    },
  };
}

const handlers = createAccountProfileHandlers();

module.exports = {
  callerNetwork,
  createAccountProfileHandlers,
  handleCheckProfileUsername,
  handleSaveAccountProfile,
  checkProfileUsername: onCall(async (request) => handlers.checkProfileUsername(request)),
  saveAccountProfile: onCall(async (request) => handlers.saveAccountProfile(request)),
};
