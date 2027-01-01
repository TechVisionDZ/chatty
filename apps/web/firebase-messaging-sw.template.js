/*
 * Chatty Firebase Messaging service worker.
 *
 * This file is a build template. Vite injects the public Firebase Web config
 * at build/dev time and emits `firebase-messaging-sw.js`. The config contains
 * only public identifiers; never put a service account key here.
 */
const firebaseConfig = __FIREBASE_CONFIG__;

if (firebaseConfig && firebaseConfig.apiKey) {
  importScripts('https://www.gstatic.com/firebasejs/13.5.1/firebase-app-compat.js');
  importScripts('https://www.gstatic.com/firebasejs/13.5.1/firebase-messaging-compat.js');
  firebase.initializeApp(firebaseConfig);
  const messaging = firebase.messaging();
  // Notification payloads are displayed by the FCM SDK while the page is in
  // the background. Keep this no-op handler so background messages are
  // acknowledged when the SDK calls it for data payloads.
  messaging.onBackgroundMessage(() => {});
}

function extractRoute(data) {
  if (!data || typeof data !== 'object') {
    return 'notifications';
  }
  if (typeof data.route === 'string' && data.route.length > 0) {
    return data.route.replace(/^\/+/, '');
  }
  if (data.FCM_MSG && typeof data.FCM_MSG === 'object') {
    const nested = data.FCM_MSG.data;
    if (nested && typeof nested.route === 'string' && nested.route.length > 0) {
      return nested.route.replace(/^\/+/, '');
    }
  }
  return 'notifications';
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const route = extractRoute(event.notification.data);
  const targetUrl = new URL('/#/' + route, self.location.origin).href;
  event.waitUntil(
    clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then((windowClients) => {
        for (const client of windowClients) {
          if ('focus' in client) {
            if ('navigate' in client) {
              return client.navigate(targetUrl).then(() => client.focus());
            }
            return client.focus();
          }
        }
        if (clients.openWindow) {
          return clients.openWindow(targetUrl);
        }
        return undefined;
      })
      .catch(() => undefined),
  );
});
