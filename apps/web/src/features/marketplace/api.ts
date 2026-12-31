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

export const MARKETPLACE_CATEGORIES = [
  'Electronics',
  'Vehicles',
  'Property',
  'Fashion',
  'Home & Garden',
  'Jobs & Services',
  'Sports & Leisure',
  'Books & Education',
  'Other',
] as const;

export const MARKETPLACE_STATUSES = ['available', 'reserved', 'sold', 'closed'] as const;
export type MarketplaceStatus = (typeof MARKETPLACE_STATUSES)[number];

export interface MarketplaceListing {
  readonly id: string;
  readonly seller_id: string;
  readonly seller_username: string;
  readonly seller_display_name: string;
  readonly seller_avatar_url: string | null;
  readonly seller_verified: boolean;
  readonly title: string;
  readonly description: string;
  readonly category: string;
  readonly price: number;
  readonly currency: string;
  readonly country: string | null;
  readonly address: string | null;
  readonly phone: string | null;
  readonly email: string | null;
  readonly contact_phone_visible: boolean;
  readonly contact_email_visible: boolean;
  readonly status: MarketplaceStatus;
  readonly views_count: number;
  readonly cover_url: string | null;
  readonly media_count: number;
  readonly created_at: string;
  readonly updated_at: string;
  readonly total_count: number;
}

export interface MarketplaceMedia {
  readonly id: string;
  readonly listing_id: string;
  readonly media_type: 'image' | 'video';
  readonly storage_path: string | null;
  readonly url: string;
  readonly position: number;
  readonly created_at: string;
}

export interface MarketplaceMediaInput {
  readonly media_type: 'image' | 'video';
  readonly storage_path: string;
  readonly url: string;
}

export interface MarketplaceFilters {
  readonly query?: string;
  readonly category?: string;
  readonly country?: string;
  readonly status?: MarketplaceStatus | '';
  readonly limit?: number;
  readonly offset?: number;
}

export async function fetchMarketplaceListings(
  filters: MarketplaceFilters = {},
): Promise<MarketplaceListing[]> {
  const { data, error } = await supabase.rpc('get_marketplace_listings', {
    p_query: filters.query?.trim() || null,
    p_category: filters.category || null,
    p_country: filters.country?.trim() || null,
    p_status: filters.status || null,
    p_limit: filters.limit ?? 24,
    p_offset: filters.offset ?? 0,
  });
  throwIfError(error);
  return (data ?? []) as unknown as MarketplaceListing[];
}

export async function fetchMarketplaceListing(id: string): Promise<MarketplaceListing | null> {
  const rows = await fetchMarketplaceListings({ limit: 60 });
  const found = rows.find((row) => row.id === id);
  if (found) {
    return found;
  }
  const { data, error } = await supabase
    .from('marketplace_listings')
    .select(
      'id, seller_id, title, description, category, price, currency, country, address, phone, email, contact_phone_visible, contact_email_visible, status, views_count, created_at, updated_at',
    )
    .eq('id', id)
    .maybeSingle();
  throwIfError(error);
  if (!data) {
    return null;
  }
  const row = data as unknown as Omit<
    MarketplaceListing,
    | 'seller_username'
    | 'seller_display_name'
    | 'seller_avatar_url'
    | 'seller_verified'
    | 'cover_url'
    | 'media_count'
    | 'total_count'
  >;
  const { data: profile } = await supabase
    .from('profiles')
    .select('username, display_name, avatar_url, verified')
    .eq('id', row.seller_id)
    .maybeSingle();
  const profileRow = profile as unknown as {
    username: string;
    display_name: string;
    avatar_url: string | null;
    verified: boolean;
  } | null;
  return {
    ...row,
    seller_username: profileRow?.username ?? 'unknown',
    seller_display_name: profileRow?.display_name ?? 'Unknown seller',
    seller_avatar_url: profileRow?.avatar_url ?? null,
    seller_verified: profileRow?.verified ?? false,
    cover_url: null,
    media_count: 0,
    total_count: 1,
  };
}

export async function fetchListingMedia(listingId: string): Promise<MarketplaceMedia[]> {
  const { data, error } = await supabase
    .from('marketplace_media')
    .select('*')
    .eq('listing_id', listingId)
    .order('position', { ascending: true });
  throwIfError(error);
  return (data ?? []) as unknown as MarketplaceMedia[];
}

export async function uploadMarketplaceFile(
  userId: string,
  file: File,
): Promise<MarketplaceMediaInput> {
  const media = await uploadPublicMedia('marketplace-media', userId, file);
  return {
    media_type: file.type.startsWith('video/') ? 'video' : 'image',
    storage_path: media.storage_path,
    url: media.url,
  };
}

export interface CreateListingInput {
  readonly title: string;
  readonly description: string;
  readonly category: string;
  readonly price: number;
  readonly currency: string;
  readonly country: string;
  readonly address: string;
  readonly phone: string;
  readonly email: string;
  readonly contactPhoneVisible: boolean;
  readonly contactEmailVisible: boolean;
  readonly media: readonly MarketplaceMediaInput[];
}

export async function createMarketplaceListing(input: CreateListingInput): Promise<string> {
  const { data, error } = await supabase.rpc('create_marketplace_listing', {
    p_title: input.title.trim(),
    p_description: input.description.trim(),
    p_category: input.category.trim(),
    p_price: input.price,
    p_currency: input.currency.trim().toUpperCase(),
    p_country: input.country.trim() || null,
    p_address: input.address.trim() || null,
    p_phone: input.phone.trim() || null,
    p_email: input.email.trim() || null,
    p_contact_phone_visible: input.contactPhoneVisible,
    p_contact_email_visible: input.contactEmailVisible,
    p_media: input.media.map((item) => ({
      media_type: item.media_type,
      storage_path: item.storage_path,
      url: item.url,
    })),
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Listing creation returned no identifier.');
  }
  return data;
}

export async function updateMarketplaceListing(
  listingId: string,
  patch: Partial<{
    title: string;
    description: string;
    category: string;
    price: number;
    currency: string;
    country: string | null;
    address: string | null;
    phone: string | null;
    email: string | null;
    contact_phone_visible: boolean;
    contact_email_visible: boolean;
    status: MarketplaceStatus;
  }>,
): Promise<void> {
  const { error } = await supabase.from('marketplace_listings').update(patch).eq('id', listingId);
  throwIfError(error);
}

export async function deleteMarketplaceListing(listingId: string): Promise<void> {
  const { error } = await supabase.from('marketplace_listings').delete().eq('id', listingId);
  throwIfError(error);
}

export async function recordListingView(listingId: string): Promise<number> {
  const { data, error } = await supabase.rpc('increment_marketplace_views', {
    p_listing_id: listingId,
  });
  throwIfError(error);
  return typeof data === 'number' ? data : 0;
}

export async function addListingMedia(
  listingId: string,
  input: MarketplaceMediaInput,
  position: number,
): Promise<void> {
  const { error } = await supabase.from('marketplace_media').insert({
    listing_id: listingId,
    media_type: input.media_type,
    storage_path: input.storage_path,
    url: input.url,
    position,
  });
  throwIfError(error);
}

export async function deleteListingMedia(mediaId: string): Promise<void> {
  const { error } = await supabase.from('marketplace_media').delete().eq('id', mediaId);
  throwIfError(error);
}
