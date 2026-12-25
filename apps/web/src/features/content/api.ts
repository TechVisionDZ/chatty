import { supabase } from '@/lib/supabase';

import type {
  AuthorSummary,
  CommentItem,
  CreatePostInput,
  FollowListUser,
  MediaDraft,
  PollOption,
  Post,
  PostMedia,
  PostVisibility,
  TrendingTag,
} from './types';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

interface PostRow {
  readonly id: string;
  readonly author_id: string;
  readonly content: string;
  readonly visibility: PostVisibility;
  readonly community_id: string | null;
  readonly repost_of: string | null;
  readonly quoted_post_id: string | null;
  readonly link_url: string | null;
  readonly link_title: string | null;
  readonly link_description: string | null;
  readonly link_image: string | null;
  readonly location: string | null;
  readonly likes_count: number;
  readonly comments_count: number;
  readonly reposts_count: number;
  readonly created_at: string;
  readonly updated_at: string;
  readonly edited_at: string | null;
  readonly is_hidden: boolean;
}

interface ProfileRow {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly verified: boolean;
  readonly is_private: boolean;
}

interface CommentRow {
  readonly id: string;
  readonly post_id: string;
  readonly author_id: string;
  readonly parent_id: string | null;
  readonly content: string;
  readonly likes_count: number;
  readonly is_hidden: boolean;
  readonly created_at: string;
  readonly updated_at: string;
  readonly edited_at: string | null;
}

interface PollOptionRow {
  readonly id: string;
  readonly post_id: string;
  readonly option_text: string;
  readonly position: number;
  readonly votes_count: number;
}

function fallbackAuthor(id: string): AuthorSummary {
  return {
    id,
    username: 'unknown',
    display_name: 'Unavailable account',
    avatar_url: null,
    verified: false,
    is_private: false,
  };
}

function toAuthor(row: ProfileRow | undefined, id: string): AuthorSummary {
  if (!row) {
    return fallbackAuthor(id);
  }
  return {
    id: row.id,
    username: row.username,
    display_name: row.display_name,
    avatar_url: row.avatar_url,
    verified: Boolean(row.verified),
    is_private: Boolean(row.is_private),
  };
}

async function fetchProfileMap(ids: readonly string[]): Promise<Map<string, ProfileRow>> {
  const unique = [...new Set(ids)];
  if (unique.length === 0) {
    return new Map();
  }
  const { data, error } = await supabase
    .from('profiles')
    .select('id, username, display_name, avatar_url, verified, is_private')
    .in('id', unique);
  throwIfError(error);
  const rows = (data ?? []) as unknown as ProfileRow[];
  return new Map(rows.map((row) => [row.id, row]));
}

interface ViewerState {
  readonly liked: ReadonlySet<string>;
  readonly bookmarked: ReadonlySet<string>;
  readonly voted: ReadonlyMap<string, string>;
}

async function fetchViewerState(
  postIds: readonly string[],
  viewerId: string | null,
): Promise<ViewerState> {
  const liked = new Set<string>();
  const bookmarked = new Set<string>();
  const voted = new Map<string, string>();
  if (!viewerId || postIds.length === 0) {
    return { liked, bookmarked, voted };
  }

  const [likesResult, bookmarksResult, votesResult] = await Promise.all([
    supabase.from('post_likes').select('post_id').eq('user_id', viewerId).in('post_id', postIds),
    supabase.from('bookmarks').select('post_id').eq('user_id', viewerId).in('post_id', postIds),
    supabase
      .from('poll_votes')
      .select('post_id, option_id')
      .eq('user_id', viewerId)
      .in('post_id', postIds),
  ]);
  throwIfError(likesResult.error);
  throwIfError(bookmarksResult.error);
  throwIfError(votesResult.error);

  for (const row of (likesResult.data ?? []) as unknown as { post_id: string }[]) {
    liked.add(row.post_id);
  }
  for (const row of (bookmarksResult.data ?? []) as unknown as { post_id: string }[]) {
    bookmarked.add(row.post_id);
  }
  for (const row of (votesResult.data ?? []) as unknown as {
    post_id: string;
    option_id: string;
  }[]) {
    voted.set(row.post_id, row.option_id);
  }
  return { liked, bookmarked, voted };
}

function basePost(
  row: PostRow,
  author: AuthorSummary,
  media: readonly PostMedia[],
  poll: readonly PollOption[],
  viewer: ViewerState,
): Post {
  return {
    id: row.id,
    author_id: row.author_id,
    content: row.content,
    visibility: row.visibility,
    community_id: row.community_id,
    repost_of: row.repost_of,
    quoted_post_id: row.quoted_post_id,
    link_url: row.link_url,
    link_title: row.link_title,
    link_description: row.link_description,
    link_image: row.link_image,
    location: row.location,
    likes_count: row.likes_count,
    comments_count: row.comments_count,
    reposts_count: row.reposts_count,
    created_at: row.created_at,
    updated_at: row.updated_at,
    edited_at: row.edited_at,
    is_hidden: row.is_hidden,
    author,
    media,
    poll,
    liked: viewer.liked.has(row.id),
    bookmarked: viewer.bookmarked.has(row.id),
    votedOptionId: viewer.voted.get(row.id) ?? null,
    repost: null,
    quoted: null,
  };
}

async function hydratePosts(rows: readonly PostRow[], viewerId: string | null): Promise<Post[]> {
  if (rows.length === 0) {
    return [];
  }

  const rowIds = new Set(rows.map((row) => row.id));
  const referencedIds = new Set<string>();
  for (const row of rows) {
    if (row.repost_of && !rowIds.has(row.repost_of)) {
      referencedIds.add(row.repost_of);
    }
    if (row.quoted_post_id && !rowIds.has(row.quoted_post_id)) {
      referencedIds.add(row.quoted_post_id);
    }
  }

  let referencedRows: PostRow[] = [];
  if (referencedIds.size > 0) {
    const { data, error } = await supabase
      .from('posts')
      .select('*')
      .in('id', [...referencedIds]);
    throwIfError(error);
    referencedRows = (data ?? []) as unknown as PostRow[];
  }

  const allRows = [...rows, ...referencedRows];
  const allIds = [...new Set(allRows.map((row) => row.id))];

  const [profiles, mediaResult, pollResult, viewer] = await Promise.all([
    fetchProfileMap(allRows.map((row) => row.author_id)),
    supabase.from('post_media').select('*').in('post_id', allIds).order('position'),
    supabase.from('poll_options').select('*').in('post_id', allIds).order('position'),
    fetchViewerState(allIds, viewerId),
  ]);
  throwIfError(mediaResult.error);
  throwIfError(pollResult.error);

  const mediaByPost = new Map<string, PostMedia[]>();
  for (const item of (mediaResult.data ?? []) as unknown as PostMedia[]) {
    const list = mediaByPost.get(item.post_id) ?? [];
    list.push(item);
    mediaByPost.set(item.post_id, list);
  }
  const pollByPost = new Map<string, PollOption[]>();
  for (const item of (pollResult.data ?? []) as unknown as PollOptionRow[]) {
    const list = pollByPost.get(item.post_id) ?? [];
    list.push(item);
    pollByPost.set(item.post_id, list);
  }

  const bases = new Map<string, Post>();
  for (const row of allRows) {
    bases.set(
      row.id,
      basePost(
        row,
        toAuthor(profiles.get(row.author_id), row.author_id),
        mediaByPost.get(row.id) ?? [],
        pollByPost.get(row.id) ?? [],
        viewer,
      ),
    );
  }

  const resolveOneLevel = (id: string | null): Post | null => {
    if (!id) {
      return null;
    }
    const found = bases.get(id);
    if (!found) {
      return null;
    }
    return { ...found, repost: null, quoted: null };
  };

  return rows.flatMap((row) => {
    const base = bases.get(row.id);
    if (!base) {
      return [];
    }
    return [
      {
        ...base,
        repost: resolveOneLevel(row.repost_of),
        quoted: resolveOneLevel(row.quoted_post_id),
      },
    ];
  });
}

export interface FeedOptions {
  readonly limit?: number;
  readonly offset?: number;
  readonly communityId?: string | null;
  readonly authorId?: string | null;
}

export async function fetchFeed(viewerId: string, options: FeedOptions = {}): Promise<Post[]> {
  const limit = Math.min(Math.max(options.limit ?? 20, 1), 50);
  const offset = Math.max(options.offset ?? 0, 0);
  let query = supabase
    .from('posts')
    .select('*')
    .eq('is_hidden', false)
    .order('created_at', { ascending: false })
    .order('id', { ascending: false })
    .range(offset, offset + limit - 1);
  if (options.communityId) {
    query = query.eq('community_id', options.communityId);
  }
  if (options.authorId) {
    query = query.eq('author_id', options.authorId);
  }
  const { data, error } = await query;
  throwIfError(error);
  return hydratePosts((data ?? []) as unknown as PostRow[], viewerId);
}

export async function fetchBookmarkedPosts(viewerId: string): Promise<Post[]> {
  const { data, error } = await supabase
    .from('bookmarks')
    .select('post_id')
    .eq('user_id', viewerId)
    .order('created_at', { ascending: false })
    .limit(100);
  throwIfError(error);
  const ids = ((data ?? []) as unknown as { post_id: string }[]).map((row) => row.post_id);
  if (ids.length === 0) {
    return [];
  }
  const { data: posts, error: postsError } = await supabase.from('posts').select('*').in('id', ids);
  throwIfError(postsError);
  const rows = (posts ?? []) as unknown as PostRow[];
  const hydrated = await hydratePosts(rows, viewerId);
  const byId = new Map(hydrated.map((post) => [post.id, post]));
  return ids.flatMap((id) => {
    const post = byId.get(id);
    return post ? [post] : [];
  });
}

export async function fetchPost(postId: string, viewerId: string | null): Promise<Post | null> {
  const { data, error } = await supabase.from('posts').select('*').eq('id', postId).maybeSingle();
  throwIfError(error);
  if (!data) {
    return null;
  }
  const hydrated = await hydratePosts([data as unknown as PostRow], viewerId);
  return hydrated[0] ?? null;
}

export async function searchPosts(
  viewerId: string,
  query: string,
  hashtag: string | null = null,
  limit = 30,
): Promise<Post[]> {
  const term = query.trim();
  const tag = hashtag ? hashtag.replace(/^#/, '').trim().toLowerCase() : null;
  if (!term && !tag) {
    return [];
  }
  const { data, error } = await supabase.rpc('search_posts', {
    p_query: term || null,
    p_hashtag: tag,
    p_cursor_created_at: null,
    p_cursor_id: null,
    p_limit: limit,
  });
  throwIfError(error);
  return hydratePosts((data ?? []) as unknown as PostRow[], viewerId);
}

export async function fetchTrendingHashtags(limit = 10): Promise<TrendingTag[]> {
  const { data, error } = await supabase.rpc('trending_hashtags', {
    p_limit: limit,
    p_window_hours: 168,
  });
  throwIfError(error);
  return ((data ?? []) as unknown as { tag: string; post_count: number | string }[]).map((row) => ({
    tag: row.tag,
    post_count: Number(row.post_count),
  }));
}

export async function createPost(input: CreatePostInput): Promise<string> {
  const { data, error } = await supabase.rpc('create_post', {
    p_content: input.content,
    p_visibility: input.communityId ? 'community' : input.visibility,
    p_community_id: input.communityId,
    p_media: input.media.map((item) => ({
      type: item.media_type,
      storage_path: item.storage_path,
      url: item.url,
      thumbnail_url: item.thumbnail_url ?? null,
      width: item.width ?? null,
      height: item.height ?? null,
      duration_seconds: item.duration_seconds ?? null,
      alt_text: item.alt_text ?? null,
    })),
    p_poll_options: input.pollOptions,
    p_repost_of: input.repostOf,
    p_quoted_post_id: input.quotedPostId,
    p_location: input.location,
    p_link_url: input.linkUrl,
    p_link_title: input.linkTitle,
    p_link_description: input.linkDescription,
    p_link_image: input.linkImage,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('The post was created but no identifier was returned.');
  }
  return data;
}

export async function updatePostContent(postId: string, content: string): Promise<void> {
  const { error } = await supabase.from('posts').update({ content }).eq('id', postId);
  throwIfError(error);
}

export async function deletePost(postId: string): Promise<void> {
  const { error } = await supabase.from('posts').delete().eq('id', postId);
  throwIfError(error);
}

export async function setPostLike(postId: string, userId: string, liked: boolean): Promise<void> {
  if (liked) {
    const { error } = await supabase
      .from('post_likes')
      .insert({ post_id: postId, user_id: userId });
    throwIfError(error);
    return;
  }
  const { error } = await supabase
    .from('post_likes')
    .delete()
    .eq('post_id', postId)
    .eq('user_id', userId);
  throwIfError(error);
}

export async function setBookmark(
  postId: string,
  userId: string,
  bookmarked: boolean,
): Promise<void> {
  if (bookmarked) {
    const { error } = await supabase
      .from('bookmarks')
      .insert({ post_id: postId, user_id: userId, collection_id: null });
    throwIfError(error);
    return;
  }
  const { error } = await supabase
    .from('bookmarks')
    .delete()
    .eq('post_id', postId)
    .eq('user_id', userId);
  throwIfError(error);
}

export async function votePoll(optionId: string): Promise<void> {
  const { error } = await supabase.rpc('vote_poll', { p_option_id: optionId });
  throwIfError(error);
}

async function fetchProfileMapSafe(ids: readonly string[]): Promise<Map<string, ProfileRow>> {
  try {
    return await fetchProfileMap(ids);
  } catch {
    return new Map();
  }
}

export async function fetchComments(
  postId: string,
  viewerId: string | null,
): Promise<CommentItem[]> {
  const { data, error } = await supabase
    .from('comments')
    .select('*')
    .eq('post_id', postId)
    .order('created_at', { ascending: true });
  throwIfError(error);
  const rows = (data ?? []) as unknown as CommentRow[];
  if (rows.length === 0) {
    return [];
  }

  const ids = rows.map((row) => row.id);
  const [profiles, likesResult] = await Promise.all([
    fetchProfileMapSafe(rows.map((row) => row.author_id)),
    viewerId
      ? supabase
          .from('comment_likes')
          .select('comment_id')
          .eq('user_id', viewerId)
          .in('comment_id', ids)
      : Promise.resolve({ data: [], error: null }),
  ]);
  throwIfError(likesResult.error);
  const likedIds = new Set(
    ((likesResult.data ?? []) as unknown as { comment_id: string }[]).map((row) => row.comment_id),
  );

  return rows.map((row) => ({
    id: row.id,
    post_id: row.post_id,
    author_id: row.author_id,
    parent_id: row.parent_id,
    content: row.content,
    likes_count: row.likes_count,
    is_hidden: row.is_hidden,
    created_at: row.created_at,
    updated_at: row.updated_at,
    edited_at: row.edited_at,
    author: toAuthor(profiles.get(row.author_id), row.author_id),
    liked: likedIds.has(row.id),
  }));
}

export async function addComment(
  postId: string,
  authorId: string,
  content: string,
  parentId: string | null = null,
): Promise<void> {
  const trimmed = content.trim();
  if (!trimmed) {
    throw new Error('Comment cannot be empty.');
  }
  const { error } = await supabase.from('comments').insert({
    post_id: postId,
    author_id: authorId,
    parent_id: parentId,
    content: trimmed,
  });
  throwIfError(error);
}

export async function deleteComment(commentId: string): Promise<void> {
  const { error } = await supabase.from('comments').delete().eq('id', commentId);
  throwIfError(error);
}

export async function setCommentLike(
  commentId: string,
  userId: string,
  liked: boolean,
): Promise<void> {
  if (liked) {
    const { error } = await supabase
      .from('comment_likes')
      .insert({ comment_id: commentId, user_id: userId });
    throwIfError(error);
    return;
  }
  const { error } = await supabase
    .from('comment_likes')
    .delete()
    .eq('comment_id', commentId)
    .eq('user_id', userId);
  throwIfError(error);
}

export interface UploadedMedia {
  readonly storage_path: string;
  readonly url: string;
}

const MIME_EXTENSIONS: Readonly<Record<string, string>> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
  'image/gif': 'gif',
  'video/mp4': 'mp4',
  'video/webm': 'webm',
  'video/quicktime': 'mov',
  'application/pdf': 'pdf',
  'text/plain': 'txt',
  'application/zip': 'zip',
};

function safeExtension(file: File): string {
  const fromName = /\.([A-Za-z0-9]{2,5})$/.exec(file.name)?.[1]?.toLowerCase();
  if (fromName) {
    return fromName;
  }
  return MIME_EXTENSIONS[file.type] ?? 'bin';
}

export type PublicBucket =
  'posts' | 'post-videos' | 'stories' | 'community-media' | 'avatars' | 'covers';

export async function uploadPublicMedia(
  bucket: PublicBucket,
  userId: string,
  file: File,
): Promise<UploadedMedia> {
  const path = `${userId}/${bucket}-${crypto.randomUUID()}.${safeExtension(file)}`;
  const { error } = await supabase.storage.from(bucket).upload(path, file, {
    contentType: file.type || 'application/octet-stream',
    upsert: false,
  });
  throwIfError(error);
  const { data } = supabase.storage.from(bucket).getPublicUrl(path);
  return { storage_path: path, url: data.publicUrl };
}

export function toMediaDraft(item: UploadedMedia, mediaType: 'image' | 'video'): MediaDraft {
  return { media_type: mediaType, storage_path: item.storage_path, url: item.url };
}

export async function fetchFollowList(
  userId: string,
  kind: 'followers' | 'following',
  limit = 100,
): Promise<FollowListUser[]> {
  const { data, error } = await supabase.rpc('get_follow_list', {
    p_user_id: userId,
    p_kind: kind,
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as FollowListUser[];
}
