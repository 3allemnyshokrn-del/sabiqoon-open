'use strict';

const crypto = require('node:crypto');
const {validateImageBase64} = require('./image_upload_validation');
const {deletionFenceRef, avatarUploadAdmissions} = require('./account_deletion_fence');

function createUserUploadHandlers({
  db,
  bucket,
  limitProfile = async () => ({allowed: true}),
  limitFeedback = async () => ({allowed: true}),
  makeId = () => crypto.randomUUID(),
  makeToken = () => crypto.randomUUID(),
  serverTimestamp = () => new Date(),
  makeError = (code, message) => Object.assign(new Error(message), {code}),
}) {
  if (!db || !bucket || typeof bucket.file !== 'function') {
    throw new TypeError('Firestore and Storage bucket dependencies are required.');
  }

  function requireUid(request) {
    const uid = request?.auth?.uid;
    if (typeof uid !== 'string' || uid.length === 0) {
      throw makeError('unauthenticated', 'تسجيل الدخول مطلوب.');
    }
    return uid;
  }

  async function checkLimit(limit, uid, message) {
    const result = await limit(uid);
    if (!result?.allowed) {
      const retry = Math.max(1, Number(result?.retryAfterSeconds) || 60);
      throw makeError('resource-exhausted', `${message} أعد المحاولة بعد ${retry} ثانية.`);
    }
  }

  function makeDownloadUrl(path, token) {
    return `https://firebasestorage.googleapis.com/v0/b/${encodeURIComponent(bucket.name)}` +
      `/o/${encodeURIComponent(path)}?alt=media&token=${encodeURIComponent(token)}`;
  }

  function previousProfilePath(downloadUrl, uid) {
    if (typeof downloadUrl !== 'string') return null;
    try {
      const url = new URL(downloadUrl);
      const objectPrefix = '/v0/b/' + bucket.name + '/o/';
      if (url.protocol !== 'https:' ||
          url.hostname !== 'firebasestorage.googleapis.com' ||
          !url.pathname.startsWith(objectPrefix)) {
        return null;
      }
      const objectPath = decodeURIComponent(url.pathname.slice(objectPrefix.length));
      const nestedPrefix = 'users/avatars/' + uid + '/';
      if (objectPath.startsWith(nestedPrefix)) {
        const fileName = objectPath.slice(nestedPrefix.length);
        return fileName && !fileName.includes('/') ? objectPath : null;
      }
      const legacyPrefix = 'users/avatars/' + uid + '.';
      const extension = objectPath.startsWith(legacyPrefix)
        ? objectPath.slice(legacyPrefix.length).toLowerCase()
        : '';
      return ['jpg', 'jpeg', 'png', 'webp', 'gif'].includes(extension)
        ? objectPath
        : null;
    } catch (_) {
      return null;
    }
  }

  async function writeValidatedImage(path, image, uid) {
    const token = makeToken();
    await bucket.file(path).save(image.bytes, {
      resumable: false,
      metadata: {
        contentType: image.contentType,
        cacheControl: 'private, max-age=3600',
        metadata: {
          firebaseStorageDownloadTokens: token,
          validatedBy: 'trusted-function',
          ownerUid: uid,
        },
      },
    });
    return makeDownloadUrl(path, token);
  }

  async function deleteIfPresent(path) {
    if (!path) return;
    try {
      await bucket.file(path).delete({ignoreNotFound: true});
    } catch (_) {
      // Do not hide the original request error during best-effort cleanup.
    }
  }

  function rethrowCallableError(error, fallbackMessage) {
    const publicCodes = new Set([
      'unauthenticated', 'resource-exhausted', 'invalid-argument',
      'failed-precondition',
    ]);
    if (publicCodes.has(error?.code)) throw error;
    throw makeError('internal', fallbackMessage);
  }

  async function uploadProfilePicture(request) {
    const uid = requireUid(request);
    await checkLimit(limitProfile, uid, 'تجاوزت حد تحديث الصورة الشخصية.');
    let image;
    try {
      image = validateImageBase64(request.data?.imageBase64, 'avatar');
    } catch (error) {
      throw makeError('invalid-argument', error.message);
    }

    const userRef = db.collection('users').doc(uid);
    const fenceRef = deletionFenceRef(db, uid);
    const id = makeId();
    const path = 'users/avatars/' + uid + '/' + id + '.' + image.extension;
    const admission = avatarUploadAdmissions(db, uid).doc(id);
    const profileUnavailable = () =>
      makeError('failed-precondition', 'ملف المستخدم غير جاهز لتحديث الصورة.');

    try {
      await db.runTransaction(async (transaction) => {
        const [user, fence] = await transaction.getAll(userRef, fenceRef);
        if (fence.exists || !user.exists) throw profileUnavailable();
        transaction.create(admission, {path, state: 'saving', admittedAt: serverTimestamp()});
      });

      // A failed or interrupted save can have an indeterminate Storage result.
      // Leave its admission in place so cleanup cannot assume the upload drained.
      const downloadUrl = await writeValidatedImage(path, image, uid);
      let oldPath;
      try {
        oldPath = await db.runTransaction(async (transaction) => {
          const [user, fence, upload] = await transaction.getAll(userRef, fenceRef, admission);
          if (upload.data()?.state !== 'saving') throw Error('Avatar admission is missing.');
          if (fence.exists || !user.exists) throw profileUnavailable();

          transaction.update(userRef, {profilePictureUrl: downloadUrl});
          transaction.delete(admission);
          return previousProfilePath(user.data()?.profilePictureUrl, uid);
        });
      } catch (error) {
        const discard = await db.runTransaction(async (transaction) => {
          const upload = await transaction.get(admission);
          // An absent admission may mean the update committed before its reply
          // was lost. Deleting the new file then would break the published URL.
          if (!upload.exists) {
            // Fenced cleanup may have released the admission before a late save.
            const [user, fence] = await transaction.getAll(userRef, fenceRef);
            if (fence.exists && user.data()?.profilePictureUrl !== downloadUrl) return 'file';
            return false;
          }
          transaction.update(admission, {state: 'discarding'});
          return 'file-and-admission';
        });
        if (discard) {
          await bucket.file(path).delete({ignoreNotFound: true});
          if (discard === 'file-and-admission') await admission.delete();
        }
        throw error;
      }
      if (oldPath && oldPath !== path) await deleteIfPresent(oldPath);
      return {downloadUrl};
    } catch (error) {
      rethrowCallableError(error, 'تعذر حفظ الصورة الشخصية بأمان.');
    }
  }

  async function submitFeedback(request) {
    const uid = requireUid(request);
    await checkLimit(limitFeedback, uid, 'تجاوزت حد إرسال الملاحظات.');
    const data = request.data && typeof request.data === 'object'
      ? request.data
      : {};
    const text = typeof data.text === 'string' ? data.text.trim() : '';
    if (text.length === 0 || text.length > 3000) {
      throw makeError('invalid-argument', 'اكتب ملاحظة من 1 إلى 3000 محرف.');
    }
    if (Object.keys(data).some((key) => !['text', 'imageBase64'].includes(key))) {
      throw makeError('invalid-argument', 'حقول الملاحظة غير صالحة.');
    }

    let image = null;
    if (Object.hasOwn(data, 'imageBase64')) {
      try {
        image = validateImageBase64(data.imageBase64, 'feedback');
      } catch (error) {
        throw makeError('invalid-argument', error.message);
      }
    }

    const userSnapshot = await db.collection('users').doc(uid).get();
    const userData = userSnapshot.exists ? (userSnapshot.data() || {}) : {};
    const claimName = request.auth?.token?.name;
    const displayName = typeof userData.username === 'string' && userData.username.trim()
      ? userData.username.trim().slice(0, 100)
      : (typeof claimName === 'string' && claimName.trim()
        ? claimName.trim().slice(0, 100)
        : 'مستخدم');

    let imagePath = null;
    try {
      let imageUrl = null;
      if (image) {
        imagePath = `feedbacks/${uid}/${makeId()}.${image.extension}`;
        imageUrl = await writeValidatedImage(imagePath, image, uid);
      }

      const feedbackRef = db.collection('feedbacks').doc();
      await feedbackRef.create({
        text,
        imageUrl,
        userId: uid,
        username: displayName,
        createdAt: serverTimestamp(),
      });
      return {feedbackId: feedbackRef.id};
    } catch (error) {
      await deleteIfPresent(imagePath);
      rethrowCallableError(error, 'تعذر إرسال الملاحظة. حاول مرة أخرى.');
    }
  }

  return {uploadProfilePicture, submitFeedback};
}

module.exports = {createUserUploadHandlers};
