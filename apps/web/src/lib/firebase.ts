/**
 * Firebase Web SDK integration for Chatty Web Push.
 *
 * Only public Firebase Web config is read here. Server-side delivery uses the
 * Firebase service account exclusively inside the `fcm-dispatch` Edge Function.
 * Firebase modules are loaded lazily so users without configuration do not
 * download the SDK and push stays cleanly disabled until credentials exist.
 */

export interface FirebaseWebConfig {
  readonly apiKey: string;
  readonly authDomain: string;
  readonly projectId: string;
  readonly storageBucket?: string;
  readonly messagingSenderId: string;
  readonly appId: string;
  readonly vapidKey: string;
}

export interface ForegroundPushPayload {
  readonly title: string;
  readonly body: string;
  readonly route: string;
  readonly notificationId: string | null;
}

export const FIREBASE_SERVICE_WORKER_PATH = '/firebase-messaging-sw.js';

export function getFirebaseWebConfig(): FirebaseWebConfig | null {
  const env = import.meta.env;
  const apiKey = env.VITE_FIREBASE_API_KEY?.trim();
  const authDomain = env.VITE_FIREBASE_AUTH_DOMAIN?.trim();
  const projectId = env.VITE_FIREBASE_PROJECT_ID?.trim();
  const storageBucket = env.VITE_FIREBASE_STORAGE_BUCKET?.trim();
  const messagingSenderId = env.VITE_FIREBASE_MESSAGING_SENDER_ID?.trim();
  const appId = env.VITE_FIREBASE_APP_ID?.trim();
  const vapidKey = env.VITE_FIREBASE_VAPID_KEY?.trim();
  if (!apiKey || !authDomain || !projectId || !messagingSenderId || !appId || !vapidKey) {
    return null;
  }
  return {
    apiKey,
    authDomain,
    projectId,
    ...(storageBucket ? { storageBucket } : {}),
    messagingSenderId,
    appId,
    vapidKey,
  };
}

export function isFirebaseWebConfigured(): boolean {
  return getFirebaseWebConfig() !== null;
}

export function isWebPushSupported(): boolean {
  return (
    typeof window !== 'undefined' &&
    typeof navigator !== 'undefined' &&
    'serviceWorker' in navigator &&
    'Notification' in window &&
    'PushManager' in window
  );
}

export function getBrowserNotificationPermission(): NotificationPermission | 'unsupported' {
  if (typeof Notification === 'undefined') {
    return 'unsupported';
  }
  return Notification.permission;
}

export async function requestBrowserNotificationPermission(): Promise<
  NotificationPermission | 'unsupported'
> {
  if (typeof Notification === 'undefined') {
    return 'unsupported';
  }
  try {
    return await Notification.requestPermission();
  } catch {
    return Notification.permission;
  }
}

export async function registerFirebaseServiceWorker(): Promise<ServiceWorkerRegistration> {
  if (!isWebPushSupported()) {
    throw new Error('Web push is not supported in this browser.');
  }
  return navigator.serviceWorker.register(FIREBASE_SERVICE_WORKER_PATH, { scope: '/' });
}

async function getFirebaseMessagingInstance() {
  const config = getFirebaseWebConfig();
  if (!config) {
    throw new Error('Firebase Web configuration is missing.');
  }
  const [{ getApps, initializeApp }, messagingModule] = await Promise.all([
    import('firebase/app'),
    import('firebase/messaging'),
  ]);
  if (!messagingModule.isSupported()) {
    throw new Error('Firebase Messaging is not supported in this browser.');
  }
  const existing = getApps().find((app) => app.name === 'chatty-web');
  const app = existing ?? initializeApp(
    {
      apiKey: config.apiKey,
      authDomain: config.authDomain,
      projectId: config.projectId,
      ...(config.storageBucket ? { storageBucket: config.storageBucket } : {}),
      messagingSenderId: config.messagingSenderId,
      appId: config.appId,
    },
    'chatty-web',
  );
  return { messaging: messagingModule.getMessaging(app), messagingModule };
}

export async function getWebPushToken(
  serviceWorkerRegistration: ServiceWorkerRegistration,
): Promise<string> {
  const config = getFirebaseWebConfig();
  if (!config) {
    throw new Error('Firebase Web configuration is missing.');
  }
  const { messaging, messagingModule } = await getFirebaseMessagingInstance();
  return messagingModule.getToken(messaging, {
    vapidKey: config.vapidKey,
    serviceWorkerRegistration,
  });
}

export async function deleteWebPushToken(): Promise<void> {
  try {
    const { messaging, messagingModule } = await getFirebaseMessagingInstance();
    await messagingModule.deleteToken(messaging);
  } catch {
    // Deleting a missing token or unsupported environment is non-fatal.
  }
}

export async function subscribeToForegroundMessages(
  onMessage: (payload: ForegroundPushPayload) => void,
): Promise<() => void> {
  const { messaging, messagingModule } = await getFirebaseMessagingInstance();
  return messagingModule.onMessage(messaging, (payload) => {
    const data = (payload.data ?? {}) as Record<string, string | undefined>;
    const route = (data.route ?? 'notifications').replace(/^\/+/, '');
    const title = payload.notification?.title ?? data.title ?? 'Chatty';
    const body = payload.notification?.body ?? data.body ?? '';
    onMessage({
      title,
      body,
      route,
      notificationId: data.notification_id ?? null,
    });
  });
}
