'use strict';

function deletionFenceRef(db, uid) {
  return db.collection('accountDeletionFences').doc(uid);
}

function avatarUploadAdmissions(db, uid) {
  return db.collection('accountDeletionAvatarUploads').doc(uid).collection('active');
}

module.exports = {deletionFenceRef, avatarUploadAdmissions};
