import { supabase } from '@/lib/supabase';

import { uploadPublicMedia } from '@/features/content/api';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export interface StoryActor {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
}

export interface StoryItem {
  readonly id: string;
  readonly author_id: string;
  readonly media_type: 'image' | 'video';
  readonly storage_path: string;
  readonly url: string;
  readonly thumbnail_url: string | null;
  readonly caption: string | null;
  readonly privacy: 'public' | 'followers';
  readonly is_hidden: boolean;
  readonly created_at: string;
  readonly expires_at: string;
  readonly author: StoryActor;
  readonly seenByMe: boolean;
}

interface StoryRow {
  readonly id: string;
  readonly author_id: string;
  readonly media_type: 'image' | 'video';
  readonly storage_path: string;
  readonly url: string;
  readonly thumbnail_url: string | null;
  readonly caption: string | null;
  readonly privacy: 'public' | 'followers';
  readonly is_hidden: boolean;
  readonly created_at: string;
  readonly expires_at: string;
}

export async function listActiveStories(viewerId: string): Promise<StoryItem[]> {
  const { data, error } = await supabase
    .from('stories')
    .select('*')
    .gt('expires_at', new Date().toISOString())
    .order('created_at', { ascending: false })
    .limit(80);
  throwIfError(error);
  const rows = (data ?? []) as unknown as StoryRow[];
  if (rows.length === 0) {
    return [];
  }
  const authorIds = [...new Set(rows.map((row) => row.author_id))];
  const storyIds = rows.map((row) => row.id);
  const [profilesResult, viewsResult] = await Promise.all([
    supabase.from('profiles').select('id, username, display_name, avatar_url').in('id', authorIds),
    supabase
      .from('story_views')
      .select('story_id')
      .eq('viewer_id', viewerId)
      .in('story_id', storyIds),
  ]);
  throwIfError(profilesResult.error);
  throwIfError(viewsResult.error);

  const authors = new Map(
    (
      (profilesResult.data ?? []) as unknown as {
        id: string;
        username: string;
        display_name: string;
        avatar_url: string | null;
      }[]
    ).map((row) => [row.id, row]),
  );
  const seen = new Set(
    ((viewsResult.data ?? []) as unknown as { story_id: string }[]).map((row) => row.story_id),
  );
  return rows.map((row) => {
    const author = authors.get(row.author_id);
    return {
      ...row,
      author: {
        id: row.author_id,
        username: author?.username ?? 'unknown',
        display_name: author?.display_name ?? 'Unavailable account',
        avatar_url: author?.avatar_url ?? null,
      },
      seenByMe: seen.has(row.id) || row.author_id === viewerId,
    };
  });
}

export async function createStory(
  userId: string,
  file: File,
  caption: string,
  privacy: 'public' | 'followers',
): Promise<string> {
  const mediaType = file.type.startsWith('video/') ? 'video' : 'image';
  const uploaded = await uploadPublicMedia('stories', userId, file);
  const { data, error } = await supabase.rpc('create_story', {
    p_media_type: mediaType,
    p_storage_path: uploaded.storage_path,
    p_url: uploaded.url,
    p_thumbnail_url: null,
    p_caption: caption.trim() || null,
    p_privacy: privacy,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Story was created but no identifier was returned.');
  }
  return data;
}

export async function deleteStory(storyId: string): Promise<void> {
  const { error } = await supabase.from('stories').delete().eq('id', storyId);
  throwIfError(error);
}

export async function recordStoryView(storyId: string, viewerId: string): Promise<void> {
  const { error } = await supabase
    .from('story_views')
    .insert({ story_id: storyId, viewer_id: viewerId });
  if (error && !error.message.toLowerCase().includes('duplicate')) {
    throw new Error(error.message);
  }
}

export async function fetchStoryViewers(storyId: string): Promise<StoryActor[]> {
  const { data, error } = await supabase
    .from('story_views')
    .select('viewer_id')
    .eq('story_id', storyId);
  throwIfError(error);
  const ids = ((data ?? []) as unknown as { viewer_id: string }[]).map((row) => row.viewer_id);
  if (ids.length === 0) {
    return [];
  }
  const { data: profileRows, error: profileError } = await supabase
    .from('profiles')
    .select('id, username, display_name, avatar_url')
    .in('id', ids);
  throwIfError(profileError);
  return (profileRows ?? []) as unknown as StoryActor[];
}
