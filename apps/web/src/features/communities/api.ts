import { uploadPublicMedia } from '@/features/content/api';
import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export interface CommunitySummary {
  readonly id: string;
  readonly slug: string;
  readonly name: string;
  readonly description: string | null;
  readonly avatar_url: string | null;
  readonly cover_url: string | null;
  readonly is_private: boolean;
  readonly members_count: number;
  readonly created_at: string;
  readonly is_member?: boolean;
}

export interface CommunityDetails extends CommunitySummary {
  readonly owner_id: string;
  readonly rules: string | null;
  readonly updated_at: string;
}

export interface CommunityMember {
  readonly community_id: string;
  readonly user_id: string;
  readonly role: 'owner' | 'admin' | 'moderator' | 'member';
  readonly status: 'active' | 'pending' | 'banned' | 'invited';
  readonly joined_at: string;
  readonly username: string | null;
  readonly display_name: string | null;
  readonly avatar_url: string | null;
}

export interface CommunityInvitation {
  readonly id: string;
  readonly community_id: string;
  readonly inviter_id: string;
  readonly invitee_id: string;
  readonly status: 'pending' | 'accepted' | 'declined' | 'cancelled';
  readonly created_at: string;
  readonly community_name: string | null;
  readonly community_slug: string | null;
  readonly inviter_username: string | null;
}

export const COMMUNITY_ROLES = ['admin', 'moderator', 'member'] as const;
export type CommunityRole = (typeof COMMUNITY_ROLES)[number];

export async function searchCommunities(query: string, limit = 30): Promise<CommunitySummary[]> {
  const { data, error } = await supabase.rpc('search_communities', {
    p_query: query.trim() || null,
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as CommunitySummary[];
}

export async function listMyCommunities(userId: string): Promise<CommunitySummary[]> {
  const { data: memberships, error: membershipError } = await supabase
    .from('community_members')
    .select('community_id')
    .eq('user_id', userId)
    .eq('status', 'active');
  throwIfError(membershipError);
  const ids = ((memberships ?? []) as unknown as { community_id: string }[]).map(
    (row) => row.community_id,
  );
  if (ids.length === 0) {
    return [];
  }
  const { data, error } = await supabase.from('communities').select('*').in('id', ids);
  throwIfError(error);
  return ((data ?? []) as unknown as CommunitySummary[]).map((community) => ({
    ...community,
    is_member: true,
  }));
}

async function attachMemberProfiles(
  rows: readonly Omit<CommunityMember, 'username' | 'display_name' | 'avatar_url'>[],
): Promise<CommunityMember[]> {
  if (rows.length === 0) {
    return [];
  }
  const ids = [...new Set(rows.map((row) => row.user_id))];
  const { data, error } = await supabase
    .from('profiles')
    .select('id, username, display_name, avatar_url')
    .in('id', ids);
  throwIfError(error);
  const profiles = new Map(
    (
      (data ?? []) as unknown as {
        id: string;
        username: string;
        display_name: string;
        avatar_url: string | null;
      }[]
    ).map((row) => [row.id, row]),
  );
  return rows.map((row) => {
    const profile = profiles.get(row.user_id);
    return {
      ...row,
      username: profile?.username ?? null,
      display_name: profile?.display_name ?? null,
      avatar_url: profile?.avatar_url ?? null,
    };
  });
}

export interface CommunityDetailPayload {
  readonly community: CommunityDetails | null;
  readonly members: readonly CommunityMember[];
  readonly myMembership: CommunityMember | null;
  readonly isModerator: boolean;
}

export async function fetchCommunityDetail(
  communityId: string,
  userId: string,
): Promise<CommunityDetailPayload> {
  const { data, error } = await supabase
    .from('communities')
    .select('*')
    .eq('id', communityId)
    .maybeSingle();
  throwIfError(error);
  if (!data) {
    return { community: null, members: [], myMembership: null, isModerator: false };
  }
  const community = data as unknown as CommunityDetails;
  const { data: memberRows, error: memberError } = await supabase
    .from('community_members')
    .select('community_id, user_id, role, status, joined_at')
    .eq('community_id', communityId)
    .order('joined_at', { ascending: true });
  throwIfError(memberError);
  const members = await attachMemberProfiles(
    (memberRows ?? []) as unknown as Omit<
      CommunityMember,
      'username' | 'display_name' | 'avatar_url'
    >[],
  );
  const myMembership = members.find((member) => member.user_id === userId) ?? null;
  const isModerator =
    myMembership?.status === 'active' &&
    (myMembership.role === 'owner' ||
      myMembership.role === 'admin' ||
      myMembership.role === 'moderator');
  return { community, members, myMembership, isModerator };
}

export async function createCommunity(
  slug: string,
  name: string,
  description: string | null,
  isPrivate: boolean,
): Promise<string> {
  const { data, error } = await supabase.rpc('create_community', {
    p_slug: slug.trim().toLowerCase(),
    p_name: name.trim(),
    p_description: description?.trim() || null,
    p_is_private: isPrivate,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Community was created but no identifier was returned.');
  }
  return data;
}

export interface CommunityEditPatch {
  readonly name?: string;
  readonly description?: string | null;
  readonly rules?: string | null;
  readonly is_private?: boolean;
  readonly avatar_url?: string | null;
  readonly cover_url?: string | null;
}

export async function updateCommunity(
  communityId: string,
  patch: CommunityEditPatch,
): Promise<void> {
  const { error } = await supabase.from('communities').update(patch).eq('id', communityId);
  throwIfError(error);
}

export async function uploadCommunityImage(
  kind: 'avatar' | 'cover',
  communityId: string,
  userId: string,
  file: File,
): Promise<string> {
  if (file.size > 10 * 1024 * 1024) {
    throw new Error('Image must be 10 MB or smaller.');
  }
  if (!/^image\/(jpeg|png|webp|gif)$/.test(file.type)) {
    throw new Error('Use a JPEG, PNG, WebP or GIF image.');
  }
  const uploaded = await uploadPublicMedia('community-media', userId, file);
  await updateCommunity(
    communityId,
    kind === 'avatar' ? { avatar_url: uploaded.url } : { cover_url: uploaded.url },
  );
  return uploaded.url;
}

export async function joinCommunity(communityId: string): Promise<'active' | 'pending'> {
  const { data, error } = await supabase.rpc('join_community', { p_community_id: communityId });
  throwIfError(error);
  return data === 'pending' ? 'pending' : 'active';
}

export async function leaveCommunity(communityId: string): Promise<void> {
  const { error } = await supabase.rpc('leave_community', { p_community_id: communityId });
  throwIfError(error);
}

export async function approveCommunityRequest(
  communityId: string,
  userId: string,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('approve_community_request', {
    p_community_id: communityId,
    p_user_id: userId,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function rejectCommunityRequest(
  communityId: string,
  userId: string,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('reject_community_request', {
    p_community_id: communityId,
    p_user_id: userId,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function inviteToCommunity(communityId: string, inviteeId: string): Promise<void> {
  const { error } = await supabase.rpc('invite_to_community', {
    p_community_id: communityId,
    p_invitee_id: inviteeId,
  });
  throwIfError(error);
}

export async function listMyInvitations(userId: string): Promise<CommunityInvitation[]> {
  const { data, error } = await supabase
    .from('community_invitations')
    .select('*')
    .eq('invitee_id', userId)
    .eq('status', 'pending')
    .order('created_at', { ascending: false });
  throwIfError(error);
  const rows = (data ?? []) as unknown as Omit<
    CommunityInvitation,
    'community_name' | 'community_slug' | 'inviter_username'
  >[];
  if (rows.length === 0) {
    return [];
  }
  // Private communities are not directly selectable until joined, so names
  // come from the inviter-visible invitation context; fall back to null.
  const communityIds = [...new Set(rows.map((row) => row.community_id))];
  const inviterIds = [...new Set(rows.map((row) => row.inviter_id))];
  const [communitiesResult, invitersResult] = await Promise.all([
    supabase.from('communities').select('id, name, slug').in('id', communityIds),
    supabase.from('profiles').select('id, username').in('id', inviterIds),
  ]);
  const communities = new Map(
    ((communitiesResult.data ?? []) as unknown as { id: string; name: string; slug: string }[]).map(
      (row) => [row.id, row],
    ),
  );
  const inviters = new Map(
    ((invitersResult.data ?? []) as unknown as { id: string; username: string }[]).map((row) => [
      row.id,
      row.username,
    ]),
  );
  return rows.map((row) => ({
    ...row,
    community_name: communities.get(row.community_id)?.name ?? null,
    community_slug: communities.get(row.community_id)?.slug ?? null,
    inviter_username: inviters.get(row.inviter_id) ?? null,
  }));
}

export async function respondCommunityInvitation(
  invitationId: string,
  accept: boolean,
): Promise<void> {
  const { error } = await supabase.rpc('respond_community_invitation', {
    p_invitation_id: invitationId,
    p_accept: accept,
  });
  throwIfError(error);
}

export async function setCommunityMemberRole(
  communityId: string,
  userId: string,
  role: CommunityRole,
): Promise<void> {
  const { error } = await supabase.rpc('set_community_member_role', {
    p_community_id: communityId,
    p_user_id: userId,
    p_role: role,
  });
  throwIfError(error);
}

export async function removeCommunityMember(communityId: string, userId: string): Promise<void> {
  const { error } = await supabase.rpc('remove_community_member', {
    p_community_id: communityId,
    p_user_id: userId,
  });
  throwIfError(error);
}

export async function setCommunityBan(
  communityId: string,
  userId: string,
  banned: boolean,
): Promise<void> {
  const { error } = await supabase.rpc('set_community_ban', {
    p_community_id: communityId,
    p_user_id: userId,
    p_banned: banned,
  });
  throwIfError(error);
}
