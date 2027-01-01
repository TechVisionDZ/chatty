import { uploadPublicMedia } from '@/features/content/api';
import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export interface ShortItem {
  readonly id: string;
  readonly author_id: string;
  readonly author_username: string;
  readonly author_display_name: string;
  readonly author_avatar_url: string | null;
  readonly author_verified: boolean;
  readonly caption: string | null;
  readonly video_url: string;
  readonly thumbnail_url: string | null;
  readonly duration_seconds: number | null;
  readonly views_count: number;
  readonly likes_count: number;
  readonly comments_count: number;
  readonly shares_count: number;
  readonly created_at: string;
  readonly liked_by_me: boolean;
  readonly hashtags: readonly string[] | null;
}

export interface ShortComment {
  readonly id: string;
  readonly short_id: string;
  readonly author_id: string;
  readonly author_username: string;
  readonly author_display_name: string;
  readonly author_avatar_url: string | null;
  readonly content: string;
  readonly parent_id: string | null;
  readonly created_at: string;
}

export async function fetchShortsFeed(
  options: {
    readonly limit?: number;
    readonly cursor?: string | null;
    readonly hashtag?: string | null;
    readonly authorId?: string | null;
  } = {},
): Promise<ShortItem[]> {
  const { data, error } = await supabase.rpc('get_shorts_feed', {
    p_limit: options.limit ?? 10,
    p_cursor: options.cursor ?? null,
    p_hashtag: options.hashtag ?? null,
    p_author_id: options.authorId ?? null,
  });
  throwIfError(error);
  return (data ?? []) as unknown as ShortItem[];
}

export async function fetchShortComments(shortId: string): Promise<ShortComment[]> {
  const { data, error } = await supabase.rpc('get_short_comments', {
    p_short_id: shortId,
    p_limit: 100,
    p_offset: 0,
  });
  throwIfError(error);
  return (data ?? []) as unknown as ShortComment[];
}

export async function uploadShortVideo(
  userId: string,
  file: File,
  thumbnail: File | null,
  caption: string,
): Promise<string> {
  const allowedTypes = ['video/mp4', 'video/webm', 'video/quicktime'];
  if (!allowedTypes.includes(file.type)) {
    throw new Error('Video must be MP4, WebM or MOV.');
  }
  if (file.size > 100 * 1024 * 1024) {
    throw new Error('Video must be 100 MB or smaller.');
  }
  if (thumbnail) {
    if (!thumbnail.type.startsWith('image/')) {
      throw new Error('Thumbnail must be an image.');
    }
    if (thumbnail.size > 5 * 1024 * 1024) {
      throw new Error('Thumbnail must be 5 MB or smaller.');
    }
  }
  const media = await uploadPublicMedia('shorts', userId, file);
  let thumbnailUrl: string | null = null;
  if (thumbnail) {
    const thumb = await uploadPublicMedia('shorts', userId, thumbnail);
    thumbnailUrl = thumb.url;
  }
  const { data, error } = await supabase.rpc('create_short', {
    p_video_path: media.storage_path,
    p_video_url: media.url,
    p_thumbnail_url: thumbnailUrl,
    p_caption: caption.trim() || null,
    p_duration_seconds: null,
    p_visibility: 'public',
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Short creation returned no identifier.');
  }
  return data;
}

export async function deleteShort(shortId: string): Promise<void> {
  const { error } = await supabase.rpc('delete_short', { p_short_id: shortId });
  throwIfError(error);
}

export async function recordShortView(shortId: string, completed = false): Promise<number> {
  const { data, error } = await supabase.rpc('record_short_view', {
    p_short_id: shortId,
    p_completed: completed,
  });
  throwIfError(error);
  return typeof data === 'number' ? data : 0;
}

export async function toggleShortLike(shortId: string): Promise<boolean> {
  const { data, error } = await supabase.rpc('toggle_short_like', { p_short_id: shortId });
  throwIfError(error);
  return Boolean(data);
}

export async function addShortComment(
  shortId: string,
  content: string,
  parentId: string | null = null,
): Promise<string> {
  const { data, error } = await supabase.rpc('add_short_comment', {
    p_short_id: shortId,
    p_content: content.trim(),
    p_parent_id: parentId,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Comment could not be created.');
  }
  return data;
}

export async function deleteShortComment(commentId: string): Promise<void> {
  const { error } = await supabase.rpc('delete_short_comment', { p_comment_id: commentId });
  throwIfError(error);
}
