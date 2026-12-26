if (self.location.protocol === 'http:' &&
    (self.location.hostname === 'localhost' || self.location.hostname === '127.0.0.1') &&
    self.location.port === '58529') {
  self.addEventListener('install', function(event) {
    event.waitUntil(self.registration.unregister());
  });
} else {
importScripts('https://www.gstatic.com/firebasejs/10.7.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.7.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'YOUR_FIREBASE_API_KEY',
  appId: '1:000000000000:web:0000000000000000',
  messagingSenderId: '000000000000',
  projectId: 'your-firebase-project',
  authDomain: 'your-firebase-project.firebaseapp.com',
  storageBucket: 'your-firebase-project.firebasestorage.app',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage(function(payload) {
  const data = payload.data || {};
  const notificationTitle = data.title || payload.notification?.title || 'AlSheikh';
  const notificationBody = data.body || payload.notification?.body || '';
  const notificationTag = data.referenceId || Date.now().toString();

  const notificationOptions = {
    body: notificationBody,
    icon: '/favicon.png',
    tag: notificationTag,
    renotify: true,
    vibrate: [200, 100, 200],
    requireInteraction: true,
    data: {
      click_action: data.click_action || 'FLUTTER_NOTIFICATION_CLICK',
      referenceId: data.referenceId || '',
      type: data.type || 'system',
    },
  };

  self.registration.showNotification(notificationTitle, notificationOptions);
});

self.addEventListener('notificationclick', function(event) {
  event.notification.close();
  const urlToOpen = event.notification.data?.click_action
    ? event.notification.data.click_action
    : '/';
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function(clientList) {
      if (clientList.length > 0) {
        return clientList[0].focus();
      }
      return clients.openWindow('/');
    })
  );
});

// Handle skipWaiting for auto-update
self.addEventListener('message', (event) => {
  if (event.data?.action === 'skipWaiting') {
    self.skipWaiting();
  }
});

// Take control of all clients immediately after activation
self.addEventListener('activate', (event) => {
  event.waitUntil(clients.claim());
});

// App Version/Update Trigger: 2026-07-27T08:59:00
}
