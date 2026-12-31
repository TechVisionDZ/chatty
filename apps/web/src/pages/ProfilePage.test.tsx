import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  fetchMyProfile: vi.fn(),
  fetchProfileById: vi.fn(),
  updateMyProfile: vi.fn(),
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
    updateMyProfile: mocks.updateMyProfile,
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
  mocks.fetchProfileById.mockReset();
  mocks.updateMyProfile.mockReset();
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
  it('shows the compact gold owner shield without the owner-title text', async () => {
    mocks.fetchMyProfile.mockResolvedValue(ownerProfile);

    render(<ProfilePage currentUserId="user-1" profileId={null} />);

    expect(await screen.findByLabelText('Verified Platform owner')).toBeInTheDocument();
    expect(screen.queryByText('المالك الشخصي ل Chatty')).not.toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Verification' })).toBeInTheDocument();
  });

  it('shows the verification request interface for an unverified profile', async () => {
    mocks.fetchMyProfile.mockResolvedValue({ ...ownerProfile, verified: false });

    render(<ProfilePage currentUserId="user-1" profileId={null} />);

    expect(await screen.findByRole('button', { name: 'Next' })).toBeInTheDocument();
  });

  it('shows saved custom social links on a public profile and hides unsafe links', async () => {
    mocks.fetchProfileById.mockResolvedValue({
      ...ownerProfile,
      verified: false,
      is_vip: false,
      social_links: [
        { platform: 'Bluesky', url: 'https://bsky.app/profile/chatty' },
        { platform: 'Bad', url: 'javascript:alert(1)' },
      ],
    });

    render(<ProfilePage currentUserId="user-1" profileId="user-2" />);

    const link = await screen.findByRole('link', { name: 'https://bsky.app/profile/chatty' });
    expect(link).toHaveAttribute('href', 'https://bsky.app/profile/chatty');
    expect(link).toHaveAttribute('target', '_blank');
    expect(screen.queryByText('Bad:')).not.toBeInTheDocument();
  });

  it('adds and saves a custom social link from the editor', async () => {
    mocks.fetchMyProfile.mockResolvedValue({
      ...ownerProfile,
      social_links: [{ platform: 'GitHub', url: 'https://github.com/chatty' }],
      privacy_settings: {},
    });
    mocks.updateMyProfile.mockImplementation(async (_id, patch) => ({
      ...ownerProfile,
      ...patch,
    }));

    render(<ProfilePage currentUserId="user-1" profileId={null} />);

    fireEvent.click(await screen.findByRole('button', { name: 'Edit profile' }));
    fireEvent.click(screen.getByRole('button', { name: 'Add link' }));
    fireEvent.change(screen.getAllByLabelText('Platform')[1]!, { target: { value: 'Mastodon' } });
    fireEvent.change(screen.getAllByLabelText('URL')[1]!, {
      target: { value: 'mastodon.social/@chatty' },
    });
    fireEvent.click(screen.getByRole('button', { name: 'Save profile' }));

    await waitFor(() =>
      expect(mocks.updateMyProfile).toHaveBeenCalledWith(
        'user-1',
        expect.objectContaining({
          social_links: [
            { platform: 'GitHub', url: 'https://github.com/chatty' },
            { platform: 'Mastodon', url: 'https://mastodon.social/@chatty' },
          ],
        }),
      ),
    );
  });

  it('rejects an unsafe social link before saving', async () => {
    mocks.fetchMyProfile.mockResolvedValue(ownerProfile);

    render(<ProfilePage currentUserId="user-1" profileId={null} />);

    fireEvent.click(await screen.findByRole('button', { name: 'Edit profile' }));
    fireEvent.click(screen.getByRole('button', { name: 'Add link' }));
    fireEvent.change(screen.getByLabelText('Platform'), { target: { value: 'Bad' } });
    fireEvent.change(screen.getByLabelText('URL'), { target: { value: 'javascript:alert(1)' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save profile' }));

    expect(await screen.findByRole('alert')).toHaveTextContent(/http or https/i);
    expect(mocks.updateMyProfile).not.toHaveBeenCalled();
  });
});
