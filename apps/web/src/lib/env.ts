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
}

export interface PublicEnvironment {
  readonly supabaseUrl: string;
  readonly supabasePublishableKey: string;
  readonly apiBaseUrl: string | undefined;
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

  return Object.freeze({
    supabaseUrl: parseHttpUrl('VITE_SUPABASE_URL', supabaseUrlValue),
    supabasePublishableKey: publishableKeyValue,
    apiBaseUrl: readOptionalUrl('VITE_API_BASE_URL', source.VITE_API_BASE_URL),
  });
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
  });
  return cachedEnvironment;
}
