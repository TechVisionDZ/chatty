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
  PublishingIdentityType,
  ReactionSummary,
  ReactionType,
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
  readonly author_id: string | null;
  readonly actor_id?: string | null;
  readonly publishing_identity_type?: PublishingIdentityType | null;
  readonly publishing_identity_id?: string | null;
  readonly author_username?: string | null;
  readonly author_display_name?: string | null;
  readonly author_avatar_url?: string | null;
  readonly author_verified?: boolean | null;
  readonly author_is_private?: boolean | null;
  readonly author_is_vip?: boolean | null;
  readonly author_vip_title?: string | null;
  readonly content: string;
  readonly visibility: PostVisibility;
  readonly community_id: string | null;
  readonly page_id?: string | null;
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
  readonly is_archived?: boolean;
  readonly is_anonymous?: boolean;
  readonly shares_count?: number;
}

interface ProfileRow {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly verified: boolean;
  readonly is_private: boolean;
  readonly is_vip?: boolean;
  readonly vip_title?: string | null;
}

interface CommentRow {
  readonly id: string;
  readonly post_id: string;
  readonly author_id: string;
  readonly actor_id?: string | null;
  readonly publishing_identity_type?: PublishingIdentityType | null;
  readonly publishing_identity_id?: string | null;
  readonly author_username?: string | null;
  readonly author_display_name?: string | null;
  readonly author_avatar_url?: string | null;
  readonly author_verified?: boolean | null;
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

function identityTypeOf(row: {
  readonly publishing_identity_type?: PublishingIdentityType | null;
  readonly page_id?: string | null;
  readonly community_id?: string | null;
}): PublishingIdentityType {
  if (row.publishing_identity_type) {
    return row.publishing_identity_type;
  }
  if ('page_id' in row && row.page_id) {
    return 'page';
  }
  if (row.community_id) {
    return 'group';
  }
  return 'profile';
}

function authorFromIdentityRow(
  row: PostRow | CommentRow,
  profiles: ReadonlyMap<string, ProfileRow>,
): AuthorSummary {
  const id = row.publishing_identity_id ?? row.author_id ?? '';
  const profile = id ? profiles.get(id) : undefined;
  const displayName = row.author_display_name ?? profile?.display_name;
  if (!displayName) {
    return fallbackAuthor(id);
  }
  return {
    id,
    username: row.author_username ?? profile?.username ?? 'unknown',
    display_name: displayName,
    avatar_url: row.author_avatar_url ?? profile?.avatar_url ?? null,
    verified: Boolean(row.author_verified ?? profile?.verified),
    is_private: Boolean(('author_is_private' in row ? row.author_is_private : undefined) ?? profile?.is_private),
    is_vip: Boolean(('author_is_vip' in row ? row.author_is_vip : undefined) ?? profile?.is_vip),
    vip_title: ('author_vip_title' in row ? row.author_vip_title : undefined) ?? profile?.vip_title ?? null,
  };
}

async function fetchProfileMap(ids: readonly string[]): Promise<Map<string, ProfileRow>> {
  const unique = [...new Set(ids)];
  if (unique.length === 0) {
    return new Map();
  }
  const { data, error } = await supabase
    .from('profiles')
    .select('id, username, display_name, avatar_url, verified, is_private, is_vip, vip_title')
    .in('id', unique);
  throwIfError(error);
  const rows = (data ?? []) as unknown as ProfileRow[];
  return new Map(rows.map((row) => [row.id, row]));
}

interface ReactionRow {
  readonly post_id: string;
  readonly user_id: string;
  readonly reaction_type: ReactionType;
}

interface ShareRow {
  readonly post_id: string;
}

interface ViewerState {
  readonly viewerId: string | null;
  readonly liked: ReadonlySet<string>;
  readonly bookmarked: ReadonlySet<string>;
  readonly voted: ReadonlyMap<string, string>;
  readonly reactions: ReadonlyMap<string, readonly ReactionRow[]>;
  readonly shares: ReadonlyMap<string, number>;
}

async function fetchViewerState(
  postIds: readonly string[],
  viewerId: string | null,
): Promise<ViewerState> {
  const liked = new Set<string>();
  const bookmarked = new Set<string>();
  const voted = new Map<string, string>();
  if (!viewerId || postIds.length === 0) {
    return {
      viewerId,
      liked,
      bookmarked,
      voted,
      reactions: new Map(),
      shares: new Map(),
    };
  }

  const [likesResult, bookmarksResult, votesResult, reactionsResult, sharesResult] =
    await Promise.all([
      supabase.from('post_likes').select('post_id').eq('user_id', viewerId).in('post_id', postIds),
      supabase.from('bookmarks').select('post_id').eq('user_id', viewerId).in('post_id', postIds),
      supabase
        .from('poll_votes')
        .select('post_id, option_id')
        .eq('user_id', viewerId)
        .in('post_id', postIds),
      supabase
        .from('post_reactions')
        .select('post_id, user_id, reaction_type')
        .in('post_id', postIds),
      supabase.from('post_shares').select('post_id').in('post_id', postIds),
    ]);
  throwIfError(likesResult.error);
  throwIfError(bookmarksResult.error);
  throwIfError(votesResult.error);
  // Reaction and share tables were added by migration 16; keep feeds usable if absent.
  const reactionsByPost = new Map<string, ReactionRow[]>();
  for (const row of (reactionsResult.data ?? []) as unknown as ReactionRow[]) {
    const list = reactionsByPost.get(row.post_id) ?? [];
    list.push(row);
    reactionsByPost.set(row.post_id, list);
  }
  const sharesByPost = new Map<string, number>();
  for (const row of (sharesResult.data ?? []) as unknown as ShareRow[]) {
    sharesByPost.set(row.post_id, (sharesByPost.get(row.post_id) ?? 0) + 1);
  }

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
  return {
    viewerId,
    liked,
    bookmarked,
    voted,
    reactions: reactionsByPost,
    shares: sharesByPost,
  };
}

function buildReactionSummary(rows: readonly ReactionRow[]): ReactionSummary[] {
  const counts = new Map<ReactionType, number>();
  for (const row of rows) {
    counts.set(row.reaction_type, (counts.get(row.reaction_type) ?? 0) + 1);
  }
  return [...counts.entries()].map(([type, count]) => ({ type, count }));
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
    author_id: row.author_id ?? '',
    actor_id: row.actor_id ?? (identityTypeOf(row) === 'profile' ? (row.author_id ?? null) : null),
    publishing_identity_type: identityTypeOf(row),
    publishing_identity_id: row.publishing_identity_id ?? row.author_id ?? null,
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
    is_archived: Boolean(row.is_archived),
    is_anonymous: Boolean(row.is_anonymous),
    shares_count: Math.max(row.shares_count ?? 0, viewer.shares.get(row.id) ?? 0),
    reactions: buildReactionSummary(viewer.reactions.get(row.id) ?? []),
    myReaction:
      (viewer.reactions.get(row.id) ?? []).find((item) => item.user_id === viewer.viewerId)
        ?.reaction_type ?? null,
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

export async function hydratePosts(
  rows: readonly PostRow[],
  viewerId: string | null,
): Promise<Post[]> {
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
    const { data, error } = await supabase.rpc('get_posts', {
      p_post_ids: [...referencedIds],
      p_limit: 100,
    });
    throwIfError(error);
    referencedRows = (data ?? []) as unknown as PostRow[];
  }

  const allRows = [...rows, ...referencedRows];
  const allIds = [...new Set(allRows.map((row) => row.id))];

  const profileIds = allRows
    .filter((row) => identityTypeOf(row) === 'profile' && row.author_id)
    .map((row) => row.author_id as string);
  const [profiles, mediaResult, pollResult, viewer] = await Promise.all([
    fetchProfileMap(profileIds),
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
        authorFromIdentityRow(row, profiles),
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
  const { data, error } = await supabase.rpc('get_posts', {
    p_limit: limit,
    p_offset: offset,
    p_community_id: options.communityId ?? null,
    p_author_id: options.authorId ?? null,
    p_archived: false,
    p_include_hidden: false,
  });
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
  const { data: posts, error: postsError } = await supabase.rpc('get_posts', {
    p_post_ids: ids,
    p_limit: 100,
  });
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
  const { data, error } = await supabase.rpc('get_posts', { p_post_id: postId, p_limit: 1 });
  throwIfError(error);
  const rows = (data ?? []) as unknown as PostRow[];
  if (rows.length === 0) {
    return null;
  }
  const hydrated = await hydratePosts(rows, viewerId);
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

export interface HashtagOverview {
  readonly tag: string;
  readonly post_count: number;
  readonly short_count: number;
  readonly total_count: number;
  readonly weekly_count: number;
  readonly trending_score: number;
  readonly rank: number | null;
}

export async function fetchHashtagOverview(tag: string): Promise<HashtagOverview> {
  const normalized = tag.replace(/^#+/, '').trim().toLowerCase();
  const { data, error } = await supabase.rpc('get_hashtag_overview', {
    p_hashtag: normalized,
  });
  throwIfError(error);
  const row = (data ?? {}) as unknown as Partial<HashtagOverview>;
  return {
    tag: row.tag ?? normalized,
    post_count: Number(row.post_count ?? 0),
    short_count: Number(row.short_count ?? 0),
    total_count: Number(row.total_count ?? 0),
    weekly_count: Number(row.weekly_count ?? 0),
    trending_score: Number(row.trending_score ?? 0),
    rank: row.rank == null ? null : Number(row.rank),
  };
}

export async function fetchHashtagPosts(
  viewerId: string,
  tag: string,
  limit = 30,
): Promise<Post[]> {
  const normalized = tag.replace(/^#+/, '').trim().toLowerCase();
  const { data, error } = await supabase.rpc('get_hashtag_posts', {
    p_hashtag: normalized,
    p_limit: limit,
    p_offset: 0,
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

export async function fetchPagePosts(
  pageId: string,
  viewerId: string | null,
  limit = 20,
  offset = 0,
): Promise<Post[]> {
  const { data, error } = await supabase.rpc('get_page_posts', {
    p_page_id: pageId,
    p_limit: limit,
    p_offset: offset,
  });
  throwIfError(error);
  return hydratePosts((data ?? []) as unknown as PostRow[], viewerId);
}

export async function createPost(input: CreatePostInput): Promise<string> {
  if (input.pageId) {
    const { data, error } = await supabase.rpc('create_page_post', {
      p_page_id: input.pageId,
      p_content: input.content,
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
    });
    throwIfError(error);
    if (typeof data !== 'string' || !data) {
      throw new Error('The page post was created but no identifier was returned.');
    }
    return data;
  }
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
    p_is_anonymous: Boolean(input.isAnonymous && input.communityId),
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('The post was created but no identifier was returned.');
  }
  return data;
}

export async function updatePostContent(postId: string, content: string): Promise<void> {
  const { error } = await supabase.rpc('update_post_content', {
    p_post_id: postId,
    p_content: content,
  });
  throwIfError(error);
}

export async function deletePost(postId: string): Promise<void> {
  const { error } = await supabase.rpc('delete_post', { p_post_id: postId });
  throwIfError(error);
}

export async function setPostHidden(postId: string, hidden: boolean): Promise<void> {
  const { error } = await supabase.rpc('set_post_hidden', { p_post_id: postId, p_hidden: hidden });
  throwIfError(error);
}

export async function setPostArchived(postId: string, archived: boolean): Promise<void> {
  const { error } = await supabase.rpc('set_post_archived', {
    p_post_id: postId,
    p_archived: archived,
  });
  throwIfError(error);
}

export async function fetchArchivedPosts(viewerId: string): Promise<Post[]> {
  const { data, error } = await supabase.rpc('get_posts', {
    p_author_id: viewerId,
    p_archived: true,
    p_limit: 100,
  });
  throwIfError(error);
  return hydratePosts((data ?? []) as unknown as PostRow[], viewerId);
}

export async function setPostReaction(
  postId: string,
  _userId: string,
  reaction: ReactionType | null,
): Promise<void> {
  const { error } = await supabase.rpc('set_post_reaction', {
    p_post_id: postId,
    p_reaction_type: reaction,
  });
  throwIfError(error);
}

export async function recordPostShare(
  postId: string,
  _userId: string,
  targetType: 'feed' | 'community' | 'page' | 'link',
  targetId: string | null,
): Promise<void> {
  const { error } = await supabase.rpc('share_post', {
    p_post_id: postId,
    p_target_type: targetType,
    p_target_id: targetId,
  });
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

export async function revealAnonymousAuthor(postId: string): Promise<{
  author_id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
} | null> {
  const { data, error } = await supabase.rpc('reveal_anonymous_author', { p_post_id: postId });
  throwIfError(error);
  const row = Array.isArray(data) ? data[0] : data;
  return (
    (row as {
      author_id: string;
      username: string;
      display_name: string;
      avatar_url: string | null;
    } | null) ?? null
  );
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
  const { data, error } = await supabase.rpc('get_post_comments', { p_post_id: postId });
  throwIfError(error);
  const rows = (data ?? []) as unknown as CommentRow[];
  if (rows.length === 0) {
    return [];
  }

  const ids = rows.map((row) => row.id);
  const profileIds = rows
    .filter((row) => identityTypeOf(row) === 'profile' && row.author_id)
    .map((row) => row.author_id);
  const [profiles, likesResult] = await Promise.all([
    fetchProfileMapSafe(profileIds),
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

  return rows.map((row) => {
    const actorId = row.actor_id ?? row.author_id;
    const identityType = identityTypeOf(row);
    const identityId = row.publishing_identity_id ?? row.author_id;
    return {
      id: row.id,
      post_id: row.post_id,
      author_id: identityId,
      actor_id: actorId,
      publishing_identity_type: identityType,
      publishing_identity_id: identityId,
      parent_id: row.parent_id,
      content: row.content,
      likes_count: row.likes_count,
      is_hidden: row.is_hidden,
      created_at: row.created_at,
      updated_at: row.updated_at,
      edited_at: row.edited_at,
      author: authorFromIdentityRow(row, profiles),
      liked: likedIds.has(row.id),
    };
  });
}

export async function addComment(
  postId: string,
  _authorId: string,
  content: string,
  parentId: string | null = null,
): Promise<void> {
  const trimmed = content.trim();
  if (!trimmed) {
    throw new Error('Comment cannot be empty.');
  }
  const { error } = await supabase.rpc('create_comment', {
    p_post_id: postId,
    p_content: trimmed,
    p_parent_id: parentId,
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
  | 'posts'
  | 'post-videos'
  | 'stories'
  | 'community-media'
  | 'avatars'
  | 'covers'
  | 'shorts'
  | 'marketplace-media';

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
