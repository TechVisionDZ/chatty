/**
 * Public runtime configuration.
 *
 * Every `VITE_*` value is compiled into the browser bundle and must therefore be
 * treated as public. Secrets belong on the server, never here.
 */

export interface EnvSource {
  readonly VITE_SUPABASE_URL?: string | undefined;
  readonly VITE_SUPABASE_PUBLISHABLE_KEY?: string | undefined;
  readonly VITE_API_BASE_URL?: string | undefined;
  readonly VITE_FIREBASE_API_KEY?: string | undefined;
  readonly VITE_FIREBASE_AUTH_DOMAIN?: string | undefined;
  readonly VITE_FIREBASE_PROJECT_ID?: string | undefined;
  readonly VITE_FIREBASE_STORAGE_BUCKET?: string | undefined;
  readonly VITE_FIREBASE_MESSAGING_SENDER_ID?: string | undefined;
  readonly VITE_FIREBASE_APP_ID?: string | undefined;
  readonly VITE_FIREBASE_VAPID_KEY?: string | undefined;
}

/**
 * Public Firebase Web configuration. These values identify the Firebase
 * project to the browser and are safe to ship in the bundle; the service
 * account private key and FCM server credentials stay on the server.
 */
export interface FirebasePublicConfig {
  readonly apiKey: string;
  readonly authDomain: string;
  readonly projectId: string;
  readonly storageBucket: string | undefined;
  readonly messagingSenderId: string;
  readonly appId: string;
  readonly vapidKey: string;
}

export interface PublicEnvironment {
  readonly supabaseUrl: string;
  readonly supabasePublishableKey: string;
  readonly apiBaseUrl: string | undefined;
  readonly firebase?: FirebasePublicConfig;
}

const SECRET_KEY_PREFIX = 'sb_secret_';

function parseHttpUrl(name: string, value: string): string {
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    throw new Error(`Invalid public configuration: ${name} must be an absolute URL.`);
  }

  if (url.protocol !== 'https:' && url.protocol !== 'http:') {
    throw new Error(`Invalid public configuration: ${name} must use the http or https protocol.`);
  }

  if (url.username || url.password) {
    throw new Error(`Invalid public configuration: ${name} must not contain credentials.`);
  }

  return url.toString().replace(/\/$/, '');
}

function readOptionalUrl(name: string, value: string | undefined): string | undefined {
  const trimmed = value?.trim();
  return trimmed ? parseHttpUrl(name, trimmed) : undefined;
}

function readFirebaseConfig(source: EnvSource): FirebasePublicConfig | undefined {
  const raw = {
    VITE_FIREBASE_API_KEY: source.VITE_FIREBASE_API_KEY?.trim() ?? '',
    VITE_FIREBASE_AUTH_DOMAIN: source.VITE_FIREBASE_AUTH_DOMAIN?.trim() ?? '',
    VITE_FIREBASE_PROJECT_ID: source.VITE_FIREBASE_PROJECT_ID?.trim() ?? '',
    VITE_FIREBASE_STORAGE_BUCKET: source.VITE_FIREBASE_STORAGE_BUCKET?.trim() ?? '',
    VITE_FIREBASE_MESSAGING_SENDER_ID: source.VITE_FIREBASE_MESSAGING_SENDER_ID?.trim() ?? '',
    VITE_FIREBASE_APP_ID: source.VITE_FIREBASE_APP_ID?.trim() ?? '',
    VITE_FIREBASE_VAPID_KEY: source.VITE_FIREBASE_VAPID_KEY?.trim() ?? '',
  };

  if (!Object.values(raw).some((value) => value.length > 0)) {
    return undefined;
  }

  const required: (keyof typeof raw)[] = [
    'VITE_FIREBASE_API_KEY',
    'VITE_FIREBASE_AUTH_DOMAIN',
    'VITE_FIREBASE_PROJECT_ID',
    'VITE_FIREBASE_MESSAGING_SENDER_ID',
    'VITE_FIREBASE_APP_ID',
    'VITE_FIREBASE_VAPID_KEY',
  ];
  const missing = required.filter((key) => raw[key].length === 0);
  if (missing.length > 0) {
    throw new Error(
      `Incomplete public Firebase configuration: ${missing.join(
        ', ',
      )}. Set every required VITE_FIREBASE_* value (all are public client values), or leave all Firebase values blank to disable push.`,
    );
  }

  return Object.freeze({
    apiKey: raw.VITE_FIREBASE_API_KEY,
    authDomain: raw.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: raw.VITE_FIREBASE_PROJECT_ID,
    storageBucket: raw.VITE_FIREBASE_STORAGE_BUCKET || undefined,
    messagingSenderId: raw.VITE_FIREBASE_MESSAGING_SENDER_ID,
    appId: raw.VITE_FIREBASE_APP_ID,
    vapidKey: raw.VITE_FIREBASE_VAPID_KEY,
  });
}

function isServiceRoleJwt(token: string): boolean {
  const segments = token.split('.');
  if (segments.length !== 3) {
    return false;
  }

  const payloadSegment = segments[1];
  if (!payloadSegment) {
    return false;
  }

  try {
    const base64 = payloadSegment.replace(/-/g, '+').replace(/_/g, '/');
    const padded = base64.padEnd(Math.ceil(base64.length / 4) * 4, '=');
    const payload: unknown = JSON.parse(atob(padded));
    if (typeof payload !== 'object' || payload === null) {
      return false;
    }

    return (payload as { role?: unknown }).role === 'service_role';
  } catch {
    return false;
  }
}

/**
 * Validates and normalizes public web configuration.
 *
 * Throws with an actionable message when a required value is missing, a URL is
 * malformed, or a value looks like a Supabase secret instead of a publishable key.
 */
export function readPublicEnvironment(source: EnvSource): PublicEnvironment {
  const supabaseUrlValue = source.VITE_SUPABASE_URL?.trim();
  const publishableKeyValue = source.VITE_SUPABASE_PUBLISHABLE_KEY?.trim();

  const missing: string[] = [];
  if (!supabaseUrlValue) {
    missing.push('VITE_SUPABASE_URL');
  }
  if (!publishableKeyValue) {
    missing.push('VITE_SUPABASE_PUBLISHABLE_KEY');
  }

  if (!supabaseUrlValue || !publishableKeyValue) {
    throw new Error(
      `Missing required public configuration: ${missing.join(
        ', ',
      )}. Copy apps/web/.env.example to apps/web/.env.local and set the required public values.`,
    );
  }

  if (publishableKeyValue.startsWith(SECRET_KEY_PREFIX) || isServiceRoleJwt(publishableKeyValue)) {
    throw new Error(
      'Invalid public configuration: VITE_SUPABASE_PUBLISHABLE_KEY must be a publishable key, never a service-role or secret key.',
    );
  }

  const firebase = readFirebaseConfig(source);
  const base = {
    supabaseUrl: parseHttpUrl('VITE_SUPABASE_URL', supabaseUrlValue),
    supabasePublishableKey: publishableKeyValue,
    apiBaseUrl: readOptionalUrl('VITE_API_BASE_URL', source.VITE_API_BASE_URL),
  };
  return Object.freeze(firebase ? { ...base, firebase } : base);
}

let cachedEnvironment: PublicEnvironment | undefined;

/**
 * Reads the public environment once at application startup.
 *
 * Call this before rendering so a missing or invalid configuration fails visibly
 * instead of surfacing later as an undefined value.
 */
export function getPublicEnvironment(): PublicEnvironment {
  cachedEnvironment ??= readPublicEnvironment({
    VITE_SUPABASE_URL: import.meta.env.VITE_SUPABASE_URL,
    VITE_SUPABASE_PUBLISHABLE_KEY: import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY,
    VITE_API_BASE_URL: import.meta.env.VITE_API_BASE_URL,
    VITE_FIREBASE_API_KEY: import.meta.env.VITE_FIREBASE_API_KEY,
    VITE_FIREBASE_AUTH_DOMAIN: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN,
    VITE_FIREBASE_PROJECT_ID: import.meta.env.VITE_FIREBASE_PROJECT_ID,
    VITE_FIREBASE_STORAGE_BUCKET: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET,
    VITE_FIREBASE_MESSAGING_SENDER_ID: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID,
    VITE_FIREBASE_APP_ID: import.meta.env.VITE_FIREBASE_APP_ID,
    VITE_FIREBASE_VAPID_KEY: import.meta.env.VITE_FIREBASE_VAPID_KEY,
  });
  return cachedEnvironment;
}
