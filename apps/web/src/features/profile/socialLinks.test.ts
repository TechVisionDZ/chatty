import { describe, expect, it } from 'vitest';

import {
  MAX_SOCIAL_LINKS,
  normalizeSocialLinks,
  normalizeSocialUrl,
  validateSocialLinks,
} from './socialLinks';

describe('social links', () => {
  it('normalizes a full URL and adds https to a bare domain', () => {
    expect(normalizeSocialUrl('  https://Example.COM/user  ')).toEqual({
      ok: true,
      url: 'https://example.com/user',
    });
    expect(normalizeSocialUrl('example.com/profile')).toEqual({
      ok: true,
      url: 'https://example.com/profile',
    });
  });

  it('rejects unsafe and invalid URLs', () => {
    expect(normalizeSocialUrl('javascript:alert(1)').ok).toBe(false);
    expect(normalizeSocialUrl('data:text/html,<h1>x</h1>').ok).toBe(false);
    expect(normalizeSocialUrl('ftp://example.com/file').ok).toBe(false);
    expect(normalizeSocialUrl('not a url').ok).toBe(false);
    expect(normalizeSocialUrl('').ok).toBe(false);
  });

  it('migrates legacy object links to the array format in a stable order', () => {
    const links = normalizeSocialLinks({
      facebook: 'https://facebook.com/chatty',
      x: 'x.com/chatty',
      custom_site: 'https://example.com',
      unsafe: 'javascript:alert(1)',
    });
    expect(links).toEqual([
      { platform: 'Facebook', url: 'https://facebook.com/chatty' },
      { platform: 'X', url: 'https://x.com/chatty' },
      { platform: 'Custom Site', url: 'https://example.com/' },
    ]);
  });

  it('reads the canonical array format and supports custom platforms', () => {
    expect(
      normalizeSocialLinks([
        { platform: 'Bluesky', url: 'https://bsky.app/profile/chatty' },
        { platform: 'My Blog', url: 'https://blog.example.com' },
        { platform: 'Bad', url: 'data:text/html,x' },
      ]),
    ).toEqual([
      { platform: 'Bluesky', url: 'https://bsky.app/profile/chatty' },
      { platform: 'My Blog', url: 'https://blog.example.com/' },
    ]);
  });

  it('validates add/edit rows and ignores empty rows', () => {
    expect(
      validateSocialLinks([
        { platform: 'Mastodon', url: 'mastodon.social/@chatty' },
        { platform: '', url: '' },
        { platform: 'X', url: 'https://x.com/chatty' },
      ]),
    ).toEqual({
      ok: true,
      links: [
        { platform: 'Mastodon', url: 'https://mastodon.social/@chatty' },
        { platform: 'X', url: 'https://x.com/chatty' },
      ],
    });
    expect(validateSocialLinks([{ platform: '', url: 'https://x.com' }]).ok).toBe(false);
    expect(validateSocialLinks([{ platform: 'Bad', url: 'javascript:alert(1)' }]).ok).toBe(false);
    expect(validateSocialLinks([{ platform: 'x'.repeat(41), url: 'https://x.com' }]).ok).toBe(
      false,
    );
  });

  it('limits the number of links', () => {
    const rows = Array.from({ length: MAX_SOCIAL_LINKS + 1 }, (_, index) => ({
      platform: `Site ${index}`,
      url: `https://example.com/${index}`,
    }));
    expect(validateSocialLinks(rows).ok).toBe(false);
  });
});
