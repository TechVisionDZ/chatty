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

  it('omits Firebase configuration when no public Firebase values are set', () => {
    const env = readPublicEnvironment(validSource);
    expect(env.firebase).toBeUndefined();
  });

  it('accepts a complete public Firebase configuration', () => {
    const env = readPublicEnvironment({
      ...validSource,
      VITE_FIREBASE_API_KEY: ' public-api-key ',
      VITE_FIREBASE_AUTH_DOMAIN: 'example.firebaseapp.com',
      VITE_FIREBASE_PROJECT_ID: 'example-project',
      VITE_FIREBASE_STORAGE_BUCKET: 'example-project.appspot.com',
      VITE_FIREBASE_MESSAGING_SENDER_ID: '1234567890',
      VITE_FIREBASE_APP_ID: '1:1234567890:web:abcdef',
      VITE_FIREBASE_VAPID_KEY: 'public-vapid-key',
    });
    expect(env.firebase).toEqual({
      apiKey: 'public-api-key',
      authDomain: 'example.firebaseapp.com',
      projectId: 'example-project',
      storageBucket: 'example-project.appspot.com',
      messagingSenderId: '1234567890',
      appId: '1:1234567890:web:abcdef',
      vapidKey: 'public-vapid-key',
    });
  });

  it('rejects partial Firebase configuration with the missing variable names', () => {
    expect(() =>
      readPublicEnvironment({
        ...validSource,
        VITE_FIREBASE_API_KEY: 'public-api-key',
      }),
    ).toThrow(
      'Incomplete public Firebase configuration: VITE_FIREBASE_AUTH_DOMAIN, VITE_FIREBASE_PROJECT_ID, VITE_FIREBASE_MESSAGING_SENDER_ID, VITE_FIREBASE_APP_ID, VITE_FIREBASE_VAPID_KEY',
    );
  });
});
