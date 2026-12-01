import { describe, expect, it } from 'vitest';

import { readPublicEnvironment } from './env';

const validSource = {
  VITE_SUPABASE_URL: ' https://example.supabase.co/ ',
  VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_public-placeholder',
  VITE_API_BASE_URL: 'http://127.0.0.1:54321/',
};

function base64UrlEncode(value: string): string {
  return btoa(value).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function jwtWithRole(role: string): string {
  const header = base64UrlEncode(JSON.stringify({ alg: 'none', typ: 'JWT' }));
  const payload = base64UrlEncode(JSON.stringify({ role }));
  return `${header}.${payload}.signature`;
}

describe('readPublicEnvironment', () => {
  it('returns normalized required values and the optional API URL', () => {
    const env = readPublicEnvironment(validSource);

    expect(env).toEqual({
      supabaseUrl: 'https://example.supabase.co',
      supabasePublishableKey: 'sb_publishable_public-placeholder',
      apiBaseUrl: 'http://127.0.0.1:54321',
    });
  });

  it('reports every missing required variable in one error', () => {
    expect(() => readPublicEnvironment({})).toThrow(
      'Missing required public configuration: VITE_SUPABASE_URL, VITE_SUPABASE_PUBLISHABLE_KEY',
    );
  });

  it('treats blank values as missing', () => {
    expect(() =>
      readPublicEnvironment({
        VITE_SUPABASE_URL: '   ',
        VITE_SUPABASE_PUBLISHABLE_KEY: '',
      }),
    ).toThrow('Missing required public configuration');
  });

  it('reports only the missing variable when the other is present', () => {
    expect(() =>
      readPublicEnvironment({
        VITE_SUPABASE_URL: 'https://example.supabase.co',
      }),
    ).toThrow('VITE_SUPABASE_PUBLISHABLE_KEY');
  });

  it('rejects malformed URLs', () => {
    expect(() =>
      readPublicEnvironment({
        ...validSource,
        VITE_SUPABASE_URL: 'not-a-url',
      }),
    ).toThrow('VITE_SUPABASE_URL must be an absolute URL');
  });

  it('rejects non-HTTP(S) URLs', () => {
    expect(() =>
      readPublicEnvironment({
        ...validSource,
        VITE_SUPABASE_URL: 'javascript:alert(1)',
      }),
    ).toThrow('must use the http or https protocol');
  });

  it('rejects URLs containing embedded credentials', () => {
    expect(() =>
      readPublicEnvironment({
        ...validSource,
        VITE_SUPABASE_URL: 'https://user:secret@example.supabase.co',
      }),
    ).toThrow('must not contain credentials');
  });

  it('rejects secret keys and service-role JWTs', () => {
    expect(() =>
      readPublicEnvironment({
        ...validSource,
        VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_secret_do-not-use',
      }),
    ).toThrow('must be a publishable key');

    expect(() =>
      readPublicEnvironment({
        ...validSource,
        VITE_SUPABASE_PUBLISHABLE_KEY: jwtWithRole('service_role'),
      }),
    ).toThrow('must be a publishable key');
  });

  it('accepts a legacy anon-role JWT as a public key', () => {
    const legacyKey = jwtWithRole('anon');
    const env = readPublicEnvironment({
      ...validSource,
      VITE_SUPABASE_PUBLISHABLE_KEY: legacyKey,
    });

    expect(env.supabasePublishableKey).toBe(legacyKey);
  });

  it('validates the optional API base URL when present', () => {
    expect(() =>
      readPublicEnvironment({
        ...validSource,
        VITE_API_BASE_URL: 'not-a-url',
      }),
    ).toThrow('VITE_API_BASE_URL must be an absolute URL');
  });
});
