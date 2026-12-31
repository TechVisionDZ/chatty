export interface OptionItem {
  readonly key: string;
  readonly label: string;
  readonly description?: string;
}

/** Built-in interests. Keys match the server validation list in migration 22. */
export const INTEREST_OPTIONS: readonly OptionItem[] = [
  { key: 'technology', label: 'Technology' },
  { key: 'ai', label: 'Artificial Intelligence' },
  { key: 'programming', label: 'Programming' },
  { key: 'science', label: 'Science' },
  { key: 'education', label: 'Education' },
  { key: 'business', label: 'Business' },
  { key: 'entrepreneurship', label: 'Entrepreneurship' },
  { key: 'gaming', label: 'Gaming' },
  { key: 'sports', label: 'Sports' },
  { key: 'health', label: 'Health and Wellness' },
  { key: 'culture', label: 'Culture' },
  { key: 'news', label: 'News' },
  { key: 'photography', label: 'Photography' },
  { key: 'design', label: 'Design' },
  { key: 'entertainment', label: 'Entertainment' },
  { key: 'travel', label: 'Travel' },
  { key: 'personal_development', label: 'Personal Development' },
  { key: 'lifestyle', label: 'Lifestyle' },
];

/** Optional "see more of" controls. */
export const RECOMMENDATION_SETTINGS: readonly (OptionItem & {
  readonly field:
    | 'prefer_educational'
    | 'prefer_informative'
    | 'prefer_tech_science'
    | 'prefer_followed_sources'
    | 'discover_new_creators'
    | 'prefer_diversity'
    | 'show_explanations';
})[] = [
  {
    field: 'prefer_educational',
    key: 'educational',
    label: 'Prioritize educational content',
    description: 'Give extra weight to educational posts and explainers.',
  },
  {
    field: 'prefer_informative',
    key: 'informative',
    label: 'Prioritize useful and informative posts',
    description: 'Boost posts with sources, links, media or longer explanations.',
  },
  {
    field: 'prefer_tech_science',
    key: 'tech_science',
    label: 'Show more technology and science content',
    description: 'Increase technology, AI, programming and science topics.',
  },
  {
    field: 'prefer_followed_sources',
    key: 'followed_sources',
    label: 'Show more posts from followed Pages and Groups',
    description: 'Prioritize content from sources you already follow.',
  },
  {
    field: 'discover_new_creators',
    key: 'new_creators',
    label: 'Discover new creators',
    description: 'Give more room to accounts outside your network.',
  },
  {
    field: 'prefer_diversity',
    key: 'diversity',
    label: 'Show more diverse topics',
    description: 'Reduce repeated authors and topics in one feed page.',
  },
  {
    field: 'show_explanations',
    key: 'explanations',
    label: 'Show recommendation explanations',
    description: 'Display a short reason why a post was recommended.',
  },
];

/** Categories a user can personally filter. Keys match the server list. */
export const HIDDEN_CATEGORY_OPTIONS: readonly OptionItem[] = [
  { key: 'immoral', label: 'Immoral or unethical' },
  { key: 'inappropriate', label: 'Inappropriate' },
  { key: 'offensive', label: 'Offensive' },
  { key: 'explicit', label: 'Explicit or sexually suggestive' },
  { key: 'violent', label: 'Violent or disturbing' },
  { key: 'abusive', label: 'Abusive or harassing' },
  { key: 'spam', label: 'Spam or misleading' },
  { key: 'low_quality', label: 'Low-quality or repetitive' },
  { key: 'unrelated', label: 'Unrelated to my interests' },
];

export const FILTER_STRENGTHS: readonly (OptionItem & {
  readonly key: 'off' | 'low' | 'medium' | 'high';
})[] = [
  { key: 'off', label: 'Off', description: 'No personal filtering. Safety rules still apply.' },
  { key: 'low', label: 'Light', description: 'Only clear moderation signals are filtered.' },
  {
    key: 'medium',
    label: 'Balanced',
    description: 'Combine moderation, reports and content signals.',
  },
  { key: 'high', label: 'Strong', description: 'Also reduce borderline and reported content.' },
];

export const FEEDBACK_LABELS: Readonly<Record<string, string>> = {
  not_interested: 'Not interested',
  show_less: 'Show less like this',
  hide_post: 'Hidden post',
  hide_author: 'Hidden account',
  hide_topic: 'Hidden topic',
};

export const MAX_CUSTOM_INTERESTS = 20;
export const MAX_CUSTOM_INTEREST_LENGTH = 40;

export interface CustomInterestResult {
  readonly value: string;
  readonly error: string | null;
}

/**
 * Mirrors the server validation in update_content_preferences so users get
 * immediate feedback. The server remains the source of truth.
 */
export function validateCustomInterest(raw: string): CustomInterestResult {
  const value = raw.trim();
  if (value.length < 1) {
    return { value, error: 'Enter an interest name.' };
  }
  if (value.length > MAX_CUSTOM_INTEREST_LENGTH) {
    return { value, error: `Use at most ${MAX_CUSTOM_INTEREST_LENGTH} characters.` };
  }
  if (/[<>{}"\\]/.test(value)) {
    return { value, error: 'Remove unsupported characters.' };
  }
  for (const char of value) {
    const code = char.charCodeAt(0);
    if (code < 32 || code === 127) {
      return { value, error: 'Remove unsupported characters.' };
    }
  }
  return { value, error: null };
}

export function normalizeTopicKey(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_\u0600-\u06ff]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, 40);
}
