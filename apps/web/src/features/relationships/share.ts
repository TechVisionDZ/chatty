/**
 * Stable, deep-linkable share URLs for every Chatty entity.
 * The web app uses hash routing; Android maps the same paths via intent filters/deep links.
 */
export type ShareEntity =
  | { readonly kind: 'profile'; readonly id: string }
  | { readonly kind: 'post'; readonly id: string }
  | { readonly kind: 'short'; readonly id: string }
  | { readonly kind: 'community'; readonly id: string }
  | { readonly kind: 'page'; readonly id: string }
  | { readonly kind: 'marketplace_listing'; readonly id: string }
  | { readonly kind: 'job'; readonly id: string };

export function sharePath(entity: ShareEntity): string {
  switch (entity.kind) {
    case 'profile':
      return `u/${entity.id}`;
    case 'post':
      return `post/${entity.id}`;
    case 'short':
      return `shorts/${entity.id}`;
    case 'community':
      return `c/${entity.id}`;
    case 'page':
      return `p/${entity.id}`;
    case 'marketplace_listing':
      return `marketplace/${entity.id}`;
    case 'job':
      return `jobs/${entity.id}`;
    default:
      return 'feed';
  }
}

export function buildShareUrl(entity: ShareEntity): string {
  const origin =
    typeof window !== 'undefined' && window.location?.origin
      ? window.location.origin
      : 'https://chatty.app';
  return `${origin}/#/${sharePath(entity)}`;
}

export async function copyShareLink(entity: ShareEntity): Promise<string> {
  const url = buildShareUrl(entity);
  if (typeof navigator !== 'undefined' && navigator.clipboard?.writeText) {
    await navigator.clipboard.writeText(url);
    return url;
  }
  return url;
}
