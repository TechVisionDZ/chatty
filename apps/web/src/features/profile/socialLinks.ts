export interface SocialLink {
  readonly platform: string;
  readonly url: string;
}

export const MAX_SOCIAL_LINKS = 10;
export const MAX_SOCIAL_PLATFORM_LENGTH = 40;
export const MAX_SOCIAL_URL_LENGTH = 500;

export const SOCIAL_LINK_SUGGESTIONS = [
  'Facebook',
  'X',
  'Instagram',
  'LinkedIn',
  'YouTube',
  'TikTok',
  'Telegram',
  'GitHub',
  'Website',
] as const;

const LEGACY_PLATFORM_LABELS: Readonly<Record<string, string>> = {
  facebook: 'Facebook',
  x: 'X',
  twitter: 'Twitter',
  instagram: 'Instagram',
  linkedin: 'LinkedIn',
  youtube: 'YouTube',
  tiktok: 'TikTok',
  telegram: 'Telegram',
  github: 'GitHub',
  website: 'Website',
};

type UrlResult =
  { readonly ok: true; readonly url: string } | { readonly ok: false; readonly error: string };

/** Normalizes one social URL and rejects unsafe or malformed values. */
export function normalizeSocialUrl(raw: string): UrlResult {
  const value = (raw ?? '').trim();
  if (!value) {
    return { ok: false, error: 'Social link URL is required.' };
  }
  if (value.length > MAX_SOCIAL_URL_LENGTH) {
    return { ok: false, error: 'Social link URL is too long.' };
  }
  if (/\s/.test(value)) {
    return { ok: false, error: 'Social link URL must not contain spaces.' };
  }
  const candidate = /^[a-z][a-z0-9+.-]*:/i.test(value) ? value : `https://${value}`;
  let parsed: URL;
  try {
    parsed = new URL(candidate);
  } catch {
    return { ok: false, error: 'Social link URL is invalid.' };
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    return { ok: false, error: 'Social links must use http or https URLs.' };
  }
  if (!parsed.hostname) {
    return { ok: false, error: 'Social link URL is invalid.' };
  }
  return { ok: true, url: parsed.toString() };
}

function legacyPlatformLabel(key: string): string {
  const lower = key.trim().toLowerCase();
  const known = LEGACY_PLATFORM_LABELS[lower];
  if (known) {
    return known;
  }
  return lower
    .replace(/[_-]+/g, ' ')
    .split(/\s+/)
    .filter(Boolean)
    .map((word) => word.charAt(0).toUpperCase() + word.slice(1))
    .join(' ');
}

function cleanPlatform(raw: string): string {
  return raw.trim().replace(/\s+/g, ' ');
}

/** Reads saved links and supports both the new array and the legacy object format. */
export function normalizeSocialLinks(raw: unknown): SocialLink[] {
  const links: SocialLink[] = [];
  const push = (platform: string, url: string) => {
    if (links.length >= MAX_SOCIAL_LINKS) {
      return;
    }
    const name = cleanPlatform(platform);
    if (!name || name.length > MAX_SOCIAL_PLATFORM_LENGTH) {
      return;
    }
    const normalized = normalizeSocialUrl(url);
    if (!normalized.ok) {
      return;
    }
    links.push({ platform: name, url: normalized.url });
  };

  if (Array.isArray(raw)) {
    for (const item of raw) {
      if (item && typeof item === 'object') {
        const record = item as Record<string, unknown>;
        if (typeof record.platform === 'string' && typeof record.url === 'string') {
          push(record.platform, record.url);
        }
      }
    }
  } else if (raw && typeof raw === 'object') {
    for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
      if (typeof value === 'string') {
        push(legacyPlatformLabel(key), value);
      }
    }
  }

  return links;
}

type ValidationResult =
  | { readonly ok: true; readonly links: SocialLink[] }
  | { readonly ok: false; readonly error: string };

/** Validates editor rows. Fully empty rows are ignored. */
export function validateSocialLinks(input: readonly SocialLink[]): ValidationResult {
  const links: SocialLink[] = [];
  for (const row of input) {
    const platform = cleanPlatform(row.platform ?? '');
    const url = (row.url ?? '').trim();
    if (!platform && !url) {
      continue;
    }
    if (!platform) {
      return { ok: false, error: 'Each social link needs a platform name.' };
    }
    if (platform.length > MAX_SOCIAL_PLATFORM_LENGTH) {
      return { ok: false, error: 'Platform name must be 40 characters or fewer.' };
    }
    const normalized = normalizeSocialUrl(url);
    if (!normalized.ok) {
      return { ok: false, error: `${platform}: ${normalized.error}` };
    }
    links.push({ platform, url: normalized.url });
  }
  if (links.length > MAX_SOCIAL_LINKS) {
    return { ok: false, error: `You can add up to ${MAX_SOCIAL_LINKS} social links.` };
  }
  return { ok: true, links };
}
