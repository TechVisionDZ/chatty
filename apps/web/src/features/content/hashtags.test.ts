import { describe, expect, it } from 'vitest';

import { extractHashtags, normalizeHashtag, parseHashtags } from './hashtags';

describe('hashtag parsing', () => {
  it('detects Latin, Arabic and Russian hashtags', () => {
    expect(extractHashtags('Hello #Chatty #مرحبا #Привет #test_2')).toEqual([
      'chatty',
      'مرحبا',
      'привет',
      'test_2',
    ]);
  });

  it('ignores hashtags inside URLs and mid-word hashes', () => {
    expect(extractHashtags('See https://example.com/#fragment and foo#bar and a=b#c')).toEqual([]);
    expect(extractHashtags('Link https://example.com/path?x=1 #real')).toEqual(['real']);
  });

  it('preserves original text formatting and casing', () => {
    const input = 'Line one\n#Hello world #عالمي';
    const segments = parseHashtags(input);
    expect(segments.map((segment) => segment.value).join('')).toBe(input);
    expect(segments.filter((segment) => segment.type === 'hashtag')).toEqual([
      { type: 'hashtag', value: '#Hello', tag: 'hello' },
      { type: 'hashtag', value: '#عالمي', tag: 'عالمي' },
    ]);
  });

  it('normalizes leading hashes and whitespace', () => {
    expect(normalizeHashtag('  ##Chatty ')).toBe('chatty');
  });
});
