import { supabase } from '@/lib/supabase';

import { uploadPublicMedia } from '@/features/content/api';
import type { UserProfile } from '@/features/social/types';

export interface ExtendedProfile extends UserProfile {
  readonly website: string | null;
  readonly location: string | null;
  readonly location_visible: boolean;
  readonly verified: boolean;
  readonly last_active_at: string | null;
  readonly deactivated_at?: string | null;
  readonly is_suspended?: boolean;
  readonly suspended_reason?: string | null;
}

export interface ProfileFormPatch {
  readonly display_name?: string;
  readonly bio?: string | null;
  readonly website?: string | null;
  readonly location?: string | null;
  readonly location_visible?: boolean;
  readonly is_private?: boolean;
  readonly avatar_url?: string | null;
  readonly cover_url?: string | null;
}

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export async function fetchMyProfile(userId: string): Promise<ExtendedProfile> {
  const { data, error } = await supabase.from('profiles').select('*').eq('id', userId).single();
  throwIfError(error);
  if (!data) {
    throw new Error('Profile not found.');
  }
  return data as unknown as ExtendedProfile;
}

export async function fetchProfileById(userId: string): Promise<ExtendedProfile | null> {
  const { data, error } = await supabase
    .from('profiles')
    .select('*')
    .eq('id', userId)
    .maybeSingle();
  throwIfError(error);
  return (data as unknown as ExtendedProfile | null) ?? null;
}

export async function updateMyProfile(
  userId: string,
  patch: ProfileFormPatch,
): Promise<ExtendedProfile> {
  const { data, error } = await supabase
    .from('profiles')
    .update(patch)
    .eq('id', userId)
    .select('*')
    .single();
  throwIfError(error);
  if (!data) {
    throw new Error('Profile update returned no row.');
  }
  return data as unknown as ExtendedProfile;
}

export async function uploadProfileImage(
  kind: 'avatar' | 'cover',
  userId: string,
  file: File,
): Promise<string> {
  const bucket = kind === 'avatar' ? 'avatars' : 'covers';
  const uploaded = await uploadPublicMedia(bucket, userId, file);
  const patch: ProfileFormPatch =
    kind === 'avatar' ? { avatar_url: uploaded.url } : { cover_url: uploaded.url };
  await updateMyProfile(userId, patch);
  return uploaded.url;
}

export async function fetchMyRoles(
  userId: string,
): Promise<{ readonly isAdmin: boolean; readonly isModerator: boolean }> {
  const { data, error } = await supabase.from('user_roles').select('role').eq('user_id', userId);
  throwIfError(error);
  const roles = ((data ?? []) as unknown as { role: string }[]).map((row) => row.role);
  return {
    isAdmin: roles.includes('admin'),
    isModerator: roles.includes('admin') || roles.includes('moderator'),
  };
}

export async function fetchFollowStatus(
  viewerId: string,
  targetId: string,
): Promise<'none' | 'pending' | 'accepted'> {
  const { data, error } = await supabase
    .from('follows')
    .select('status')
    .eq('follower_id', viewerId)
    .eq('following_id', targetId)
    .maybeSingle();
  throwIfError(error);
  const status = (data as { status?: unknown } | null)?.status;
  return status === 'accepted' || status === 'pending' ? status : 'none';
}

export async function blockUser(targetUserId: string): Promise<void> {
  const { error } = await supabase.rpc('block_user', { target_user_id: targetUserId });
  throwIfError(error);
}

export async function unblockUser(targetUserId: string): Promise<void> {
  const { error } = await supabase.rpc('unblock_user', { target_user_id: targetUserId });
  throwIfError(error);
}

export async function muteUser(targetUserId: string): Promise<void> {
  const { error } = await supabase.rpc('mute_user', { target_user_id: targetUserId });
  throwIfError(error);
}

export async function unmuteUser(targetUserId: string): Promise<void> {
  const { error } = await supabase.rpc('unmute_user', { target_user_id: targetUserId });
  throwIfError(error);
}

export interface BlockedOrMutedUser {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly blocked_at?: string;
  readonly muted_at?: string;
}

export async function fetchBlockedUsers(): Promise<BlockedOrMutedUser[]> {
  const { data, error } = await supabase.rpc('list_blocked_users');
  throwIfError(error);
  return (data ?? []) as unknown as BlockedOrMutedUser[];
}

export async function fetchMutedUsers(): Promise<BlockedOrMutedUser[]> {
  const { data, error } = await supabase.rpc('list_muted_users');
  throwIfError(error);
  return (data ?? []) as unknown as BlockedOrMutedUser[];
}

export async function isBlockedByMe(blockerId: string, blockedId: string): Promise<boolean> {
  const { data, error } = await supabase
    .from('blocks')
    .select('blocked_id')
    .eq('blocker_id', blockerId)
    .eq('blocked_id', blockedId)
    .maybeSingle();
  throwIfError(error);
  return Boolean(data);
}

export async function isMutedByMe(muterId: string, mutedId: string): Promise<boolean> {
  const { data, error } = await supabase
    .from('mutes')
    .select('muted_id')
    .eq('muter_id', muterId)
    .eq('muted_id', mutedId)
    .maybeSingle();
  throwIfError(error);
  return Boolean(data);
}
