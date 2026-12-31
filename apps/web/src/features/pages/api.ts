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

export interface PageRecord {
  readonly id: string;
  readonly owner_id: string;
  readonly name: string;
  readonly username: string;
  readonly avatar_url: string | null;
  readonly cover_url: string | null;
  readonly description: string | null;
  readonly category: string | null;
  readonly contact_info: string | null;
  readonly website: string | null;
  readonly social_links: Readonly<Record<string, string>> | null;
  readonly is_private: boolean;
  readonly verification_status: string;
  readonly verified: boolean;
  readonly is_owner_page?: boolean;
  readonly followers_count: number;
  readonly likes_count: number;
  readonly created_at: string;
  readonly updated_at: string;
}

export type PageRole = 'owner' | 'admin' | 'moderator' | 'follower';

export interface PageMember {
  readonly page_id: string;
  readonly user_id: string;
  readonly role: PageRole;
  readonly created_at: string;
  readonly username?: string | null;
  readonly display_name?: string | null;
  readonly avatar_url?: string | null;
}

export interface CreatePageInput {
  readonly ownerId: string;
  readonly name: string;
  readonly username: string;
  readonly description: string | null;
  readonly category: string | null;
  readonly contactInfo: string | null;
  readonly website: string | null;
  readonly isPrivate: boolean;
}

export async function fetchPages(): Promise<PageRecord[]> {
  const { data, error } = await supabase
    .from('pages')
    .select('*')
    .order('created_at', { ascending: false });
  throwIfError(error);
  return (data ?? []) as unknown as PageRecord[];
}

export async function fetchMyPages(userId: string): Promise<PageRecord[]> {
  const { data, error } = await supabase
    .from('pages')
    .select('*')
    .eq('owner_id', userId)
    .order('created_at', { ascending: false });
  throwIfError(error);
  return (data ?? []) as unknown as PageRecord[];
}

export async function fetchPageById(pageId: string): Promise<PageRecord | null> {
  const { data, error } = await supabase.from('pages').select('*').eq('id', pageId).maybeSingle();
  throwIfError(error);
  return (data as unknown as PageRecord | null) ?? null;
}

export async function createPage(input: CreatePageInput): Promise<PageRecord> {
  const { data, error } = await supabase.rpc('create_page', {
    p_name: input.name.trim(),
    p_username: input.username.trim().toLowerCase(),
    p_description: input.description?.trim() || null,
    p_category: input.category?.trim() || null,
    p_contact_info: input.contactInfo?.trim() || null,
    p_website: input.website?.trim() || null,
    p_is_private: input.isPrivate,
  });
  throwIfError(error);
  if (typeof data !== 'string') {
    throw new Error('Page creation returned no identifier.');
  }
  const page = await fetchPageById(data);
  if (!page) {
    throw new Error('Created page could not be loaded.');
  }
  return page;
}

export async function updatePage(
  pageId: string,
  patch: Partial<
    Pick<
      PageRecord,
      | 'name'
      | 'username'
      | 'description'
      | 'category'
      | 'contact_info'
      | 'website'
      | 'is_private'
      | 'avatar_url'
      | 'cover_url'
    >
  >,
): Promise<PageRecord> {
  const { error } = await supabase.rpc('update_page', {
    p_page_id: pageId,
    p_patch: patch,
  });
  throwIfError(error);
  const page = await fetchPageById(pageId);
  if (!page) {
    throw new Error('Updated page could not be loaded.');
  }
  return page;
}

export async function uploadPageImage(
  kind: 'avatar' | 'cover',
  pageId: string,
  userId: string,
  file: File,
): Promise<PageRecord> {
  if (file.size > 10 * 1024 * 1024) {
    throw new Error('Image must be 10 MB or smaller.');
  }
  if (!/^image\/(jpeg|png|webp|gif)$/.test(file.type)) {
    throw new Error('Use a JPEG, PNG, WebP or GIF image.');
  }
  const bucket = kind === 'avatar' ? 'avatars' : 'covers';
  const uploaded = await uploadPublicMedia(bucket, userId, file);
  return updatePage(
    pageId,
    kind === 'avatar' ? { avatar_url: uploaded.url } : { cover_url: uploaded.url },
  );
}

export async function deletePage(pageId: string): Promise<void> {
  const { error } = await supabase.rpc('delete_page', { p_page_id: pageId });
  throwIfError(error);
}

export async function fetchPageMembers(pageId: string): Promise<PageMember[]> {
  const { data, error } = await supabase.rpc('get_page_members', { p_page_id: pageId });
  throwIfError(error);
  return (data ?? []) as unknown as PageMember[];
}

export async function followPage(pageId: string): Promise<void> {
  const { error } = await supabase.rpc('follow_page', { p_page_id: pageId });
  throwIfError(error);
}

export async function unfollowPage(pageId: string): Promise<void> {
  const { error } = await supabase.rpc('unfollow_page', { p_page_id: pageId });
  throwIfError(error);
}

export async function setPageMemberRole(
  pageId: string,
  userId: string,
  role: PageRole,
): Promise<void> {
  const { error } = await supabase.rpc('set_page_member_role', {
    p_page_id: pageId,
    p_user_id: userId,
    p_role: role,
  });
  throwIfError(error);
}

export async function removePageMember(pageId: string, userId: string): Promise<void> {
  const { error } = await supabase.rpc('remove_page_member', {
    p_page_id: pageId,
    p_user_id: userId,
  });
  throwIfError(error);
}
