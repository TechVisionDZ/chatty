import { supabase } from '@/lib/supabase';

import { uploadPublicMedia } from '@/features/content/api';
import type { UserProfile } from '@/features/social/types';

import { normalizeSocialLinks, type SocialLink } from './socialLinks';

export type PrivacyAudience = 'public' | 'followers' | 'friends' | 'private';

export type PrivacySettings = Readonly<Record<string, PrivacyAudience>>;

/** Personal profile fields added by migration 16 with their privacy setting key. */
export const EXTENDED_PROFILE_FIELDS = [
  { key: 'first_name', label: 'First name', kind: 'text' },
  { key: 'last_name', label: 'Last name', kind: 'text' },
  { key: 'dob', label: 'Date of birth', kind: 'date' },
  { key: 'gender', label: 'Gender', kind: 'text' },
  { key: 'marital_status', label: 'Marital status', kind: 'text' },
  { key: 'employment_status', label: 'Employment status', kind: 'text' },
  { key: 'job_title', label: 'Job title', kind: 'text' },
  { key: 'workplace', label: 'Workplace', kind: 'text' },
  { key: 'education', label: 'Education', kind: 'text' },
  { key: 'city', label: 'City', kind: 'text' },
  { key: 'country', label: 'Country', kind: 'text' },
  { key: 'interests', label: 'Interests (comma separated)', kind: 'list' },
  { key: 'age', label: 'Age', kind: 'text' },
  { key: 'phone_number', label: 'Phone number (private, +country code)', kind: 'text' },
] as const;

export type ExtendedProfileFieldKey = (typeof EXTENDED_PROFILE_FIELDS)[number]['key'];

export const PRIVACY_AUDIENCES: readonly PrivacyAudience[] = [
  'public',
  'followers',
  'friends',
  'private',
];

export interface ExtendedProfile extends UserProfile {
  readonly website: string | null;
  readonly location: string | null;
  readonly location_visible: boolean;
  readonly verified: boolean;
  readonly is_vip?: boolean;
  readonly vip_title?: string | null;
  readonly last_active_at: string | null;
  readonly deactivated_at?: string | null;
  readonly is_suspended?: boolean;
  readonly suspended_reason?: string | null;
  readonly first_name?: string | null;
  readonly last_name?: string | null;
  readonly dob?: string | null;
  readonly gender?: string | null;
  readonly marital_status?: string | null;
  readonly employment_status?: string | null;
  readonly job_title?: string | null;
  readonly workplace?: string | null;
  readonly education?: string | null;
  readonly city?: string | null;
  readonly country?: string | null;
  readonly interests?: readonly string[] | null;
  readonly age?: number | null;
  readonly phone_number?: string | null;
  readonly social_links?: readonly SocialLink[] | Readonly<Record<string, string>> | null;
  readonly privacy_settings?: PrivacySettings | null;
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
  readonly first_name?: string | null;
  readonly last_name?: string | null;
  readonly dob?: string | null;
  readonly gender?: string | null;
  readonly marital_status?: string | null;
  readonly employment_status?: string | null;
  readonly job_title?: string | null;
  readonly workplace?: string | null;
  readonly education?: string | null;
  readonly city?: string | null;
  readonly country?: string | null;
  readonly interests?: string[] | null;
  readonly age?: number | null;
  readonly phone_number?: string | null;
  readonly social_links?: readonly SocialLink[];
  readonly privacy_settings?: PrivacySettings;
}

export interface VerificationEvidence {
  readonly type?: string;
  readonly url?: string;
  readonly note?: string;
}

export interface VerificationApplication {
  readonly category?: string | null;
  readonly officialName?: string | null;
  readonly accountUsername?: string | null;
  readonly identificationInfo?: string | null;
  readonly evidence?: readonly VerificationEvidence[] | string[];
  readonly reason?: string | null;
  readonly proofDocuments?: string | null;
}

export interface VerificationRequest {
  readonly id: string;
  readonly user_id: string;
  readonly target_type: string;
  readonly target_id: string;
  readonly proof_documents: string | null;
  readonly category: string | null;
  readonly official_name: string | null;
  readonly account_username: string | null;
  readonly identification_info: string | null;
  readonly evidence: readonly unknown[] | null;
  readonly reason: string | null;
  readonly status: 'pending' | 'approved' | 'rejected';
  readonly rejection_reason: string | null;
  readonly reviewer_id: string | null;
  readonly reviewed_at: string | null;
  readonly created_at: string;
  readonly updated_at: string;
}

export async function fetchMyVerificationRequests(
  userId: string,
  targetType: 'profile' | 'page' = 'profile',
  targetId?: string,
): Promise<VerificationRequest[]> {
  const { data, error } = await supabase
    .from('verification_requests')
    .select('*')
    .eq('user_id', userId)
    .eq('target_type', targetType)
    .eq('target_id', targetId ?? userId)
    .order('created_at', { ascending: false });
  throwIfError(error);
  return (data ?? []) as unknown as VerificationRequest[];
}

export async function submitVerificationRequest(
  userId: string,
  input: string | VerificationApplication = '',
  target: { type?: 'profile' | 'page'; id?: string } = {},
): Promise<string> {
  const application = typeof input === 'string' ? { proofDocuments: input } : input;
  const evidence = Array.isArray(application.evidence)
    ? application.evidence.map((item) => (typeof item === 'string' ? { url: item } : item))
    : [];
  const { data, error } = await supabase.rpc('submit_verification_request', {
    p_target_type: target.type ?? 'profile',
    p_target_id: target.id ?? userId,
    p_proof_documents: application.proofDocuments?.trim() ?? '',
    p_category: application.category ?? null,
    p_official_name: application.officialName ?? null,
    p_account_username: application.accountUsername ?? null,
    p_identification_info: application.identificationInfo ?? null,
    p_evidence: evidence,
    p_reason: application.reason ?? null,
  });
  throwIfError(error);
  if (typeof data !== 'string') {
    throw new Error('Verification request was not created.');
  }
  return data;
}

export interface VerificationRequestRow {
  readonly id: string;
  readonly user_id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly target_type: string;
  readonly target_id: string;
  readonly target_name: string | null;
  readonly category: string | null;
  readonly official_name: string | null;
  readonly account_username: string | null;
  readonly identification_info: string | null;
  readonly evidence: readonly unknown[] | null;
  readonly reason: string | null;
  readonly proof_documents: string | null;
  readonly status: string;
  readonly rejection_reason: string | null;
  readonly reviewer_id: string | null;
  readonly reviewed_at: string | null;
  readonly created_at: string;
  readonly updated_at: string;
}

export async function listVerificationRequests(
  status: string = 'pending',
  limit = 100,
): Promise<VerificationRequestRow[]> {
  const { data, error } = await supabase.rpc('list_verification_requests', {
    p_status: status,
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as VerificationRequestRow[];
}

export async function reviewVerificationRequest(
  requestId: string,
  approve: boolean,
  rejectionReason?: string,
): Promise<void> {
  const { error } = await supabase.rpc('review_verification_request', {
    p_request_id: requestId,
    p_approve: approve,
    p_rejection_reason: rejectionReason ?? null,
  });
  throwIfError(error);
}

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export async function fetchMyProfile(): Promise<ExtendedProfile> {
  const { data, error } = await supabase.rpc('get_my_profile');
  throwIfError(error);
  const row = Array.isArray(data) ? data[0] : data;
  if (!row) {
    throw new Error('Profile not found.');
  }
  return row as unknown as ExtendedProfile;
}

export async function fetchProfileById(userId: string): Promise<ExtendedProfile | null> {
  const { data, error } = await supabase
    .from('profiles')
    .select(
      'id, username, display_name, bio, avatar_url, cover_url, is_private, followers_count, following_count, website, verified, created_at, updated_at, is_vip, vip_title',
    )
    .eq('id', userId)
    .maybeSingle();
  throwIfError(error);
  const row = data as unknown as ExtendedProfile | null;
  if (!row) {
    return null;
  }
  const { data: linkRows, error: linkError } = await supabase.rpc('get_profile_social_links', {
    p_user_id: userId,
  });
  throwIfError(linkError);
  const linkRow = (Array.isArray(linkRows) ? linkRows[0] : linkRows) as {
    social_links?: unknown;
  } | null;
  return { ...row, social_links: normalizeSocialLinks(linkRow?.social_links) };
}

export async function updateMyProfile(
  _userId: string,
  patch: ProfileFormPatch,
): Promise<ExtendedProfile> {
  const { data, error } = await supabase
    .from('profiles')
    .update(patch)
    .eq('id', _userId)
    .select(
      'id, username, display_name, bio, avatar_url, cover_url, is_private, followers_count, following_count, website, verified, created_at, updated_at, is_vip, vip_title',
    )
    .single();
  throwIfError(error);
  if (!data) {
    throw new Error('Profile update returned no row.');
  }
  const updated = data as unknown as ExtendedProfile;
  return patch.social_links !== undefined
    ? { ...updated, social_links: patch.social_links }
    : updated;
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
