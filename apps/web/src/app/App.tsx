import { useEffect, useState } from 'react';
import type { Session } from '@supabase/supabase-js';

import { AppShell } from '@/components/layout/AppShell';
import { AuthScreen } from '@/features/auth';
import { SocialHome } from '@/features/social/components/SocialHome';
import { logger } from '@/lib/logger';
import { supabase } from '@/lib/supabase';

export function App() {
  // `undefined` means the initial session restore is still in flight.
  const [session, setSession] = useState<Session | null | undefined>(undefined);

  useEffect(() => {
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

  const handleSignOut = () => {
    void supabase.auth.signOut().catch((cause: unknown) => {
      logger.error('Sign out failed', {
        message: cause instanceof Error ? cause.message : 'unknown error',
      });
    });
  };

  return (
    <AppShell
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
      <SocialHome currentUserId={session.user.id} />
    </AppShell>
  );
}
