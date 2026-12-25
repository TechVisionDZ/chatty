import { useEffect, useState, type ReactNode } from 'react';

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
  readonly elevated?: boolean;
}

const BASE_NAV: readonly NavItem[] = [
  { path: 'feed', label: 'Home', icon: '🏠', match: ['feed', ''] },
  { path: 'explore', label: 'Explore', icon: '🔍', match: ['explore'] },
  { path: 'communities', label: 'Communities', icon: '👥', match: ['communities', 'c'] },
  { path: 'messages', label: 'Messages', icon: '✉️', match: ['messages'] },
  { path: 'notifications', label: 'Notifications', icon: '🔔', match: ['notifications'] },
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

  const nav = BASE_NAV.filter((item) => {
    if (item.path === 'admin') {
      return isAdmin || isModerator;
    }
    return true;
  });

  const linkClass = (active: boolean) =>
    active
      ? 'flex items-center gap-2 rounded-xl bg-electric-blue-500/10 px-3 py-2 text-sm font-semibold text-electric-blue-700 dark:text-ice-cyan-300'
      : 'flex items-center gap-2 rounded-xl px-3 py-2 text-sm text-slate-600 transition-colors hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800';

  return (
    <div className="flex min-h-dvh flex-col">
      <header className="sticky top-0 z-30 border-b border-slate-200/80 bg-white/85 backdrop-blur-md dark:border-slate-800/80 dark:bg-slate-950/85">
        <div className="mx-auto flex w-full max-w-6xl items-center justify-between gap-3 px-4 py-3 sm:px-6">
          <a
            href="#/feed"
            onClick={() => onNavigate?.('feed')}
            className="flex items-center gap-3"
            aria-label="Chatty home"
          >
            <span
              aria-hidden="true"
              className="grid size-9 place-items-center rounded-xl bg-gradient-to-tr from-electric-blue-600 to-ice-cyan-500 text-sm font-bold text-white shadow-sm"
            >
              C
            </span>
            <span className="leading-tight">
              <span className="block text-sm font-semibold tracking-tight">Chatty</span>
              <span className="hidden text-[11px] text-slate-500 sm:block dark:text-slate-400">
                Global Social Network
              </span>
            </span>
          </a>

          <nav aria-label="Primary" className="hidden items-center gap-1 md:flex">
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
                  aria-current={active ? 'page' : undefined}
                  className={linkClass(active)}
                >
                  <span aria-hidden="true">{item.icon}</span>
                  <span>{item.label}</span>
                  {badge > 0 && (
                    <span className="ml-0.5 rounded-full bg-red-500 px-1.5 text-[10px] font-bold text-white">
                      {badge > 99 ? '99+' : badge}
                    </span>
                  )}
                </a>
              );
            })}
          </nav>

          <div className="flex items-center gap-2">
            {currentUserId && (
              <a
                href={`#/u/${currentUserId}`}
                aria-label="Your profile"
                className="rounded-xl px-2 py-1.5 text-sm hover:bg-slate-100 dark:hover:bg-slate-800"
              >
                👤
              </a>
            )}
            {headerAction}
          </div>
        </div>
      </header>

      <main className="mx-auto w-full max-w-6xl flex-1 px-4 py-6 sm:px-6 sm:py-8">{children}</main>

      {/* Mobile bottom navigation */}
      <nav
        aria-label="Mobile primary"
        className="sticky bottom-0 z-30 flex items-center gap-1 overflow-x-auto border-t border-slate-200/80 bg-white/95 px-2 py-1.5 backdrop-blur-md md:hidden dark:border-slate-800/80 dark:bg-slate-950/95"
      >
        {nav.map((item) => {
          const active = isActive(currentPath, item);
          return (
            <a
              key={item.path}
              href={`#/${item.path}`}
              aria-current={active ? 'page' : undefined}
              aria-label={item.label}
              className={
                active
                  ? 'flex shrink-0 flex-col items-center rounded-lg px-2.5 py-1 text-[10px] font-semibold text-electric-blue-600 dark:text-ice-cyan-400'
                  : 'flex shrink-0 flex-col items-center rounded-lg px-2.5 py-1 text-[10px] text-slate-500 dark:text-slate-400'
              }
            >
              <span aria-hidden="true" className="text-base">
                {item.icon}
              </span>
              {item.label}
            </a>
          );
        })}
      </nav>

      <footer className="border-t border-slate-200/80 py-5 dark:border-slate-800/80">
        <div className="mx-auto flex w-full max-w-6xl flex-col gap-2 px-4 text-xs text-slate-500 sm:flex-row sm:items-center sm:justify-between sm:px-6 dark:text-slate-400">
          <p>© {new Date().getFullYear()} Chatty — Global Social Network</p>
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
