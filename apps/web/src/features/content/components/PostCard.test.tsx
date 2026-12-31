import { fireEvent, render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';

vi.mock('@/features/content/api', () => ({
  createPost: vi.fn(),
  deletePost: vi.fn(),
  recordPostShare: vi.fn(),
  setBookmark: vi.fn(),
  setPostArchived: vi.fn(),
  setPostHidden: vi.fn(),
  setPostReaction: vi.fn(),
  updatePostContent: vi.fn(),
  votePoll: vi.fn(),
}));
vi.mock('@/features/pages/api', () => ({ fetchMyPages: vi.fn().mockResolvedValue([]) }));
vi.mock('@/features/communities/api', () => ({
  listMyCommunities: vi.fn().mockResolvedValue([]),
}));
vi.mock('@/features/moderation/api', () => ({
  REPORT_REASONS: [],
  reportContent: vi.fn(),
}));

import type { Post } from '@/features/content/types';
import { PostCard } from './PostCard';

function post(overrides: Partial<Post> = {}): Post {
  return {
    id: 'post-1',
    author_id: 'user-1',
    content: 'Hello Chatty',
    visibility: 'public',
    community_id: null,
    repost_of: null,
    quoted_post_id: null,
    link_url: null,
    link_title: null,
    link_description: null,
    link_image: null,
    location: null,
    likes_count: 0,
    comments_count: 0,
    reposts_count: 0,
    created_at: '2026-01-01T00:00:00Z',
    updated_at: '2026-01-01T00:00:00Z',
    edited_at: null,
    is_hidden: false,
    is_archived: false,
    is_anonymous: false,
    shares_count: 0,
    reactions: [],
    myReaction: null,
    author: {
      id: 'user-1',
      username: 'younes',
      display_name: 'Younes',
      avatar_url: null,
      verified: true,
      is_private: false,
      is_vip: true,
      vip_title: 'المالك الشخصي ل Chatty',
    },
    media: [],
    poll: [],
    liked: false,
    bookmarked: false,
    votedOptionId: null,
    repost: null,
    quoted: null,
    ...overrides,
  };
}

describe('PostCard social features', () => {
  it('shows the VIP title, blue verification mark, management and sharing actions', () => {
    render(<PostCard post={post()} currentUserId="user-1" onChanged={vi.fn()} />);

    expect(screen.queryByText('المالك الشخصي ل Chatty')).not.toBeInTheDocument();
    expect(screen.getByLabelText('Verified Platform owner')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Edit' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Hide' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Archive' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /share post/i })).toBeInTheDocument();
  });

  it('opens a picker with all seven emoji reactions', () => {
    render(<PostCard post={post()} currentUserId="user-2" onChanged={vi.fn()} />);

    fireEvent.click(screen.getByRole('button', { name: /react to post/i }));

    const items = screen.getAllByRole('menuitem');
    expect(items).toHaveLength(7);
    expect(items.map((item) => item.getAttribute('aria-label'))).toEqual([
      'React with Like',
      'React with Love',
      'React with Haha',
      'React with Wow',
      'React with Sad',
      'React with Angry',
      'React with Support',
    ]);
  });

  it('masks the author of an anonymous group post', () => {
    render(
      <PostCard
        post={post({ is_anonymous: true, community_id: 'c-1' })}
        currentUserId="user-2"
        onChanged={vi.fn()}
      />,
    );

    expect(screen.getByText('Anonymous member')).toBeInTheDocument();
    expect(screen.queryByText('Younes')).not.toBeInTheDocument();
  });
});
