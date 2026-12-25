export type PostVisibility = 'public' | 'followers' | 'private' | 'community';

export interface AuthorSummary {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly verified: boolean;
  readonly is_private: boolean;
}

export interface PostMedia {
  readonly id: string;
  readonly post_id: string;
  readonly media_type: 'image' | 'video';
  readonly storage_path: string;
  readonly url: string;
  readonly thumbnail_url: string | null;
  readonly width: number | null;
  readonly height: number | null;
  readonly duration_seconds: number | null;
  readonly alt_text: string | null;
  readonly position: number;
}

export type MediaDraft = Pick<PostMedia, 'media_type' | 'storage_path' | 'url'> &
  Partial<Pick<PostMedia, 'thumbnail_url' | 'width' | 'height' | 'duration_seconds' | 'alt_text'>>;

export interface PollOption {
  readonly id: string;
  readonly post_id: string;
  readonly option_text: string;
  readonly position: number;
  readonly votes_count: number;
}

export interface Post {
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
  readonly author: AuthorSummary;
  readonly media: readonly PostMedia[];
  readonly poll: readonly PollOption[];
  readonly liked: boolean;
  readonly bookmarked: boolean;
  readonly votedOptionId: string | null;
  readonly repost: Post | null;
  readonly quoted: Post | null;
}

export interface CommentItem {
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
  readonly author: AuthorSummary;
  readonly liked: boolean;
}

export interface TrendingTag {
  readonly tag: string;
  readonly post_count: number;
}

export interface CreatePostInput {
  readonly content: string;
  readonly visibility: PostVisibility;
  readonly communityId: string | null;
  readonly media: readonly MediaDraft[];
  readonly pollOptions: readonly string[] | null;
  readonly repostOf: string | null;
  readonly quotedPostId: string | null;
  readonly location: string | null;
  readonly linkUrl: string | null;
  readonly linkTitle: string | null;
  readonly linkDescription: string | null;
  readonly linkImage: string | null;
}

export const EMPTY_POST_INPUT: CreatePostInput = {
  content: '',
  visibility: 'public',
  communityId: null,
  media: [],
  pollOptions: null,
  repostOf: null,
  quotedPostId: null,
  location: null,
  linkUrl: null,
  linkTitle: null,
  linkDescription: null,
  linkImage: null,
};

export interface FollowListUser {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly bio: string | null;
  readonly is_private: boolean;
  readonly verified: boolean;
  readonly is_following: boolean;
  readonly followed_at: string;
}
