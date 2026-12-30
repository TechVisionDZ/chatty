import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  fetchMyProfile: vi.fn(),
  fetchProfileById: vi.fn(),
  fetchMyVerificationRequests: vi.fn(),
  submitVerificationRequest: vi.fn(),
  fetchFeed: vi.fn(),
  fetchBookmarkedPosts: vi.fn(),
  fetchArchivedPosts: vi.fn(),
  fetchFollowList: vi.fn(),
}));

vi.mock('@/features/profile/api', async (importOriginal) => {
  const original = await importOriginal<Record<string, unknown>>();
  return {
    ...original,
    fetchMyProfile: mocks.fetchMyProfile,
    fetchProfileById: mocks.fetchProfileById,
    fetchMyVerificationRequests: mocks.fetchMyVerificationRequests,
    submitVerificationRequest: mocks.submitVerificationRequest,
  };
});
vi.mock('@/features/content/api', () => ({
  fetchFeed: mocks.fetchFeed,
  fetchBookmarkedPosts: mocks.fetchBookmarkedPosts,
  fetchArchivedPosts: mocks.fetchArchivedPosts,
  fetchFollowList: mocks.fetchFollowList,
}));
vi.mock('@/features/content/components/PostCard', () => ({
  PostCard: () => <div />,
}));
vi.mock('@/features/messages/api', () => ({
  getOrCreateDirectConversation: vi.fn(),
}));
vi.mock('@/features/social/api', () => ({
  followUser: vi.fn(),
  unfollowUser: vi.fn(),
}));
vi.mock('@/lib/supabase', () => ({ supabase: { from: vi.fn() } }));

import { ProfilePage } from './ProfilePage';

beforeEach(() => {
  mocks.fetchMyProfile.mockReset();
  mocks.fetchMyVerificationRequests.mockReset();
  mocks.fetchFeed.mockReset();
  mocks.fetchBookmarkedPosts.mockReset();
  mocks.fetchArchivedPosts.mockReset();
  mocks.fetchFollowList.mockReset();
  mocks.fetchFeed.mockResolvedValue([]);
  mocks.fetchMyVerificationRequests.mockResolvedValue([]);
});

const ownerProfile = {
  id: 'user-1',
  username: 'younes',
  display_name: 'Younes Meliani',
  bio: null,
  avatar_url: null,
  cover_url: null,
  is_private: false,
  followers_count: 1,
  following_count: 0,
  created_at: '2026-01-01T00:00:00Z',
  website: null,
  location: null,
  location_visible: false,
  verified: true,
  is_vip: true,
  vip_title: 'المالك الشخصي ل Chatty',
  last_active_at: null,
  first_name: 'Younes',
  privacy_settings: {},
};

describe('ProfilePage social features', () => {
  it('shows the yellow VIP badge and verification mark on the owner profile', async () => {
    mocks.fetchMyProfile.mockResolvedValue(ownerProfile);

    render(<ProfilePage currentUserId="user-1" profileId={null} />);

    expect(await screen.findByText('المالك الشخصي ل Chatty')).toBeInTheDocument();
    expect(screen.getByLabelText('Verified account')).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Verification' })).toBeInTheDocument();
  });

  it('shows the verification request interface for an unverified profile', async () => {
    mocks.fetchMyProfile.mockResolvedValue({ ...ownerProfile, verified: false });

    render(<ProfilePage currentUserId="user-1" profileId={null} />);

    expect(await screen.findByRole('button', { name: 'Request verification' })).toBeInTheDocument();
    expect(screen.getByLabelText('Verification proof')).toBeInTheDocument();
  });
});
