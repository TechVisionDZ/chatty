/**
 * Public runtime configuration.
 *
 * Every `VITE_*` value is compiled into the browser bundle and must therefore be
 * treated as public. Secrets belong on the server, never here.
 */

export interface EnvSource {
  readonly VITE_SUPABASE_URL?: string | undefined;
  readonly VITE_SUPABASE_ANON_KEY?: string | undefined;
  readonly VITE_API_BASE_URL?: string | undefined;
}

export interface PublicEnvironment {
  readonly supabaseUrl: string | undefined;
  readonly supabaseAnonKey: string | undefined;
  readonly apiBaseUrl: string | undefined;
}

function readOptionalUrl(name: string, value: string | undefined): string | undefined {
  const trimmed = value?.trim();
  if (!trimmed) {
    return undefined;
  }

  try {
    const url = new URL(trimmed);
    return url.toString().replace(/\/$/, '');
  } catch {
    throw new Error(`Invalid public configuration: ${name} must be an absolute URL.`);
  }
}

function readOptionalValue(value: string | undefined): string | undefined {
  const trimmed = value?.trim();
  return trimmed ? trimmed : undefined;
}

export function readPublicEnvironment(source: EnvSource): PublicEnvironment {
  return Object.freeze({
    supabaseUrl: readOptionalUrl('VITE_SUPABASE_URL', source.VITE_SUPABASE_URL),
    supabaseAnonKey: readOptionalValue(source.VITE_SUPABASE_ANON_KEY),
    apiBaseUrl: readOptionalUrl('VITE_API_BASE_URL', source.VITE_API_BASE_URL),
  });
}

export const env: PublicEnvironment = readPublicEnvironment(import.meta.env);
