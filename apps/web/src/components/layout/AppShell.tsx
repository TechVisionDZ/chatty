import { useEffect, useState, type ReactNode } from 'react';

import { BrandMark } from '@/components/ui/Brand';
import { supabase } from '@/lib/supabase';

interface AppShellProps {
  readonly children: ReactNode;
  readonly currentUserId?: string | undefined;
  readonly currentPath?: string | undefined;
  readonly isAdmin?: boolean | undefined;
  readonly isModerator?: boolean | undefined;
  readonly headerAction?: ReactNode | undefined;
  readonly onNavigate?: ((path: string) => void) | undefined;
}

interface NavItem {
  readonly path: string;
  readonly label: string;
  readonly icon: string;
  readonly match: readonly string[];
}

const MENU_NAV: readonly NavItem[] = [
  { path: 'explore', label: 'Explore', icon: '🔍', match: ['explore'] },
  { path: 'shorts', label: 'Shorts', icon: '▶️', match: ['shorts'] },
  { path: 'marketplace', label: 'Marketplace', icon: '🛒', match: ['marketplace'] },
  { path: 'jobs', label: 'Jobs', icon: '💼', match: ['jobs'] },
  { path: 'friends', label: 'Friends', icon: '🤝', match: ['friends'] },
  { path: 'messages', label: 'Messages', icon: '✉️', match: ['messages'] },
  { path: 'communities', label: 'Groups', icon: '👥', match: ['communities', 'c'] },
  { path: 'pages', label: 'Pages', icon: '📄', match: ['pages', 'p'] },
  { path: 'notifications', label: 'Notifications', icon: '🔔', match: ['notifications'] },
  { path: 'saved', label: 'Saved', icon: '🔖', match: ['saved'] },
  { path: 'settings', label: 'Settings', icon: '⚙️', match: ['settings'] },
  { path: 'admin', label: 'Admin', icon: '🛡️', match: ['admin'] },
];

function isActive(path: string, item: NavItem): boolean {
  const first = path.split('/')[0] ?? '';
  return item.match.includes(first);
}

export function AppShell({
  children,
  currentUserId,
  currentPath = 'feed',
  isAdmin = false,
  isModerator = false,
  headerAction,
  onNavigate,
}: AppShellProps) {
  const [menuOpen, setMenuOpen] = useState(false);
  const [unreadNotifications, setUnreadNotifications] = useState(0);
  const [unreadMessages, setUnreadMessages] = useState(0);

  useEffect(() => {
    if (!currentUserId) {
      return;
    }
    let cancelled = false;
    const loadCounts = async () => {
      try {
        const [notificationResult, messageResult] = await Promise.all([
          supabase
            .from('notifications')
            .select('id', { count: 'exact', head: true })
            .eq('user_id', currentUserId)
            .eq('is_read', false),
          supabase
            .from('notifications')
            .select('id', { count: 'exact', head: true })
            .eq('user_id', currentUserId)
            .eq('type', 'message')
            .eq('is_read', false),
        ]);
        if (!cancelled) {
          setUnreadNotifications(notificationResult.count ?? 0);
          setUnreadMessages(messageResult.count ?? 0);
        }
      } catch {
        // Badges are non-critical; ignore network failures.
      }
    };
    void loadCounts();
    const timer = window.setInterval(() => void loadCounts(), 30_000);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [currentUserId, currentPath]);

  useEffect(() => {
    if (!menuOpen) {
      return;
    }
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setMenuOpen(false);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [menuOpen]);

  const nav = MENU_NAV.filter((item) => (item.path === 'admin' ? isAdmin || isModerator : true));
  const homeActive = isActive(currentPath, {
    path: 'feed',
    label: 'Home',
    icon: '',
    match: ['feed', ''],
  });
  const meActive = isActive(currentPath, {
    path: 'me',
    label: 'Me',
    icon: '',
    match: ['u'],
  });
  const meHref = currentUserId ? `#/u/${currentUserId}` : '#/feed';

  return (
    <div className="flex min-h-dvh flex-col">
      <header className="sticky top-0 z-30 border-b border-slate-200/80 bg-white/85 backdrop-blur-md dark:border-slate-800/80 dark:bg-slate-950/85">
        <div className="mx-auto flex w-full max-w-6xl items-center justify-between gap-2 px-3 py-2.5 sm:gap-3 sm:px-6 sm:py-3">
          <div className="flex min-w-0 items-center gap-1 sm:gap-2">
            <button
              type="button"
              onClick={() => setMenuOpen(true)}
              aria-label="Open navigation menu"
              aria-expanded={menuOpen}
              aria-controls="chatty-hamburger-menu"
              className="inline-flex size-10 shrink-0 items-center justify-center rounded-xl text-slate-700 transition-colors hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-800"
            >
              <svg viewBox="0 0 24 24" aria-hidden="true" className="size-6">
                <path
                  d="M4 7h16M4 12h16M4 17h16"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2"
                  strokeLinecap="round"
                />
              </svg>
            </button>
            <a
              href="#/feed"
              onClick={() => onNavigate?.('feed')}
              className="flex min-w-0 items-center gap-2 sm:gap-3"
              aria-label="Chatty home"
            >
              <BrandMark className="h-9 w-auto drop-shadow-sm sm:h-11" />
            </a>
          </div>

          <div className="flex shrink-0 items-center gap-1.5 sm:gap-2">
            {currentUserId && (
              <a
                href={meHref}
                aria-label="Your profile"
                className="hidden rounded-xl px-2 py-1.5 text-sm hover:bg-slate-100 sm:inline-flex dark:hover:bg-slate-800"
              >
                👤
              </a>
            )}
            {headerAction}
          </div>
        </div>
      </header>

      {menuOpen && (
        <div className="fixed inset-0 z-50 flex" role="presentation">
          <button
            type="button"
            aria-label="Close navigation menu"
            className="absolute inset-0 bg-slate-950/40 backdrop-blur-sm"
            onClick={() => setMenuOpen(false)}
          />
          <aside
            id="chatty-hamburger-menu"
            role="dialog"
            aria-modal="true"
            aria-label="Chatty navigation"
            className="relative z-10 flex h-full w-[17.5rem] max-w-[82vw] flex-col gap-1 overflow-y-auto border-r border-slate-200/80 bg-white p-4 shadow-2xl dark:border-slate-800/80 dark:bg-slate-950"
          >
            <div className="mb-2 flex items-center justify-between gap-2">
              <a
                href="#/feed"
                onClick={() => setMenuOpen(false)}
                className="flex min-w-0 items-center gap-2"
                aria-label="Chatty home"
              >
                <BrandMark className="h-9 w-auto" />
              </a>
              <button
                type="button"
                onClick={() => setMenuOpen(false)}
                aria-label="Close navigation menu"
                className="inline-flex size-9 shrink-0 items-center justify-center rounded-xl text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
              >
                ✕
              </button>
            </div>
            <nav aria-label="Main navigation" className="flex flex-col gap-1">
              {nav.map((item) => {
                const active = isActive(currentPath, item);
                const badge =
                  item.path === 'notifications'
                    ? unreadNotifications
                    : item.path === 'messages'
                      ? unreadMessages
                      : 0;
                return (
                  <a
                    key={item.path}
                    href={`#/${item.path}`}
                    onClick={() => setMenuOpen(false)}
                    aria-current={active ? 'page' : undefined}
                    className={
                      active
                        ? 'text-electric-blue-700 dark:text-ice-cyan-300 flex min-h-11 items-center gap-3 rounded-xl bg-electric-blue-500/10 px-3 py-2.5 text-sm font-semibold whitespace-nowrap'
                        : 'flex min-h-11 items-center gap-3 rounded-xl px-3 py-2.5 text-sm font-medium whitespace-nowrap text-slate-600 transition-colors hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800'
                    }
                  >
                    <span aria-hidden="true" className="w-5 text-center text-base">
                      {item.icon}
                    </span>
                    <span className="min-w-0 flex-1 truncate">{item.label}</span>
                    {badge > 0 && (
                      <span className="rounded-full bg-red-500 px-1.5 text-[10px] font-bold text-white">
                        {badge > 99 ? '99+' : badge}
                      </span>
                    )}
                  </a>
                );
              })}
            </nav>
          </aside>
        </div>
      )}

      <main className="mx-auto w-full max-w-6xl min-w-0 flex-1 px-3 py-5 sm:px-6 sm:py-8">
        {children}
      </main>

      {/* Mobile bottom navigation: only Home and Me. Other destinations live in the menu. */}
      <nav
        aria-label="Mobile primary"
        className="sticky bottom-0 z-30 grid grid-cols-2 border-t border-slate-200/80 bg-white/95 backdrop-blur-md md:hidden dark:border-slate-800/80 dark:bg-slate-950/95"
      >
        <a
          href="#/feed"
          aria-current={homeActive ? 'page' : undefined}
          className={
            homeActive
              ? 'flex min-h-14 min-w-0 flex-col items-center justify-center gap-0.5 px-2 py-1.5 text-xs font-semibold whitespace-nowrap text-electric-blue-600 dark:text-ice-cyan-400'
              : 'flex min-h-14 min-w-0 flex-col items-center justify-center gap-0.5 px-2 py-1.5 text-xs font-medium whitespace-nowrap text-slate-500 dark:text-slate-400'
          }
        >
          <span aria-hidden="true" className="text-lg leading-none">
            🏠
          </span>
          <span className="truncate">Home</span>
        </a>
        <a
          href={meHref}
          aria-current={meActive ? 'page' : undefined}
          className={
            meActive
              ? 'flex min-h-14 min-w-0 flex-col items-center justify-center gap-0.5 px-2 py-1.5 text-xs font-semibold whitespace-nowrap text-electric-blue-600 dark:text-ice-cyan-400'
              : 'flex min-h-14 min-w-0 flex-col items-center justify-center gap-0.5 px-2 py-1.5 text-xs font-medium whitespace-nowrap text-slate-500 dark:text-slate-400'
          }
        >
          <span aria-hidden="true" className="text-lg leading-none">
            👤
          </span>
          <span className="truncate">Me</span>
        </a>
      </nav>

      <footer className="border-t border-slate-200/80 py-5 dark:border-slate-800/80">
        <div className="mx-auto flex w-full max-w-6xl flex-col gap-2 px-4 text-xs text-slate-500 sm:flex-row sm:items-center sm:justify-between sm:px-6 dark:text-slate-400">
          <div className="flex items-center gap-2">
            <BrandMark markOnly className="h-7 w-7 drop-shadow-sm" />
            <p>© {new Date().getFullYear()} Chatty</p>
          </div>
          <div className="flex flex-wrap gap-3">
            <a href="#/legal/terms" className="hover:underline">
              Terms
            </a>
            <a href="#/legal/privacy" className="hover:underline">
              Privacy
            </a>
            <a href="#/legal/guidelines" className="hover:underline">
              Guidelines
            </a>
            <span>Built by Tech Vision DZ</span>
          </div>
        </div>
      </footer>
    </div>
  );
}
