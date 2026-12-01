import { describe, expect, it } from 'vitest';

import { readPublicEnvironment } from './env';

describe('readPublicEnvironment', () => {
  it('treats blank values as absent', () => {
    const env = readPublicEnvironment({
      VITE_SUPABASE_URL: '   ',
      VITE_SUPABASE_ANON_KEY: '',
      VITE_API_BASE_URL: undefined,
    });

    expect(env).toEqual({
      supabaseUrl: undefined,
      supabaseAnonKey: undefined,
      apiBaseUrl: undefined,
    });
  });

  it('normalizes configured URLs and trims values', () => {
    const env = readPublicEnvironment({
      VITE_SUPABASE_URL: ' https://example.supabase.co/ ',
      VITE_SUPABASE_ANON_KEY: ' public-anon-placeholder ',
      VITE_API_BASE_URL: 'http://127.0.0.1:54321/',
    });

    expect(env.supabaseUrl).toBe('https://example.supabase.co');
    expect(env.supabaseAnonKey).toBe('public-anon-placeholder');
    expect(env.apiBaseUrl).toBe('http://127.0.0.1:54321');
  });

  it('fails fast when a URL is malformed', () => {
    expect(() => readPublicEnvironment({ VITE_SUPABASE_URL: 'not-a-url' })).toThrow(
      'VITE_SUPABASE_URL must be an absolute URL',
    );
  });
});
