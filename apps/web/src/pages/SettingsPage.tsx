import { useCallback, useState, type FormEvent } from 'react';

import { Modal } from '@/components/ui/Modal';
import {
  alertClass,
  btnDanger,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import {
  fetchBlockedUsers,
  fetchMutedUsers,
  unblockUser,
  unmuteUser,
  type BlockedOrMutedUser,
} from '@/features/profile/api';
import { fetchMyProfile } from '@/features/profile/api';
import {
  DEFAULT_PREFERENCES,
  deactivateMyAccount,
  deleteMyAccount,
  exportMyData,
  fetchPreferences,
  reactivateMyAccount,
  savePreferences,
  type PreferencesPatch,
  type UserPreferences,
} from '@/features/settings/api';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { applyTheme, type ThemePreference } from '@/lib/theme';
import { supabase } from '@/lib/supabase';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface SettingsPageProps {
  readonly currentUserId: string;
  readonly email: string | null;
}

export function SettingsPage({ currentUserId, email }: SettingsPageProps) {
  const [prefs, setPrefs] = useState<UserPreferences>(() => DEFAULT_PREFERENCES(currentUserId));
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [blocked, setBlocked] = useState<readonly BlockedOrMutedUser[]>([]);
  const [muted, setMuted] = useState<readonly BlockedOrMutedUser[]>([]);
  const [deleteOpen, setDeleteOpen] = useState(false);
  const [deleteConfirm, setDeleteConfirm] = useState('');
  const [deactivated, setDeactivated] = useState(false);

  const load = useCallback(async () => {
    try {
      const [nextPrefs, nextBlocked, nextMuted] = await Promise.all([
        fetchPreferences(currentUserId),
        fetchBlockedUsers().catch(() => [] as BlockedOrMutedUser[]),
        fetchMutedUsers().catch(() => [] as BlockedOrMutedUser[]),
      ]);
      applyTheme(nextPrefs.theme);
      setPrefs(nextPrefs);
      setBlocked(nextBlocked);
      setMuted(nextMuted);
      setError(null);
      const me = await fetchMyProfile(currentUserId);
      if (me.deactivated_at) {
        setDeactivated(true);
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(() => load(), [load]);

  const patch = async (changes: PreferencesPatch) => {
    const optimistic = { ...prefs, ...changes };
    setPrefs(optimistic);
    setError(null);
    setNotice(null);
    try {
      const saved = await savePreferences(currentUserId, changes, prefs);
      setPrefs(saved);
      if (changes.theme) {
        applyTheme(saved.theme);
      }
      setNotice('Preferences saved.');
    } catch (cause: unknown) {
      setPrefs(prefs);
      setError(errorMessage(cause));
    }
  };

  const handleExport = async () => {
    setBusy(true);
    setError(null);
    try {
      const payload = await exportMyData();
      const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const anchor = document.createElement('a');
      anchor.href = url;
      anchor.download = `chatty-export-${new Date().toISOString().slice(0, 10)}.json`;
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      URL.revokeObjectURL(url);
      setNotice('Your data export has been downloaded.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleDeactivate = async () => {
    if (
      !window.confirm(
        'Deactivate your account? Your profile and posts will be hidden until you sign in again and reactivate. Bookmark this page to reactivate.',
      )
    ) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await deactivateMyAccount();
      setDeactivated(true);
      setNotice('Account deactivated. Your content is hidden from other people.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleReactivate = async () => {
    setBusy(true);
    setError(null);
    try {
      await reactivateMyAccount();
      setDeactivated(false);
      setNotice('Welcome back — your account is active again.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async (event: FormEvent) => {
    event.preventDefault();
    if (deleteConfirm !== 'DELETE') {
      setError('Type DELETE exactly to confirm.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await deleteMyAccount();
      setDeleteOpen(false);
      await supabase.auth.signOut();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const toggleRow = (
    label: string,
    description: string,
    checked: boolean,
    onChange: (next: boolean) => void,
  ) => (
    <li className="flex items-center justify-between gap-3 py-2.5">
      <span>
        <span className="block text-sm font-medium">{label}</span>
        <span className="block text-xs text-slate-500 dark:text-slate-400">{description}</span>
      </span>
      <input
        type="checkbox"
        checked={checked}
        aria-label={label}
        onChange={(event) => onChange(event.target.checked)}
        className="h-4 w-4 accent-electric-blue-600"
      />
    </li>
  );

  if (loading) {
    return (
      <p role="status" className="text-sm text-slate-500">
        Loading settings…
      </p>
    );
  }

  return (
    <div className="mx-auto max-w-3xl space-y-6">
      <header className="space-y-1">
        <h1 className="text-2xl font-semibold tracking-tight">Settings</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Signed in as {email ?? 'your account'}. Changes are saved to your account and applied by
          the server.
        </p>
      </header>

      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}
      {notice && (
        <div
          role="status"
          className="rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-3 text-sm text-emerald-700 dark:text-emerald-300"
        >
          {notice}
        </div>
      )}

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Appearance</h2>
        <label className="block max-w-xs">
          <span className={labelClass}>Theme</span>
          <select
            value={prefs.theme}
            onChange={(event) => void patch({ theme: event.target.value as ThemePreference })}
            className={inputClass}
          >
            <option value="system">Match system</option>
            <option value="light">Light</option>
            <option value="dark">Dark</option>
          </select>
        </label>
      </section>

      <section className="space-y-1 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Notifications & privacy</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Email and push delivery are not connected on this deployment yet; those preferences are
          stored and will be honoured once a provider is configured.
        </p>
        <ul className="divide-y divide-slate-200/70 dark:divide-slate-800/70">
          {toggleRow(
            'In-app notifications',
            'Show notifications inside Chatty',
            prefs.in_app_notifications,
            (value) => void patch({ in_app_notifications: value }),
          )}
          {toggleRow(
            'Email notifications',
            'Sent by email once an email provider is configured',
            prefs.email_notifications,
            (value) => void patch({ email_notifications: value }),
          )}
          {toggleRow(
            'Push notifications',
            'Sent to the mobile app once push delivery is configured',
            prefs.push_notifications,
            (value) => void patch({ push_notifications: value }),
          )}
          {toggleRow(
            'Show activity status',
            'Let others see when you were last active',
            prefs.show_activity_status,
            (value) => void patch({ show_activity_status: value }),
          )}
          {toggleRow(
            'Analytics cookies',
            'Allow optional analytics cookies (none are loaded by default)',
            prefs.cookie_analytics,
            (value) => void patch({ cookie_analytics: value }),
          )}
        </ul>
        <div className="grid gap-3 pt-2 sm:grid-cols-2">
          <label className="block">
            <span className={labelClass}>Who can mention me</span>
            <select
              value={prefs.allow_mentions}
              onChange={(event) =>
                void patch({
                  allow_mentions: event.target.value as UserPreferences['allow_mentions'],
                })
              }
              className={inputClass}
            >
              <option value="everyone">Everyone</option>
              <option value="followers">People I follow</option>
              <option value="nobody">Nobody</option>
            </select>
          </label>
          <label className="block">
            <span className={labelClass}>Who can message me</span>
            <select
              value={prefs.allow_messages}
              onChange={(event) =>
                void patch({
                  allow_messages: event.target.value as UserPreferences['allow_messages'],
                })
              }
              className={inputClass}
            >
              <option value="everyone">Everyone</option>
              <option value="followers">People I follow</option>
              <option value="nobody">Nobody</option>
            </select>
          </label>
        </div>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Blocked accounts ({blocked.length})</h2>
        {blocked.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">You have not blocked anyone.</p>
        ) : (
          <ul className="space-y-1.5 text-sm">
            {blocked.map((user) => (
              <li
                key={user.id}
                className="flex items-center justify-between gap-2 rounded-lg border border-slate-200/70 p-2 dark:border-slate-800/70"
              >
                <span>
                  {user.display_name} <span className="text-slate-500">@{user.username}</span>
                </span>
                <button
                  type="button"
                  onClick={() =>
                    void unblockUser(user.id)
                      .then(load)
                      .catch((cause: unknown) => setError(errorMessage(cause)))
                  }
                  className={btnSecondary}
                >
                  Unblock
                </button>
              </li>
            ))}
          </ul>
        )}
        <h2 className="pt-2 text-base font-semibold">Muted accounts ({muted.length})</h2>
        {muted.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">You have not muted anyone.</p>
        ) : (
          <ul className="space-y-1.5 text-sm">
            {muted.map((user) => (
              <li
                key={user.id}
                className="flex items-center justify-between gap-2 rounded-lg border border-slate-200/70 p-2 dark:border-slate-800/70"
              >
                <span>
                  {user.display_name} <span className="text-slate-500">@{user.username}</span>
                </span>
                <button
                  type="button"
                  onClick={() =>
                    void unmuteUser(user.id)
                      .then(load)
                      .catch((cause: unknown) => setError(errorMessage(cause)))
                  }
                  className={btnSecondary}
                >
                  Unmute
                </button>
              </li>
            ))}
          </ul>
        )}
        {blocked.length === 0 && muted.length === 0 && (
          <p className="text-xs text-slate-400">
            Tip: open any profile to block or mute that account.
          </p>
        )}
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Your data</h2>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Download a JSON copy of your profile, preferences, posts, comments, communities and other
          data associated with your account.
        </p>
        <button
          type="button"
          disabled={busy}
          onClick={() => void handleExport()}
          className={btnSecondary}
        >
          {busy ? 'Preparing…' : 'Export my data (JSON)'}
        </button>
      </section>

      <section className="space-y-3 rounded-2xl border border-red-500/30 bg-red-500/5 p-4">
        <h2 className="text-base font-semibold text-red-700 dark:text-red-300">Account status</h2>
        <p className="text-sm text-slate-600 dark:text-slate-300">
          Deactivating hides your profile and content from other people without deleting anything.
          You can reactivate at any time. Deleting your account permanently removes your account and
          data and cannot be undone.
        </p>
        <div className="flex flex-wrap gap-2">
          {deactivated ? (
            <button
              type="button"
              disabled={busy}
              onClick={() => void handleReactivate()}
              className={btnPrimary}
            >
              Reactivate account
            </button>
          ) : (
            <button
              type="button"
              disabled={busy}
              onClick={() => void handleDeactivate()}
              className={btnSecondary}
            >
              Deactivate account
            </button>
          )}
          <button
            type="button"
            disabled={busy}
            onClick={() => setDeleteOpen(true)}
            className={btnDanger}
          >
            Delete account permanently
          </button>
        </div>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 text-sm dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Legal & policies</h2>
        <div className="flex flex-wrap gap-3">
          <button
            type="button"
            onClick={() => navigate('legal/terms')}
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            Terms of Service
          </button>
          <button
            type="button"
            onClick={() => navigate('legal/privacy')}
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            Privacy Policy
          </button>
          <button
            type="button"
            onClick={() => navigate('legal/guidelines')}
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            Community Guidelines
          </button>
        </div>
      </section>

      <Modal
        open={deleteOpen}
        title="Delete account permanently"
        onClose={() => setDeleteOpen(false)}
      >
        <form onSubmit={(event) => void handleDelete(event)} className="space-y-3">
          <p className="text-sm text-slate-600 dark:text-slate-300">
            This permanently deletes your account, posts, comments, messages, communities you own,
            and uploads. It cannot be undone. Type <strong className="font-mono">DELETE</strong> to
            confirm.
          </p>
          <input
            value={deleteConfirm}
            onChange={(event) => setDeleteConfirm(event.target.value)}
            aria-label="Type DELETE to confirm"
            autoComplete="off"
            className={inputClass}
          />
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setDeleteOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button
              type="submit"
              disabled={busy || deleteConfirm !== 'DELETE'}
              className={btnDanger}
            >
              {busy ? 'Deleting…' : 'Delete my account'}
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
