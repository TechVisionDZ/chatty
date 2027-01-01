/** Small presentation helpers shared across feature modules. */

export function errorMessage(cause: unknown): string {
  if (cause instanceof Error && cause.message) {
    return cause.message;
  }
  if (typeof cause === 'string' && cause) {
    return cause;
  }
  return 'Something went wrong. Please try again.';
}

export function formatCount(value: number): string {
  if (!Number.isFinite(value) || value <= 0) {
    return '0';
  }
  if (value >= 1_000_000) {
    return `${(value / 1_000_000).toFixed(1).replace(/\.0$/, '')}M`;
  }
  if (value >= 1_000) {
    return `${(value / 1_000).toFixed(1).replace(/\.0$/, '')}K`;
  }
  return String(Math.trunc(value));
}

export function formatRelativeTime(
  iso: string,
  now: number = Date.now(),
  locale?: string,
): string {
  const timestamp = Date.parse(iso);
  if (Number.isNaN(timestamp)) {
    return '';
  }
  const seconds = Math.max(0, Math.floor((now - timestamp) / 1000));
  if (seconds < 60) {
    if (!locale) {
      return 'just now';
    }
    return new Intl.RelativeTimeFormat(locale, { numeric: 'auto' }).format(0, 'second');
  }
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) {
    if (!locale) {
      return `${minutes}m`;
    }
    return new Intl.RelativeTimeFormat(locale, { numeric: 'auto' }).format(-minutes, 'minute');
  }
  const hours = Math.floor(minutes / 60);
  if (hours < 24) {
    if (!locale) {
      return `${hours}h`;
    }
    return new Intl.RelativeTimeFormat(locale, { numeric: 'auto' }).format(-hours, 'hour');
  }
  const days = Math.floor(hours / 24);
  if (days < 7) {
    if (!locale) {
      return `${days}d`;
    }
    return new Intl.RelativeTimeFormat(locale, { numeric: 'auto' }).format(-days, 'day');
  }
  const date = new Date(timestamp);
  return date.toLocaleDateString(locale, { month: 'short', day: 'numeric', year: 'numeric' });
}

export function formatFileSize(bytes: number): string {
  if (bytes >= 1024 * 1024) {
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }
  if (bytes >= 1024) {
    return `${Math.round(bytes / 1024)} KB`;
  }
  return `${bytes} B`;
}

export function classNames(...values: ReadonlyArray<string | false | null | undefined>): string {
  return values.filter(Boolean).join(' ');
}

export function parseHashtags(text: string): string[] {
  const tags: string[] = [];
  const pattern = /#([A-Za-z0-9_]{1,50})/g;
  let match: RegExpExecArray | null = pattern.exec(text);
  while (match) {
    const tag = match[1]?.toLowerCase();
    if (tag && !tags.includes(tag)) {
      tags.push(tag);
    }
    match = pattern.exec(text);
  }
  return tags;
}
