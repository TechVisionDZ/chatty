import { describe, expect, it } from 'vitest';

import {
  classNames,
  formatCount,
  formatFileSize,
  formatRelativeTime,
  parseHashtags,
} from './format';

describe('format helpers', () => {
  it('formats counts compactly', () => {
    expect(formatCount(0)).toBe('0');
    expect(formatCount(999)).toBe('999');
    expect(formatCount(1_200)).toBe('1.2K');
    expect(formatCount(2_000_000)).toBe('2M');
    expect(formatCount(-5)).toBe('0');
  });

  it('formats relative timestamps', () => {
    const now = Date.parse('2026-06-10T12:00:00Z');
    expect(formatRelativeTime('2026-06-10T11:59:40Z', now)).toBe('just now');
    expect(formatRelativeTime('2026-06-10T11:45:00Z', now)).toBe('15m');
    expect(formatRelativeTime('2026-06-10T09:00:00Z', now)).toBe('3h');
    expect(formatRelativeTime('2026-06-05T12:00:00Z', now)).toBe('5d');
    expect(formatRelativeTime('not-a-date', now)).toBe('');
  });

  it('formats file sizes', () => {
    expect(formatFileSize(500)).toBe('500 B');
    expect(formatFileSize(2048)).toBe('2 KB');
    expect(formatFileSize(3 * 1024 * 1024)).toBe('3.0 MB');
  });

  it('extracts unique lowercase hashtags in order of appearance', () => {
    expect(parseHashtags('Hello #Chatty and #chatty plus #Build_2026!')).toEqual([
      'chatty',
      'build_2026',
    ]);
    expect(parseHashtags('no tags here')).toEqual([]);
  });

  it('joins truthy class names', () => {
    expect(classNames('a', false, null, undefined, 'b')).toBe('a b');
  });
});
