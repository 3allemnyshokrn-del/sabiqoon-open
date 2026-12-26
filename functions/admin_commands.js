const functions = require('firebase-functions/v1');
const admin = require('./firebase_admin_compat');

function createHttpsError(code, message) {
  return new functions.https.HttpsError(code, message);
}

async function handleSetUserRole(data, context, deps = {}) {
  const actor = context && context.auth ? context.auth.uid : null;
  if (!actor) {
    throw createHttpsError('unauthenticated', 'تسجيل الدخول مطلوب.');
  }
  if (context.auth.token?.admin !== true) {
    throw createHttpsError('permission-denied', 'هذه العملية متاحة للمدير فقط.');
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw createHttpsError('invalid-argument', 'بيانات تغيير الصلاحية غير صالحة.');
  }

  const uid = typeof data.uid === 'string' ? data.uid.trim() : '';
  const role = data.role;
  if (!uid || !['admin', 'student'].includes(role)) {
    throw createHttpsError('invalid-argument', 'المستخدم أو الصلاحية غير صالحة.');
  }
  if (uid === actor) {
    throw createHttpsError('failed-precondition', 'لا يمكن تغيير صلاحيتك بنفسك.');
  }

  const auth = deps.auth || admin.auth();
  const db = deps.db || admin.firestore();
  const actorProfile = await db.collection('users').doc(actor).get();
  if (!actorProfile.exists || actorProfile.data()?.role !== 'admin') {
    throw createHttpsError('permission-denied', 'هذه العملية متاحة للمدير فقط.');
  }
  const userRef = db.collection('users').doc(uid);
  const [target, profile] = await Promise.all([
    auth.getUser(uid),
    userRef.get(),
  ]);
  if (!profile.exists) {
    throw createHttpsError('not-found', 'ملف المستخدم غير موجود.');
  }

  const previousClaims = { ...(target.customClaims || {}) };
  const nextClaims = { ...previousClaims };
  if (role === 'admin') {
    nextClaims.admin = true;
  } else {
    delete nextClaims.admin;
  }

  // Auth claims and the profile role cannot share a transaction. Update the
  // protected profile role first: this immediately revokes a demoted admin
  // even while their existing ID token still carries the old custom claim.
  await userRef.update({ role });
  try {
    await auth.setCustomUserClaims(uid, nextClaims);
  } catch (error) {
    try {
      await userRef.update({ role: profile.data()?.role ?? 'student' });
    } catch (rollbackError) {
      console.error('Failed to restore profile role after claim update failure', {
        uid,
        rollbackError,
      });
      throw createHttpsError(
        'internal',
        'تعذر مزامنة صلاحية المستخدم. يلزم إصلاح إداري قبل إعادة المحاولة.',
      );
    }
    throw error;
  }

  return { success: true, uid, role };
}

const setUserRole = functions
  .region('us-central1')
  .https.onCall((data, context) => handleSetUserRole(data, context));

module.exports = { setUserRole, handleSetUserRole };
