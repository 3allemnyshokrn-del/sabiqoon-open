'use strict';

function invalidToken(error) {
  return error?.code === 'messaging/registration-token-not-registered' ||
    error?.code === 'messaging/invalid-registration-token' ||
    (error?.code === 'messaging/invalid-argument' &&
      /^(?:the registration token is not a valid fcm registration token|invalid registration token)\.?$/i.test(error.message));
}

async function deliverPush(db, messaging, uid, message) {
  const snapshot = await db.collection('users').doc(uid).collection('fcmTokens')
    .orderBy('updatedAt', 'desc').limit(50).get();
  const registrations = new Map();
  for (const doc of snapshot.docs) {
    const {token} = doc.data();
    if (typeof token !== 'string' || token.length > 4096 || !token.trim()) continue;
    if (!registrations.has(token)) registrations.set(token, []);
    registrations.get(token).push(doc);
  }
  if (!registrations.size) return;

  // The 50-document query fits in one multicast (500 tokens maximum).
  const tokens = [...registrations.keys()];
  const result = await messaging.sendEachForMulticast({...message, tokens});
  const stale = result.responses.flatMap(({error}, i) =>
    invalidToken(error) ? registrations.get(tokens[i]) : []);
  await Promise.allSettled(stale.map(async doc => {
    if (doc.updateTime) await doc.ref.delete({lastUpdateTime: doc.updateTime});
  }));
  return result;
}

module.exports = {deliverPush};
