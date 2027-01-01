import { supabase } from '@/lib/supabase';
import { APP_INFO } from '@/lib/appInfo';
import {
  deleteWebPushToken,
  FIREBASE_SERVICE_WORKER_PATH,
  getBrowserNotificationPermission,
  getFirebaseWebConfig,
  getWebPushToken,
  isFirebaseWebConfigured,
  isWebPushSupported,
  registerFirebaseServiceWorker,
  subscribeToForegroundMessages,
} from '@/lib/firebase';

const DEVICE_ID_KEY = 'chatty.push.device_id';
const REGISTERED_TOKEN_KEY = 'chatty.push.registered_token';
const REGISTERED_USER_KEY = 'chatty.push.registered_user';

export interface WebPushRegistrationResult {
  readonly registered: boolean;
  readonly reason?:
    | 'not-configured'
    | 'unsupported'
    | 'permission-default'
    | 'permission-denied'
    | 'error';
  readonly message?: string;
}

export interface DeviceTokenInfo {
  readonly id: string;
  readonly platform: string;
  readonly device_id: string | null;
  readonly app_version: string | null;
  readonly locale: string | null;
  readonly token_suffix: string | null;
  readonly created_at: string;
  readonly updated_at: string;
  readonly last_seen_at: string;
}

export interface WebPushDiagnostics {
  readonly configured: boolean;
  readonly supported: boolean;
  readonly permission: NotificationPermission | 'unsupported';
  readonly serviceWorkerPath: string;
}

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

function getOrCreateDeviceId(): string {
  if (typeof localStorage === 'undefined') {
    return `web_${Math.random().toString(36).slice(2)}`;
  }
  const existing = localStorage.getItem(DEVICE_ID_KEY);
  if (existing) {
    return existing;
  }
  const generated =
    typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
      ? crypto.randomUUID()
      : `web_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`;
  localStorage.setItem(DEVICE_ID_KEY, generated);
  return generated;
}

function storeRegisteredToken(userId: string, token: string): void {
  try {
    localStorage.setItem(REGISTERED_TOKEN_KEY, token);
    localStorage.setItem(REGISTERED_USER_KEY, userId);
  } catch {
    // Storage can be unavailable in private browsing; registration still works.
  }
}

function readRegisteredToken(): { token: string; userId: string } | null {
  try {
    const token = localStorage.getItem(REGISTERED_TOKEN_KEY);
    const userId = localStorage.getItem(REGISTERED_USER_KEY);
    return token && userId ? { token, userId } : null;
  } catch {
    return null;
  }
}

function clearRegisteredToken(): void {
  try {
    localStorage.removeItem(REGISTERED_TOKEN_KEY);
    localStorage.removeItem(REGISTERED_USER_KEY);
  } catch {
    // Ignore storage failures.
  }
}

export function getWebPushDiagnostics(): WebPushDiagnostics {
  return {
    configured: isFirebaseWebConfigured(),
    supported: isWebPushSupported(),
    permission: getBrowserNotificationPermission(),
    serviceWorkerPath: FIREBASE_SERVICE_WORKER_PATH,
  };
}

/**
 * Requests permission (only call from a user gesture) and registers this
 * browser's FCM token against the authenticated user via a server-validated RPC.
 */
export async function enableWebPushForUser(userId: string): Promise<WebPushRegistrationResult> {
  const config = getFirebaseWebConfig();
  if (!config) {
    return { registered: false, reason: 'not-configured' };
  }
  if (!isWebPushSupported()) {
    return { registered: false, reason: 'unsupported' };
  }

  const permission = getBrowserNotificationPermission();
  if (permission === 'default') {
    return { registered: false, reason: 'permission-default' };
  }
  if (permission !== 'granted') {
    return { registered: false, reason: 'permission-denied' };
  }

  try {
    const registration = await registerFirebaseServiceWorker();
    const token = await getWebPushToken(registration);
    const { error } = await supabase.rpc('register_device_token', {
      p_platform: 'web',
      p_token: token,
      p_device_id: getOrCreateDeviceId(),
      p_app_version: APP_INFO.version,
      p_locale: typeof navigator !== 'undefined' ? navigator.language : 'en',
    });
    throwIfError(error);
    storeRegisteredToken(userId, token);
    return { registered: true };
  } catch (cause) {
    return {
      registered: false,
      reason: 'error',
      message: cause instanceof Error ? cause.message : 'Push registration failed.',
    };
  }
}

/** Removes the current browser token from the backend and Firebase. */
export async function disableWebPushForUser(): Promise<void> {
  const stored = readRegisteredToken();
  if (stored) {
    try {
      const { error } = await supabase.rpc('unregister_device_token', {
        p_token: stored.token,
        p_platform: 'web',
      });
      if (error) {
        // Best effort; sign-out/deletion may already have revoked auth.
      }
    } catch {
      // Best effort.
    }
    clearRegisteredToken();
  }
  await deleteWebPushToken();
}

/**
 * Called after preferences load or change. When enabled and the browser has
 * already granted permission, refreshes/re-registers the FCM token. When
 * disabled, removes the token so this browser stops receiving pushes.
 */
export async function syncWebPushRegistration(
  userId: string,
  pushEnabled: boolean,
): Promise<WebPushRegistrationResult> {
  if (!pushEnabled) {
    await disableWebPushForUser();
    return { registered: false };
  }
  if (!isFirebaseWebConfigured()) {
    return { registered: false, reason: 'not-configured' };
  }
  if (!isWebPushSupported()) {
    return { registered: false, reason: 'unsupported' };
  }
  const permission = getBrowserNotificationPermission();
  if (permission !== 'granted') {
    return {
      registered: false,
      reason: permission === 'denied' ? 'permission-denied' : 'permission-default',
    };
  }
  return enableWebPushForUser(userId);
}

export async function listMyDeviceTokens(): Promise<DeviceTokenInfo[]> {
  const { data, error } = await supabase.rpc('list_my_device_tokens');
  throwIfError(error);
  return (data ?? []) as unknown as DeviceTokenInfo[];
}

interface NotificationSubscription {
  readonly unsubscribe: () => void;
  readonly registration: ServiceWorkerRegistration;
}

/**
 * Subscribes to foreground FCM messages and displays them through the same
 * service worker used for background notifications (no duplicates because
 * FCM only invokes onMessage while the page is focused/visible).
 */
export async function startWebPushForegroundListener(): Promise<NotificationSubscription | null> {
  if (!isFirebaseWebConfigured() || !isWebPushSupported()) {
    return null;
  }
  if (getBrowserNotificationPermission() !== 'granted') {
    return null;
  }
  try {
    const registration = await registerFirebaseServiceWorker();
    const unsubscribe = await subscribeToForegroundMessages((payload) => {
      if (typeof Notification === 'undefined' || Notification.permission !== 'granted') {
        return;
      }
      registration
        .showNotification(payload.title, {
          body: payload.body,
          icon: '/brand/chatty-web-icon.png',
          badge: '/brand/chatty-web-icon.png',
          ...(payload.notificationId ? { tag: payload.notificationId } : {}),
          data: { route: payload.route },
        })
        .catch(() => undefined);
    });
    return { unsubscribe, registration };
  } catch {
    return null;
  }
}
