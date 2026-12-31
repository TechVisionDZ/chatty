import { useEffect, useState, type ReactNode } from 'react';
import type { Session } from '@supabase/supabase-js';

import { CookieConsent } from '@/components/CookieConsent';
import { ErrorBoundary } from '@/components/ErrorBoundary';
import { AppShell } from '@/components/layout/AppShell';
import { AuthScreen } from '@/features/auth';
import { fetchMyRoles } from '@/features/profile/api';
import {
  fetchPreferences,
  presenceEnd,
  presenceHeartbeat,
  touchActivity,
} from '@/features/settings/api';
import { logger } from '@/lib/logger';
import { useHashLocation } from '@/lib/router';
import { supabase } from '@/lib/supabase';
import { applyTheme, readStoredTheme } from '@/lib/theme';
import { AdminPage } from '@/pages/AdminPage';
import { CommunitiesPage } from '@/pages/CommunitiesPage';
import { ContentPreferencesPage } from '@/pages/ContentPreferencesPage';
import { CommunityDetailPage } from '@/pages/CommunityDetailPage';
import { ExplorePage } from '@/pages/ExplorePage';
import { FeedPage } from '@/pages/FeedPage';
import { FriendsPage } from '@/pages/FriendsPage';
import { HashtagPage } from '@/pages/HashtagPage';
import { JobsPage } from '@/pages/JobsPage';
import { LegalPage } from '@/pages/LegalPage';
import { MarketplacePage } from '@/pages/MarketplacePage';
import { MessagesPage } from '@/pages/MessagesPage';
import { NotificationsPage } from '@/pages/NotificationsPage';
import { PageDetailPage } from '@/pages/PageDetailPage';
import { PagesPage } from '@/pages/PagesPage';
import { PostDetailPage } from '@/pages/PostDetailPage';
import { ProfilePage } from '@/pages/ProfilePage';
import { SavedPage } from '@/pages/SavedPage';
import { SettingsPage } from '@/pages/SettingsPage';
import { ShortsPage } from '@/pages/ShortsPage';

function AuthenticatedApp({ session }: { readonly session: Session }) {
  const userId = session.user.id;
  const location = useHashLocation();
  const [roles, setRoles] = useState({ isAdmin: false, isModerator: false });

  useEffect(() => {
    let cancelled = false;
    fetchPreferences(userId)
      .then((prefs) => {
        if (!cancelled) {
          applyTheme(prefs.theme);
        }
      })
      .catch(() => applyTheme(readStoredTheme()));
    fetchMyRoles(userId)
      .then((next) => {
        if (!cancelled) {
          setRoles(next);
        }
      })
      .catch(() => undefined);
    // Record account activity for admin "active in last 7 days" statistics.
    touchActivity().catch(() => undefined);
    return () => {
      cancelled = true;
    };
  }, [userId]);

  useEffect(() => {
    const sessionId = `web_${userId.slice(0, 8)}_${Math.random().toString(36).substring(2, 9)}`;
    const sendHeartbeat = () => {
      presenceHeartbeat(sessionId, 'web').catch(() => undefined);
    };
    sendHeartbeat();
    const timer = setInterval(sendHeartbeat, 45000);

    const handleUnload = () => {
      presenceEnd(sessionId).catch(() => undefined);
    };
    window.addEventListener('beforeunload', handleUnload);

    return () => {
      clearInterval(timer);
      window.removeEventListener('beforeunload', handleUnload);
      presenceEnd(sessionId).catch(() => undefined);
    };
  }, [userId]);

  const handleSignOut = () => {
    void supabase.auth.signOut().catch((cause: unknown) => {
      logger.error('Sign out failed', {
        message: cause instanceof Error ? cause.message : 'unknown error',
      });
    });
  };

  const segments = location.segments;
  const first = segments[0] ?? 'feed';
  const second = segments[1] ?? null;
  const query = location.query.toString() ? `?${location.query.toString()}` : '';

  let page: ReactNode;
  if (first === 'feed') {
    page = <FeedPage currentUserId={userId} />;
  } else if (first === 'explore') {
    page = <ExplorePage currentUserId={userId} location={location} />;
  } else if (first === 'post' && second) {
    page = <PostDetailPage currentUserId={userId} postId={second} />;
  } else if (first === 'u') {
    page = (
      <ProfilePage
        currentUserId={userId}
        profileId={second}
        initialTab={location.query.get('tab') ?? undefined}
      />
    );
  } else if (first === 'messages') {
    page = <MessagesPage currentUserId={userId} conversationId={second} />;
  } else if (first === 'shorts') {
    page = (
      <ShortsPage
        currentUserId={userId}
        focusShortId={second}
        hashtag={location.query.get('tag')}
      />
    );
  } else if (first === 'hashtag' && second) {
    page = <HashtagPage key={second} currentUserId={userId} tag={decodeURIComponent(second)} />;
  } else if (first === 'marketplace') {
    page = <MarketplacePage currentUserId={userId} listingId={second} />;
  } else if (first === 'jobs') {
    page = <JobsPage currentUserId={userId} jobId={second} />;
  } else if (first === 'friends') {
    page = <FriendsPage currentUserId={userId} />;
  } else if (first === 'communities') {
    page = <CommunitiesPage currentUserId={userId} />;
  } else if (first === 'c' && second) {
    page = <CommunityDetailPage currentUserId={userId} communityId={second} />;
  } else if (first === 'pages') {
    page = <PagesPage currentUserId={userId} />;
  } else if (first === 'p' && second) {
    page = <PageDetailPage currentUserId={userId} pageId={second} />;
  } else if (first === 'notifications') {
    page = <NotificationsPage currentUserId={userId} />;
  } else if (first === 'saved') {
    page = <SavedPage currentUserId={userId} />;
  } else if (first === 'content-preferences') {
    page = <ContentPreferencesPage currentUserId={userId} />;
  } else if (first === 'settings') {
    page = <SettingsPage currentUserId={userId} email={session.user.email ?? null} />;
  } else if (first === 'admin') {
    page = <AdminPage currentUserId={userId} />;
  } else if (
    first === 'legal' &&
    (second === 'terms' || second === 'privacy' || second === 'guidelines')
  ) {
    page = <LegalPage key={second} doc={second} />;
  } else {
    page = (
      <div className="mx-auto max-w-xl space-y-3 rounded-2xl border border-dashed border-slate-300 p-8 text-center dark:border-slate-700">
        <h1 className="text-xl font-semibold">Page not found</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          The page <code>#/{location.path}</code> does not exist.
        </p>
        <a href="#/feed" className="glass-button inline-flex rounded-lg px-4 py-2 text-sm">
          Go to your feed
        </a>
      </div>
    );
  }

  return (
    <ErrorBoundary key={`${first}/${second ?? ''}${query}`}>
      <AppShell
        currentUserId={userId}
        currentPath={location.path.replace(/^\//, '')}
        isAdmin={roles.isAdmin}
        isModerator={roles.isModerator}
        headerAction={
          <button
            type="button"
            onClick={handleSignOut}
            className="rounded-lg border border-slate-300 px-3 py-1.5 text-sm font-medium text-slate-700 transition-colors hover:bg-slate-100 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            Sign out
          </button>
        }
      >
        {page}
        <CookieConsent />
      </AppShell>
    </ErrorBoundary>
  );
}

export function App() {
  // `undefined` means the initial session restore is still in flight.
  const [session, setSession] = useState<Session | null | undefined>(undefined);

  useEffect(() => {
    applyTheme(readStoredTheme());
    let active = true;

    supabase.auth
      .getSession()
      .then(({ data }) => {
        if (active) {
          setSession(data.session);
        }
      })
      .catch((cause: unknown) => {
        logger.error('Failed to restore session', {
          message: cause instanceof Error ? cause.message : 'unknown error',
        });
        if (active) {
          setSession(null);
        }
      });

    const { data } = supabase.auth.onAuthStateChange((_event, nextSession) => {
      if (active) {
        setSession(nextSession);
      }
    });

    return () => {
      active = false;
      data.subscription.unsubscribe();
    };
  }, []);

  if (session === undefined) {
    return (
      <div className="flex min-h-dvh items-center justify-center">
        <p role="status" className="text-sm text-slate-500 dark:text-slate-400">
          Checking your session…
        </p>
      </div>
    );
  }

  if (!session) {
    return <AuthScreen />;
  }

  return <AuthenticatedApp session={session} />;
}
