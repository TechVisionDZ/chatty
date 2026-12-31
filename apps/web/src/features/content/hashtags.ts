export interface HashtagSegment {
  readonly type: 'text' | 'hashtag';
  readonly value: string;
  readonly tag?: string;
}

const HASHTAG_PATTERN = /(^|[^\p{L}\p{N}_/#=])#([\p{L}\p{N}_]{1,50})/gu;

export function normalizeHashtag(tag: string): string {
  return tag.trim().replace(/^#+/, '').toLowerCase();
}

/**
 * Splits text into plain-text and hashtag segments while preserving the
 * original formatting. Mirrors the server-side extract_hashtags rule:
 * hashtags support Arabic, Cyrillic, Latin and other Unicode scripts and are
 * ignored inside URLs, e-mail addresses and mid-word hash characters.
 */
export function parseHashtags(text: string): HashtagSegment[] {
  if (!text) {
    return [];
  }
  const segments: HashtagSegment[] = [];
  let cursor = 0;
  const pattern = new RegExp(HASHTAG_PATTERN.source, HASHTAG_PATTERN.flags);
  let match = pattern.exec(text);
  while (match !== null) {
    const prefix = match[1] ?? '';
    const tag = match[2] ?? '';
    const hashtagStart = match.index + prefix.length;
    if (hashtagStart > cursor) {
      segments.push({ type: 'text', value: text.slice(cursor, hashtagStart) });
    }
    const raw = `#${tag}`;
    segments.push({
      type: 'hashtag',
      value: raw,
      tag: normalizeHashtag(tag),
    });
    cursor = hashtagStart + raw.length;
    match = pattern.exec(text);
  }
  if (cursor < text.length) {
    segments.push({ type: 'text', value: text.slice(cursor) });
  }
  return segments;
}

export function extractHashtags(text: string): string[] {
  const tags = new Set<string>();
  for (const segment of parseHashtags(text)) {
    if (segment.type === 'hashtag' && segment.tag) {
      tags.add(segment.tag);
    }
  }
  return [...tags];
}
