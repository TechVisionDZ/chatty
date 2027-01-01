import { useEffect, useMemo, useState, type ReactNode } from 'react';
import type { Session } from '@supabase/supabase-js';

import { CookieConsent } from '@/components/CookieConsent';
import { ErrorBoundary } from '@/components/ErrorBoundary';
import { AppShell } from '@/components/layout/AppShell';
import { Modal } from '@/components/ui/Modal';
import { AuthScreen, ResetPasswordScreen } from '@/features/auth';
import {
  disableWebPushForUser,
  startWebPushForegroundListener,
  syncWebPushRegistration,
} from '@/features/notifications/push';
import { fetchMyRoles } from '@/features/profile/api';
import {
  decodeAuthSessionId,
  fetchPreferences,
  presenceEnd,
  presenceHeartbeat,
  touchActivity,
} from '@/features/settings/api';
import { logger } from '@/lib/logger';
import { useHashLocation } from '@/lib/router';
import { supabase } from '@/lib/supabase';
import { applyTheme, readStoredTheme } from '@/lib/theme';
import { I18nProvider, isLanguage, useI18n } from '@/lib/i18n';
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
  const { t, setLanguage } = useI18n();
  const location = useHashLocation();
  const [roles, setRoles] = useState({ isAdmin: false, isModerator: false });
  const [signOutOpen, setSignOutOpen] = useState(false);
  const [signOutBusy, setSignOutBusy] = useState(false);
  const [signOutError, setSignOutError] = useState<string | null>(null);
  const authSessionId = useMemo(
    () => decodeAuthSessionId(session.access_token),
    [session.access_token],
  );
  // Stable per-auth-session device id; changes when the user signs in again.
  const presenceSessionId = `web_${userId.slice(0, 8)}_${authSessionId ?? 'session'}`;

  useEffect(() => {
    let cancelled = false;
    fetchPreferences(userId)
      .then((prefs) => {
        if (!cancelled) {
          applyTheme(prefs.theme);
          if (isLanguage(prefs.language)) {
            setLanguage(prefs.language);
          }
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
  }, [userId, setLanguage]);

  useEffect(() => {
    let cancelled = false;
    let disposed = false;
    let unsubscribe: (() => void) | null = null;

    fetchPreferences(userId)
      .then((prefs) => {
        if (!cancelled) {
          return syncWebPushRegistration(userId, prefs.push_notifications);
        }
        return undefined;
      })
      .catch(() => undefined);

    startWebPushForegroundListener()
      .then((subscription) => {
        if (!subscription) {
          return;
        }
        if (disposed) {
          subscription.unsubscribe();
        } else {
          unsubscribe = subscription.unsubscribe;
        }
      })
      .catch(() => undefined);

    return () => {
      cancelled = true;
      disposed = true;
      unsubscribe?.();
    };
  }, [userId]);

  useEffect(() => {
    const sendHeartbeat = () => {
      presenceHeartbeat(presenceSessionId, 'web', authSessionId).catch(() => undefined);
    };
    sendHeartbeat();
    const timer = setInterval(sendHeartbeat, 45000);

    const handleUnload = () => {
      presenceEnd(presenceSessionId).catch(() => undefined);
    };
    window.addEventListener('beforeunload', handleUnload);

    return () => {
      clearInterval(timer);
      window.removeEventListener('beforeunload', handleUnload);
      presenceEnd(presenceSessionId).catch(() => undefined);
    };
  }, [presenceSessionId, authSessionId]);

  const handleSignOut = async () => {
    setSignOutBusy(true);
    setSignOutError(null);
    try {
      // End this device's session only. Other devices stay signed in.
      await presenceEnd(presenceSessionId).catch(() => undefined);
      await disableWebPushForUser().catch(() => undefined);
      const { error } = await supabase.auth.signOut({ scope: 'local' });
      if (error) {
        throw error;
      }
      setSignOutOpen(false);
    } catch (cause: unknown) {
      logger.error('Sign out failed', {
        message: cause instanceof Error ? cause.message : 'unknown error',
      });
      setSignOutError(
        cause instanceof Error ? cause.message : 'Sign out failed. Please try again.',
      );
    } finally {
      setSignOutBusy(false);
    }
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
        <h1 className="text-xl font-semibold">{t('app.notFound.title')}</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          {t('app.notFound.body')} <code>#/{location.path}</code>
        </p>
        <a href="#/feed" className="glass-button inline-flex rounded-lg px-4 py-2 text-sm">
          {t('app.notFound.action')}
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
            onClick={() => {
              setSignOutError(null);
              setSignOutOpen(true);
            }}
            className="rounded-lg border border-slate-300 px-3 py-1.5 text-sm font-medium text-slate-700 transition-colors hover:bg-slate-100 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            {t('app.signOut')}
          </button>
        }
      >
        {page}
        <CookieConsent />
      </AppShell>
      <Modal open={signOutOpen} title={t('app.signOut.title')} onClose={() => setSignOutOpen(false)}>
        <div className="space-y-3">
          <p className="text-sm text-slate-600 dark:text-slate-300">{t('app.signOut.body')}</p>
          {signOutError && (
            <p
              role="alert"
              className="rounded-lg bg-red-500/10 p-2 text-sm text-red-600 dark:text-red-400"
            >
              {signOutError}
            </p>
          )}
          <div className="flex justify-end gap-2">
            <button
              type="button"
              onClick={() => setSignOutOpen(false)}
              disabled={signOutBusy}
              className="rounded-lg border border-slate-300 px-3 py-1.5 text-sm dark:border-slate-700"
            >
              {t('app.cancel')}
            </button>
            <button
              type="button"
              onClick={() => void handleSignOut()}
              disabled={signOutBusy}
              className="rounded-lg bg-red-600 px-3 py-1.5 text-sm font-medium text-white disabled:opacity-50"
            >
              {signOutBusy ? t('app.signOut.busy') : t('app.logout')}
            </button>
          </div>
        </div>
      </Modal>
    </ErrorBoundary>
  );
}

function AppContent() {
  const { t } = useI18n();
  // `undefined` means the initial session restore is still in flight.
  const [session, setSession] = useState<Session | null | undefined>(undefined);
  const [passwordRecovery, setPasswordRecovery] = useState(false);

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

    const { data } = supabase.auth.onAuthStateChange((event, nextSession) => {
      if (active) {
        if (event === 'PASSWORD_RECOVERY') {
          setPasswordRecovery(true);
        } else if (event === 'SIGNED_OUT') {
          setPasswordRecovery(false);
        }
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
          {t('app.loadingSession')}
        </p>
      </div>
    );
  }

  if (passwordRecovery) {
    return <ResetPasswordScreen onDone={() => setPasswordRecovery(false)} />;
  }

  if (!session) {
    return <AuthScreen />;
  }

  return <AuthenticatedApp session={session} />;
}

export function App() {
  return (
    <I18nProvider>
      <AppContent />
    </I18nProvider>
  );
}
