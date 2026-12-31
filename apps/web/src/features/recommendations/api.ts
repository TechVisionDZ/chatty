import { hydratePosts } from '@/features/content/api';
import type { Post } from '@/features/content/types';
import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export type FilterStrength = 'off' | 'low' | 'medium' | 'high';

export interface ContentPreferences {
  readonly user_id: string;
  readonly interests: readonly string[];
  readonly custom_interests: readonly string[];
  readonly prefer_educational: boolean;
  readonly prefer_informative: boolean;
  readonly prefer_tech_science: boolean;
  readonly prefer_followed_sources: boolean;
  readonly discover_new_creators: boolean;
  readonly prefer_diversity: boolean;
  readonly filter_strength: FilterStrength;
  readonly hidden_categories: readonly string[];
  readonly show_explanations: boolean;
  readonly updated_at: string;
}

export type ContentPreferencesPatch = Partial<
  Omit<ContentPreferences, 'user_id' | 'updated_at'>
>;

export function defaultContentPreferences(userId: string): ContentPreferences {
  return {
    user_id: userId,
    interests: [],
    custom_interests: [],
    prefer_educational: true,
    prefer_informative: true,
    prefer_tech_science: false,
    prefer_followed_sources: true,
    discover_new_creators: true,
    prefer_diversity: true,
    filter_strength: 'medium',
    hidden_categories: [],
    show_explanations: true,
    updated_at: new Date(0).toISOString(),
  };
}

function toPreferences(row: Record<string, unknown>): ContentPreferences {
  return {
    user_id: String(row.user_id ?? ''),
    interests: Array.isArray(row.interests) ? (row.interests as string[]) : [],
    custom_interests: Array.isArray(row.custom_interests) ? (row.custom_interests as string[]) : [],
    prefer_educational: Boolean(row.prefer_educational),
    prefer_informative: Boolean(row.prefer_informative),
    prefer_tech_science: Boolean(row.prefer_tech_science),
    prefer_followed_sources: Boolean(row.prefer_followed_sources),
    discover_new_creators: Boolean(row.discover_new_creators),
    prefer_diversity: Boolean(row.prefer_diversity),
    filter_strength: (row.filter_strength as FilterStrength) ?? 'medium',
    hidden_categories: Array.isArray(row.hidden_categories)
      ? (row.hidden_categories as string[])
      : [],
    show_explanations: Boolean(row.show_explanations),
    updated_at: String(row.updated_at ?? new Date(0).toISOString()),
  };
}

export async function fetchContentPreferences(userId: string): Promise<ContentPreferences> {
  const { data, error } = await supabase.rpc('get_my_content_preferences');
  throwIfError(error);
  const rows = (data ?? []) as unknown as Record<string, unknown>[];
  const first = rows[0];
  return first ? toPreferences(first) : defaultContentPreferences(userId);
}

export async function saveContentPreferences(
  patch: ContentPreferencesPatch,
): Promise<ContentPreferences> {
  const { data, error } = await supabase.rpc('update_content_preferences', {
    p_payload: patch,
  });
  throwIfError(error);
  const rows = (data ?? []) as unknown as Record<string, unknown>[];
  const first = rows[0];
  if (!first) {
    throw new Error('Content preferences were not saved.');
  }
  return toPreferences(first);
}

export interface RecommendedPost extends Post {
  readonly recommendation_reason: string;
  readonly recommendation_topics: readonly string[];
}

export interface RecommendedPage {
  readonly id: string;
  readonly name: string;
  readonly username: string;
  readonly description: string | null;
  readonly avatar_url: string | null;
  readonly cover_url: string | null;
  readonly category: string | null;
  readonly followers_count: number;
  readonly recommendation_reason: string;
}

export interface RecommendedGroup {
  readonly id: string;
  readonly slug: string;
  readonly name: string;
  readonly description: string | null;
  readonly avatar_url: string | null;
  readonly cover_url: string | null;
  readonly members_count: number;
  readonly is_private: boolean;
  readonly recommendation_reason: string;
}

export interface RecommendedAccount {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly bio: string | null;
  readonly avatar_url: string | null;
  readonly verified: boolean;
  readonly is_vip: boolean;
  readonly followers_count: number;
  readonly mutual_count: number;
  readonly recommendation_reason: string;
}

export type RecommendationMode = 'home' | 'explore';

export async function fetchRecommendedPosts(
  viewerId: string,
  mode: RecommendationMode = 'home',
  limit = 20,
  offset = 0,
): Promise<RecommendedPost[]> {
  const { data, error } = await supabase.rpc('get_recommended_posts', {
    p_mode: mode,
    p_limit: limit,
    p_offset: offset,
  });
  throwIfError(error);
  const rows = (data ?? []) as unknown as Record<string, unknown>[];
  const hydrated = await hydratePosts(rows as never, viewerId);
  const metaById = new Map(
    rows.map((row) => [
      String(row.id),
      {
        reason: String(row.recommendation_reason ?? 'Recommended for you'),
        topics: Array.isArray(row.recommendation_topics)
          ? (row.recommendation_topics as string[])
          : [],
      },
    ]),
  );
  return hydrated.map((post) => {
    const meta = metaById.get(post.id);
    return {
      ...post,
      recommendation_reason: meta?.reason ?? 'Recommended for you',
      recommendation_topics: meta?.topics ?? [],
    };
  });
}

export async function fetchRecommendedPages(
  limit = 6,
  offset = 0,
): Promise<RecommendedPage[]> {
  const { data, error } = await supabase.rpc('get_recommended_pages', {
    p_limit: limit,
    p_offset: offset,
  });
  throwIfError(error);
  return ((data ?? []) as RecommendedPage[]).map((row) => ({
    ...row,
    followers_count: Number(row.followers_count ?? 0),
  }));
}

export async function fetchRecommendedGroups(
  limit = 6,
  offset = 0,
): Promise<RecommendedGroup[]> {
  const { data, error } = await supabase.rpc('get_recommended_groups', {
    p_limit: limit,
    p_offset: offset,
  });
  throwIfError(error);
  return ((data ?? []) as RecommendedGroup[]).map((row) => ({
    ...row,
    members_count: Number(row.members_count ?? 0),
  }));
}

export async function fetchRecommendedAccounts(
  limit = 6,
  offset = 0,
): Promise<RecommendedAccount[]> {
  const { data, error } = await supabase.rpc('get_recommended_accounts', {
    p_limit: limit,
    p_offset: offset,
  });
  throwIfError(error);
  return ((data ?? []) as RecommendedAccount[]).map((row) => ({
    ...row,
    followers_count: Number(row.followers_count ?? 0),
    mutual_count: Number(row.mutual_count ?? 0),
  }));
}

export type FeedbackType =
  | 'not_interested'
  | 'show_less'
  | 'hide_post'
  | 'hide_author'
  | 'hide_topic';

export interface ContentFeedbackRecord {
  readonly id: string;
  readonly feedback: FeedbackType;
  readonly post_id: string | null;
  readonly author_id: string | null;
  readonly topic: string | null;
  readonly created_at: string;
  readonly author_username: string | null;
  readonly author_display_name: string | null;
  readonly author_avatar_url: string | null;
  readonly post_preview: string | null;
}

export async function recordContentFeedback(input: {
  readonly feedback: FeedbackType;
  readonly postId?: string | null;
  readonly authorId?: string | null;
  readonly topic?: string | null;
}): Promise<string> {
  const { data, error } = await supabase.rpc('record_content_feedback', {
    p_post_id: input.postId ?? null,
    p_author_id: input.authorId ?? null,
    p_topic: input.topic ?? null,
    p_feedback: input.feedback,
  });
  throwIfError(error);
  return String(data ?? '');
}

export async function fetchHiddenContent(limit = 100): Promise<ContentFeedbackRecord[]> {
  const { data, error } = await supabase.rpc('get_my_content_feedback', {
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as ContentFeedbackRecord[];
}

export async function deleteContentFeedback(feedbackId: string): Promise<boolean> {
  const { data, error } = await supabase.rpc('delete_content_feedback', {
    p_feedback_id: feedbackId,
  });
  throwIfError(error);
  return Boolean(data);
}
