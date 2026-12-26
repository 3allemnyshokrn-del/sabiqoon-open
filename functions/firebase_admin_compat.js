'use strict';

// Firebase Admin v14 removed its legacy namespaced API. Keep existing function
// modules on this small local facade while every SDK binding comes from the
// supported modular entry points.
const {getApps, initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {
  FieldPath,
  FieldValue,
  Timestamp,
  getFirestore,
} = require('firebase-admin/firestore');
const {getMessaging} = require('firebase-admin/messaging');
const {getStorage} = require('firebase-admin/storage');

function forDefaultApp(factory) {
  return (app) => (app ? factory(app) : factory());
}

const firestore = Object.assign(forDefaultApp(getFirestore), {
  FieldPath,
  FieldValue,
  Timestamp,
});

module.exports = {
  get apps() {
    return getApps();
  },
  initializeApp,
  firestore,
  auth: forDefaultApp(getAuth),
  messaging: forDefaultApp(getMessaging),
  storage: forDefaultApp(getStorage),
};
