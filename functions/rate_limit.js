'use strict';

const crypto = require('node:crypto');

function createTokenBucketLimiter({
  db,
  scope,
  capacity,
  refillIntervalMs,
  now = () => Date.now(),
}) {
  if (!db || typeof scope !== 'string' || !scope ||
      !Number.isInteger(capacity) || capacity < 1 ||
      !Number.isFinite(refillIntervalMs) || refillIntervalMs <= 0) {
    throw new TypeError('Invalid token bucket configuration.');
  }

  return async function consume(uid) {
    if (typeof uid !== 'string' || uid.length === 0) {
      return {allowed: false, retryAfterSeconds: 60};
    }

    // Store only a stable, one-document-per-user key; never put the UID in the
    // rate-limit document itself or create a document per request.
    const key = crypto.createHash('sha256').update(uid).digest('hex');
    const ref = db.collection('serverRateLimits').doc(`${scope}_${key}`);
    const nowMs = Math.max(0, Math.floor(now()));
    let result = {allowed: false, retryAfterSeconds: 60};

    await db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(ref);
      const data = snapshot.exists ? (snapshot.data() || {}) : {};
      const storedTokens = Number.isFinite(data.tokens)
        ? Math.max(0, Math.min(capacity, data.tokens))
        : capacity;
      const lastRefillAtMs = Number.isFinite(data.updatedAtMs)
        ? Math.max(0, data.updatedAtMs)
        : nowMs;
      const elapsedMs = Math.max(0, nowMs - lastRefillAtMs);
      const available = Math.min(
        capacity,
        storedTokens + elapsedMs / refillIntervalMs,
      );

      if (available < 1) {
        result = {
          allowed: false,
          retryAfterSeconds: Math.max(
            1,
            Math.ceil((1 - available) * refillIntervalMs / 1000),
          ),
        };
        return;
      }

      const remaining = available - 1;
      transaction.set(ref, {
        tokens: remaining,
        updatedAtMs: nowMs,
      }, {merge: true});
      result = {allowed: true, remaining: Math.floor(remaining)};
    });

    return result;
  };
}

module.exports = {createTokenBucketLimiter};
