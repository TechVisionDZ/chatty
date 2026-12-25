import { describe, expect, it } from 'vitest';

import { parseHash } from './router';

describe('parseHash', () => {
  it('defaults to the feed', () => {
    expect(parseHash('')).toMatchObject({ path: 'feed', segments: ['feed'] });
    expect(parseHash('#/')).toMatchObject({ path: 'feed' });
  });

  it('parses nested routes and ignores trailing slashes', () => {
    const location = parseHash('#/post/abc-123/');
    expect(location.path).toBe('post/abc-123');
    expect(location.segments).toEqual(['post', 'abc-123']);
  });

  it('parses query parameters', () => {
    const location = parseHash('#/explore?q=hello&tag=chatty');
    expect(location.path).toBe('explore');
    expect(location.query.get('q')).toBe('hello');
    expect(location.query.get('tag')).toBe('chatty');
  });
});
