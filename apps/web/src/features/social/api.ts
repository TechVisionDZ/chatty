import { supabase } from '@/lib/supabase';

import type {
  FollowRequest,
  ProfilePatch,
  RelationshipStatus,
  SearchUser,
  SuggestedUser,
  UserProfile,
} from './types';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

function parseRelationshipStatus(value: unknown): RelationshipStatus {
  return value === 'pending' || value === 'accepted' ? value : 'none';
}

export async function fetchProfile(userId: string): Promise<UserProfile> {
  const { data, error } = await supabase
    .from('profiles')
    .select(
      'id, username, display_name, bio, avatar_url, cover_url, is_private, followers_count, following_count, website, verified, created_at, updated_at, is_vip, vip_title',
    )
    .eq('id', userId)
    .maybeSingle();

  throwIfError(error);
  if (!data) {
    throw new Error('Profile not found.');
  }
  return data as UserProfile;
}

export async function updateProfile(userId: string, patch: ProfilePatch): Promise<UserProfile> {
  // Select only the public columns granted to signed-in users; `select('*')`
  // fails with "permission denied for table profiles" because private columns
  // (location, phone_number, ...) are intentionally not granted.
  const { data, error } = await supabase
    .from('profiles')
    .update(patch)
    .eq('id', userId)
    .select(
      'id, username, display_name, bio, avatar_url, cover_url, is_private, followers_count, following_count, website, verified, created_at, updated_at, is_vip, vip_title',
    )
    .single();

  throwIfError(error);
  if (!data) {
    throw new Error('Profile update returned no row.');
  }
  return data as UserProfile;
}

export async function searchUsers(
  query: string,
  options: {
    readonly cursorCreatedAt?: string;
    readonly cursorId?: string;
    readonly limit?: number;
  } = {},
): Promise<SearchUser[]> {
  const term = query.trim();
  if (!term) {
    return [];
  }

  const { data, error } = await supabase.rpc('search_users', {
    p_query: term,
    p_cursor_created_at: options.cursorCreatedAt ?? null,
    p_cursor_id: options.cursorId ?? null,
    p_limit: options.limit ?? 20,
  });

  throwIfError(error);
  return (data ?? []) as SearchUser[];
}

export async function getSuggestedUsers(limit = 20): Promise<SuggestedUser[]> {
  const { data, error } = await supabase.rpc('suggested_users', { p_limit: limit });

  throwIfError(error);
  return (data ?? []) as SuggestedUser[];
}

export async function getIncomingFollowRequests(limit = 50): Promise<FollowRequest[]> {
  const { data, error } = await supabase.rpc('incoming_follow_requests', { p_limit: limit });

  throwIfError(error);
  return (data ?? []) as FollowRequest[];
}

export async function followUser(targetUserId: string): Promise<RelationshipStatus> {
  const { data, error } = await supabase.rpc('follow_user', { target_user_id: targetUserId });

  throwIfError(error);
  const status = parseRelationshipStatus(data);
  if (status === 'none') {
    throw new Error('Follow request did not return a valid status.');
  }
  return status;
}

export async function unfollowUser(targetUserId: string): Promise<void> {
  const { error } = await supabase.rpc('unfollow_user', { target_user_id: targetUserId });
  throwIfError(error);
}

export async function acceptFollowRequest(followerId: string): Promise<void> {
  const { error } = await supabase.rpc('accept_follow_request', { follower_id: followerId });
  throwIfError(error);
}

export async function rejectFollowRequest(followerId: string): Promise<void> {
  const { error } = await supabase.rpc('reject_follow_request', { follower_id: followerId });
  throwIfError(error);
}
