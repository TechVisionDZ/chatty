import { useId, type ReactNode } from 'react';

export type Icon3DName =
  | 'home'
  | 'explore'
  | 'shorts'
  | 'marketplace'
  | 'jobs'
  | 'friends'
  | 'messages'
  | 'groups'
  | 'pages'
  | 'notifications'
  | 'saved'
  | 'settings'
  | 'admin'
  | 'profile'
  | 'menu'
  | 'close'
  | 'logout'
  | 'language'
  | 'appearance'
  | 'privacy'
  | 'security'
  | 'device'
  | 'password'
  | 'delete'
  | 'deactivate'
  | 'post'
  | 'comment'
  | 'like'
  | 'share'
  | 'bookmark'
  | 'media'
  | 'poll'
  | 'search'
  | 'back'
  | 'forward'
  | 'more'
  | 'help'
  | 'events'
  | 'requests'
  | 'mentions'
  | 'calls'
  | 'video'
  | 'repost'
  | 'quote'
  | 'report'
  | 'tune'
  | 'edit'
  | 'archive'
  | 'restore'
  | 'anonymous'
  | 'location'
  | 'react';

const GLYPHS: Record<Icon3DName, ReactNode> = {
  home: <path d="M4 11.5 12 4l8 7.5V20h-5.5v-5h-5v5H4Z" />,
  explore: (
    <>
      <circle cx="12" cy="12" r="8" />
      <path d="m15.5 8.5-2.2 4.8-4.8 2.2 2.2-4.8Z" />
    </>
  ),
  shorts: (
    <>
      <rect x="6" y="4" width="12" height="16" rx="3" />
      <path d="m10.5 9 4 3-4 3Z" />
    </>
  ),
  marketplace: (
    <>
      <path d="M5 8h14l-1.2 11H6.2Z" />
      <path d="M9 8a3 3 0 0 1 6 0" />
    </>
  ),
  jobs: (
    <>
      <rect x="4" y="8" width="16" height="11" rx="2" />
      <path d="M9 8V6h6v2M4 13h16" />
    </>
  ),
  friends: (
    <>
      <circle cx="9" cy="9" r="3" />
      <circle cx="16.5" cy="10" r="2.5" />
      <path d="M4 19c.5-3 2.4-4.5 5-4.5s4.5 1.5 5 4.5M14 18.5c.3-2 1.6-3.2 3.3-3.2 1.4 0 2.3.8 2.7 2.4" />
    </>
  ),
  messages: (
    <>
      <path d="M4 6h16v11H9l-5 4Z" />
      <path d="M8 10h8M8 13h5" />
    </>
  ),
  groups: (
    <>
      <circle cx="8" cy="9" r="3" />
      <circle cx="16" cy="9" r="3" />
      <path d="M3.5 19c.5-3 2.2-4.5 4.5-4.5S12 16 12.5 19M12 19c.4-2.8 1.9-4.2 4-4.2s3.4 1.4 3.9 4.2" />
    </>
  ),
  pages: (
    <>
      <path d="M5 4h10l4 4v12H5Z" />
      <path d="M14 4v5h5M8 13h8M8 16h6" />
    </>
  ),
  notifications: (
    <>
      <path d="M6 17h12l-1.5-2.5V10a4.5 4.5 0 0 0-9 0v4.5Z" />
      <path d="M10 19a2 2 0 0 0 4 0M12 4V2.5" />
    </>
  ),
  saved: <path d="M6 4h12v16l-6-4-6 4Z" />,
  settings: (
    <>
      <circle cx="12" cy="12" r="3" />
      <path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1" />
    </>
  ),
  admin: (
    <>
      <path d="M12 3 5 6v6c0 4.2 2.8 7.7 7 9 4.2-1.3 7-4.8 7-9V6Z" />
      <path d="m9 12 2 2 4-4" />
    </>
  ),
  profile: (
    <>
      <circle cx="12" cy="8.5" r="3.5" />
      <path d="M5 20c.7-4 3.1-6 7-6s6.3 2 7 6" />
    </>
  ),
  menu: <path d="M4 7h16M4 12h16M4 17h16" />,
  close: <path d="m6 6 12 12M18 6 6 18" />,
  logout: (
    <>
      <path d="M10 5H5v14h5" />
      <path d="M10 12h10M16 8l4 4-4 4" />
    </>
  ),
  language: (
    <>
      <circle cx="12" cy="12" r="8" />
      <path d="M4 12h16M12 4c2.4 2.3 3.6 5 3.6 8s-1.2 5.7-3.6 8c-2.4-2.3-3.6-5-3.6-8S9.6 6.3 12 4Z" />
    </>
  ),
  appearance: (
    <>
      <circle cx="12" cy="12" r="8" />
      <path d="M12 4a8 8 0 0 1 0 16Z" fill="currentColor" stroke="none" />
    </>
  ),
  privacy: (
    <>
      <rect x="5" y="10" width="14" height="10" rx="2" />
      <path d="M8 10V8a4 4 0 0 1 8 0v2M12 14v2" />
    </>
  ),
  security: (
    <>
      <path d="M12 3 5 6v6c0 4.2 2.8 7.7 7 9 4.2-1.3 7-4.8 7-9V6Z" />
      <circle cx="12" cy="11" r="1.5" />
      <path d="M12 12.5V16" />
    </>
  ),
  device: (
    <>
      <rect x="7" y="3" width="10" height="18" rx="2" />
      <path d="M10 6h4M11 18h2" />
    </>
  ),
  password: (
    <>
      <circle cx="8" cy="14" r="4" />
      <path d="m11 11 8-8M16 6l2 2M13 9l2 2" />
      <circle cx="8" cy="14" r="1" fill="currentColor" stroke="none" />
    </>
  ),
  delete: (
    <>
      <path d="M5 7h14M9 7V4h6v3M7 7l1 13h8l1-13M10 11v5M14 11v5" />
    </>
  ),
  deactivate: (
    <>
      <circle cx="12" cy="12" r="8" />
      <path d="M8 8l8 8" />
    </>
  ),
  post: (
    <>
      <rect x="4" y="5" width="16" height="14" rx="2" />
      <path d="M8 9h8M8 12h8M8 15h5" />
    </>
  ),
  comment: <path d="M4 6h16v10H10l-5 4v-4H4Z" />,
  like: <path d="M8 11 12 4c2 0 3 1.3 2.5 3.2L14 10h4.5c1.4 0 2.2 1.4 1.7 2.6l-2 5.4H8Z" />,
  share: (
    <>
      <circle cx="6" cy="12" r="2.2" />
      <circle cx="17" cy="6" r="2.2" />
      <circle cx="17" cy="18" r="2.2" />
      <path d="m8 11 7-4M8 13l7 4" />
    </>
  ),
  bookmark: <path d="M6 4h12v16l-6-4-6 4Z" />,
  media: (
    <>
      <rect x="4" y="5" width="16" height="14" rx="2" />
      <circle cx="9" cy="10" r="1.5" />
      <path d="m5 17 5-4 3 2.5 2-1.5 4 3.5" />
    </>
  ),
  poll: (
    <>
      <path d="M5 19V9M12 19V5M19 19v-7" />
      <circle cx="5" cy="9" r="1" fill="currentColor" stroke="none" />
      <circle cx="12" cy="5" r="1" fill="currentColor" stroke="none" />
      <circle cx="19" cy="12" r="1" fill="currentColor" stroke="none" />
    </>
  ),
  search: (
    <>
      <circle cx="10.5" cy="10.5" r="6" />
      <path d="m15 15 5 5" />
    </>
  ),
  back: <path d="M14 6l-6 6 6 6" />,
  forward: <path d="m10 6 6 6-6 6" />,
  more: (
    <>
      <circle cx="6" cy="12" r="1.4" fill="currentColor" stroke="none" />
      <circle cx="12" cy="12" r="1.4" fill="currentColor" stroke="none" />
      <circle cx="18" cy="12" r="1.4" fill="currentColor" stroke="none" />
    </>
  ),
  help: (
    <>
      <circle cx="12" cy="12" r="8" />
      <path d="M9.5 9.5a2.6 2.6 0 1 1 4 2.2c-.9.6-1.5 1.1-1.5 2.3M12 17h.01" />
    </>
  ),
  events: (
    <>
      <rect x="4" y="5" width="16" height="15" rx="2" />
      <path d="M8 3v4M16 3v4M4 10h16" />
    </>
  ),
  requests: (
    <>
      <circle cx="9" cy="8" r="3" />
      <path d="M4 19c.5-3 2.2-4.5 5-4.5s4.5 1.5 5 4.5M17 8v6M14 11h6" />
    </>
  ),
  mentions: <path d="M15 12a3 3 0 1 1-1-2.2V12c0 1.5 1 2.5 2.5 2.5S19 13 19 11a7 7 0 1 0-3 5.8" />,
  calls: <path d="M6 4h3l2 4-2.5 1.5a11 11 0 0 0 6 6L16 13l4 2v3c0 1.1-.9 2-2 2A15 15 0 0 1 4 6c0-1.1.9-2 2-2Z" />,
  video: (
    <>
      <rect x="3" y="6" width="12" height="12" rx="2" />
      <path d="m15 10 6-3v10l-6-3Z" />
    </>
  ),
  repost: (
    <>
      <path d="M5 10V7h11l-2.5-2.5M19 14v3H8l2.5 2.5" />
    </>
  ),
  quote: (
    <>
      <path d="M6 7h12v8H9l-3 3ZM10 11h.01M14 11h.01" />
    </>
  ),
  report: (
    <>
      <path d="M6 20V4M6 4h11l-2 3 2 3H6" />
    </>
  ),
  tune: (
    <>
      <path d="M5 7h14M5 12h14M5 17h14" />
      <circle cx="9" cy="7" r="2" fill="currentColor" stroke="none" />
      <circle cx="15" cy="12" r="2" fill="currentColor" stroke="none" />
      <circle cx="10" cy="17" r="2" fill="currentColor" stroke="none" />
    </>
  ),
  edit: (
    <>
      <path d="M5 19h4L19 9l-4-4L5 15Z" />
      <path d="m13.5 6.5 4 4" />
    </>
  ),
  archive: (
    <>
      <rect x="4" y="5" width="16" height="5" rx="1" />
      <path d="M6 10v9h12v-9M10 14h4" />
    </>
  ),
  restore: (
    <>
      <path d="M5 11a7 7 0 1 1 2 5M5 5v6h6" />
    </>
  ),
  anonymous: (
    <>
      <circle cx="12" cy="12" r="8" />
      <path d="M8 10h3M13 10h3M9 15c1 .8 2 1.2 3 1.2s2-.4 3-1.2" />
    </>
  ),
  location: (
    <>
      <path d="M12 21s6-5.2 6-10a6 6 0 1 0-12 0c0 4.8 6 10 6 10Z" />
      <circle cx="12" cy="11" r="2" />
    </>
  ),
  react: (
    <>
      <circle cx="12" cy="12" r="8" />
      <path d="M8.5 10h.01M15.5 10h.01M8.5 14c1 1.2 2.2 1.8 3.5 1.8s2.5-.6 3.5-1.8" />
    </>
  ),
};

const PALETTES: Record<string, readonly [string, string]> = {
  blue: ['#3B82F6', '#0052CC'],
  cyan: ['#33EDFF', '#0077B6'],
  violet: ['#A78BFA', '#6D28D9'],
  amber: ['#FBBF24', '#D97706'],
  rose: ['#FB7185', '#E11D48'],
  emerald: ['#34D399', '#047857'],
  slate: ['#94A3B8', '#334155'],
  red: ['#F87171', '#B91C1C'],
  pink: ['#F472B6', '#BE185D'],
};

function paletteFor(name: Icon3DName): keyof typeof PALETTES {
  if (['messages', 'calls', 'video', 'mentions'].includes(name)) return 'cyan';
  if (['groups', 'friends', 'pages', 'requests'].includes(name)) return 'violet';
  if (['marketplace', 'jobs', 'saved', 'bookmark', 'events'].includes(name)) return 'amber';
  if (['notifications', 'like', 'react', 'comment', 'share'].includes(name)) return 'rose';
  if (['home', 'explore', 'shorts', 'profile', 'post'].includes(name)) return 'emerald';
  if (['settings', 'appearance', 'language', 'media', 'poll', 'search', 'help', 'tune', 'edit', 'quote'].includes(name)) return 'slate';
  if (['delete', 'deactivate', 'security', 'privacy', 'password', 'logout', 'report'].includes(name)) return 'red';
  if (['admin', 'device'].includes(name)) return 'pink';
  return 'blue';
}

export interface Icon3DProps {
  readonly name: Icon3DName;
  readonly className?: string;
  readonly title?: string | null;
  readonly decorative?: boolean;
}

/**
 * Unified Chatty 3D icon: a layered, gradient-filled squircle with a
 * dimensional shadow tile, specular highlight and crisp vector glyph.
 */
export function Icon3D({ name, className = 'size-6', title, decorative = false }: Icon3DProps) {
  const id = useId().replace(/:/g, '');
  const [light, dark] = PALETTES[paletteFor(name)] ?? PALETTES.blue!;
  const accessible = !decorative && Boolean(title);
  return (
    <svg
      viewBox="0 0 48 48"
      className={`shrink-0 select-none ${className}`}
      role={accessible ? 'img' : undefined}
      aria-label={accessible ? (title ?? undefined) : undefined}
      aria-hidden={accessible ? undefined : true}
      focusable="false"
    >
      {accessible && <title>{title}</title>}
      <defs>
        <linearGradient id={`bg-${id}`} x1="8" y1="4" x2="40" y2="44" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor={light} />
          <stop offset="1" stopColor={dark} />
        </linearGradient>
        <linearGradient id={`gloss-${id}`} x1="24" y1="2" x2="24" y2="26" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#ffffff" stopOpacity="0.55" />
          <stop offset="1" stopColor="#ffffff" stopOpacity="0" />
        </linearGradient>
        <radialGradient id={`floor-${id}`} cx="0.5" cy="0.5" r="0.5">
          <stop offset="0" stopColor="#0f172a" stopOpacity="0.28" />
          <stop offset="1" stopColor="#0f172a" stopOpacity="0" />
        </radialGradient>
      </defs>
      <ellipse cx="24" cy="43" rx="15" ry="3.5" fill={`url(#floor-${id})`} />
      <rect x="6" y="10" width="36" height="34" rx="12" fill={dark} opacity="0.35" />
      <rect x="6" y="5" width="36" height="35" rx="12" fill={`url(#bg-${id})`} />
      <rect x="6" y="5" width="36" height="35" rx="12" fill="none" stroke="#ffffff" strokeOpacity="0.35" strokeWidth="1.2" />
      <path d="M11 13c2-4 6-5.5 13-5.5S35 9 37 13c-4 2-10 3-13 3s-9-1-13-3Z" fill={`url(#gloss-${id})`} />
      <g
        transform="translate(12 11) scale(1)"
        fill="none"
        stroke="#ffffff"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
        color="#ffffff"
        style={{ filter: 'drop-shadow(0 1.5px 1px rgba(15,23,42,0.35))' }}
      >
        {GLYPHS[name]}
      </g>
    </svg>
  );
}
