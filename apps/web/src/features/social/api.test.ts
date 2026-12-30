import { beforeEach, describe, expect, it, vi } from 'vitest';

const { fromMock, rpcMock } = vi.hoisted(() => ({
  fromMock: vi.fn(),
  rpcMock: vi.fn(),
}));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: fromMock,
    rpc: rpcMock,
  },
}));

import {
  acceptFollowRequest,
  fetchProfile,
  followUser,
  getIncomingFollowRequests,
  getSuggestedUsers,
  rejectFollowRequest,
  searchUsers,
  unfollowUser,
  updateProfile,
} from './api';

beforeEach(() => {
  fromMock.mockReset();
  rpcMock.mockReset();
});

describe('social API', () => {
  it('returns an empty search result without calling the RPC for blank input', async () => {
    await expect(searchUsers('   ')).resolves.toEqual([]);
    expect(rpcMock).not.toHaveBeenCalled();
  });

  it('sends trimmed search parameters and returns rows', async () => {
    const rows = [{ id: 'user-2', username: 'bob', relationship_status: 'none' }];
    rpcMock.mockResolvedValue({ data: rows, error: null });

    await expect(searchUsers('  bob ', { limit: 10 })).resolves.toEqual(rows);
    expect(rpcMock).toHaveBeenCalledWith('search_users', {
      p_query: 'bob',
      p_cursor_created_at: null,
      p_cursor_id: null,
      p_limit: 10,
    });
  });

  it('fetches suggested users and incoming requests via RPC', async () => {
    rpcMock.mockResolvedValueOnce({ data: [{ id: 'user-3' }], error: null });
    rpcMock.mockResolvedValueOnce({ data: [{ follower_id: 'user-4' }], error: null });

    await expect(getSuggestedUsers()).resolves.toEqual([{ id: 'user-3' }]);
    await expect(getIncomingFollowRequests()).resolves.toEqual([{ follower_id: 'user-4' }]);
    expect(rpcMock).toHaveBeenNthCalledWith(1, 'suggested_users', { p_limit: 20 });
    expect(rpcMock).toHaveBeenNthCalledWith(2, 'incoming_follow_requests', { p_limit: 50 });
  });

  it('returns the server-assigned follow status', async () => {
    rpcMock.mockResolvedValue({ data: 'pending', error: null });

    await expect(followUser('user-2')).resolves.toBe('pending');
    expect(rpcMock).toHaveBeenCalledWith('follow_user', { target_user_id: 'user-2' });
  });

  it('rejects malformed follow status responses', async () => {
    rpcMock.mockResolvedValue({ data: 'bogus', error: null });

    await expect(followUser('user-2')).rejects.toThrow('valid status');
  });

  it('propagates Supabase errors with their message', async () => {
    rpcMock.mockResolvedValue({ data: null, error: { message: 'Interaction is not permitted' } });

    await expect(followUser('user-2')).rejects.toThrow('Interaction is not permitted');
  });

  it('calls mutation RPCs with the expected payloads', async () => {
    rpcMock.mockResolvedValue({ data: null, error: null });

    await unfollowUser('user-2');
    await acceptFollowRequest('user-5');
    await rejectFollowRequest('user-6');

    expect(rpcMock).toHaveBeenNthCalledWith(1, 'unfollow_user', { target_user_id: 'user-2' });
    expect(rpcMock).toHaveBeenNthCalledWith(2, 'accept_follow_request', { follower_id: 'user-5' });
    expect(rpcMock).toHaveBeenNthCalledWith(3, 'reject_follow_request', { follower_id: 'user-6' });
  });

  it('fetches a profile by id', async () => {
    const profile = { id: 'user-1', username: 'alice' };
    const maybeSingle = vi.fn().mockResolvedValue({ data: profile, error: null });
    const eq = vi.fn().mockReturnValue({ maybeSingle });
    const select = vi.fn().mockReturnValue({ eq });
    fromMock.mockReturnValue({ select });

    await expect(fetchProfile('user-1')).resolves.toEqual(profile);
    expect(fromMock).toHaveBeenCalledWith('profiles');
    expect(select).toHaveBeenCalledWith(
      'id, username, display_name, bio, avatar_url, cover_url, is_private, followers_count, following_count, website, verified, created_at, updated_at, is_vip, vip_title',
    );
    expect(eq).toHaveBeenCalledWith('id', 'user-1');
  });

  it('updates only the provided profile patch', async () => {
    const updated = { id: 'user-1', bio: 'Hello' };
    const single = vi.fn().mockResolvedValue({ data: updated, error: null });
    const select = vi.fn().mockReturnValue({ single });
    const eq = vi.fn().mockReturnValue({ select });
    const update = vi.fn().mockReturnValue({ eq });
    fromMock.mockReturnValue({ update });

    await expect(updateProfile('user-1', { bio: 'Hello' })).resolves.toEqual(updated);
    expect(update).toHaveBeenCalledWith({ bio: 'Hello' });
    expect(eq).toHaveBeenCalledWith('id', 'user-1');
  });

  it('throws when a profile is missing', async () => {
    const maybeSingle = vi.fn().mockResolvedValue({ data: null, error: null });
    const eq = vi.fn().mockReturnValue({ maybeSingle });
    const select = vi.fn().mockReturnValue({ eq });
    fromMock.mockReturnValue({ select });

    await expect(fetchProfile('missing')).rejects.toThrow('Profile not found');
  });
});
