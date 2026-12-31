import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export type FriendStatus = 'none' | 'pending_out' | 'pending_in' | 'friends';

export interface FriendUser {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly verified?: boolean;
  readonly is_vip?: boolean;
  readonly vip_title?: string | null;
}

export interface FriendRequestRow extends FriendUser {
  readonly id: string;
  readonly requester_id: string;
  readonly created_at: string;
}

export interface HiddenUserRow extends FriendUser {
  readonly hidden_at: string;
}

export async function fetchFriendStatus(targetId: string): Promise<FriendStatus> {
  const { data, error } = await supabase.rpc('friend_status', { p_target_id: targetId });
  throwIfError(error);
  if (data === 'friends' || data === 'pending_out' || data === 'pending_in' || data === 'none') {
    return data;
  }
  return 'none';
}

export async function sendFriendRequest(targetId: string): Promise<string | null> {
  const { data, error } = await supabase.rpc('send_friend_request', { p_target_id: targetId });
  throwIfError(error);
  return typeof data === 'string' ? data : null;
}

export async function respondFriendRequest(requestId: string, accept: boolean): Promise<void> {
  const { error } = await supabase.rpc('respond_friend_request', {
    p_request_id: requestId,
    p_accept: accept,
  });
  throwIfError(error);
}

export async function cancelFriendRequest(targetId: string): Promise<void> {
  const { error } = await supabase.rpc('cancel_friend_request', { p_target_id: targetId });
  throwIfError(error);
}

export async function removeFriend(targetId: string): Promise<void> {
  const { error } = await supabase.rpc('remove_friend', { p_target_id: targetId });
  throwIfError(error);
}

export async function fetchFriendRequests(): Promise<FriendRequestRow[]> {
  const { data, error } = await supabase.rpc('list_friend_requests');
  throwIfError(error);
  return (data ?? []) as unknown as FriendRequestRow[];
}

export async function fetchFriends(userId?: string): Promise<FriendUser[]> {
  const { data, error } = await supabase.rpc('list_friends', {
    p_user_id: userId ?? null,
  });
  throwIfError(error);
  return (data ?? []) as unknown as FriendUser[];
}

export async function isUserHidden(targetId: string): Promise<boolean> {
  const { data, error } = await supabase.rpc('is_user_hidden', { p_target_id: targetId });
  throwIfError(error);
  return Boolean(data);
}

export async function hideUser(targetId: string): Promise<void> {
  const { error } = await supabase.rpc('hide_user', { p_target_id: targetId });
  throwIfError(error);
}

export async function unhideUser(targetId: string): Promise<void> {
  const { error } = await supabase.rpc('unhide_user', { p_target_id: targetId });
  throwIfError(error);
}

export async function fetchHiddenUsers(): Promise<HiddenUserRow[]> {
  const { data, error } = await supabase.rpc('list_hidden_users');
  throwIfError(error);
  return (data ?? []) as unknown as HiddenUserRow[];
}
