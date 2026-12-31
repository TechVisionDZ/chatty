import { useCallback, useState, type FormEvent } from 'react';

import { BrandMark } from '@/components/ui/Brand';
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
  fetchNotificationPreferences,
  fetchPreferences,
  NOTIFICATION_GROUPS,
  reactivateMyAccount,
  saveNotificationPreference,
  savePreferences,
  type NotificationGroup,
  type PreferencesPatch,
  type UserPreferences,
} from '@/features/settings/api';
import { APP_INFO } from '@/lib/appInfo';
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
  const [notifPrefs, setNotifPrefs] = useState<Record<NotificationGroup, boolean>>(
    () =>
      Object.fromEntries(NOTIFICATION_GROUPS.map((group) => [group.key, true])) as Record<
        NotificationGroup,
        boolean
      >,
  );
  const [browserPermission, setBrowserPermission] = useState<string>(
    typeof Notification === 'undefined' ? 'unsupported' : Notification.permission,
  );

  const load = useCallback(async () => {
    try {
      const [nextPrefs, nextBlocked, nextMuted, nextNotif] = await Promise.all([
        fetchPreferences(currentUserId),
        fetchBlockedUsers().catch(() => [] as BlockedOrMutedUser[]),
        fetchMutedUsers().catch(() => [] as BlockedOrMutedUser[]),
        fetchNotificationPreferences(currentUserId).catch(() =>
          Object.fromEntries(NOTIFICATION_GROUPS.map((group) => [group.key, true])),
        ),
      ]);
      setNotifPrefs(nextNotif as Record<NotificationGroup, boolean>);
      applyTheme(nextPrefs.theme);
      setPrefs(nextPrefs);
      setBlocked(nextBlocked);
      setMuted(nextMuted);
      setError(null);
      const me = await fetchMyProfile();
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

  const toggleNotificationGroup = async (group: NotificationGroup, enabled: boolean) => {
    const previous = notifPrefs[group];
    setNotifPrefs((current) => ({ ...current, [group]: enabled }));
    setError(null);
    try {
      await saveNotificationPreference(currentUserId, group, enabled);
      setNotice('Notification preference saved.');
    } catch (cause: unknown) {
      setNotifPrefs((current) => ({ ...current, [group]: previous }));
      setError(errorMessage(cause));
    }
  };

  const requestBrowserNotifications = async () => {
    if (typeof Notification === 'undefined') {
      setBrowserPermission('unsupported');
      return;
    }
    try {
      const result = await Notification.requestPermission();
      setBrowserPermission(result);
    } catch {
      setBrowserPermission(Notification.permission);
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
      <header className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex min-w-0 items-center gap-3">
          <BrandMark className="h-12 w-auto shrink-0" />
          <div className="min-w-0 space-y-0.5">
            <h1 className="text-2xl font-semibold tracking-tight">Settings</h1>
            <p className="text-sm break-words text-slate-500 dark:text-slate-400">
              Signed in as {email ?? 'your account'}
            </p>
          </div>
        </div>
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

      <section className="space-y-3 rounded-2xl border border-electric-blue-500/30 bg-electric-blue-500/5 p-4 dark:border-ice-cyan-400/30">
        <h2 className="text-base font-semibold">
          Content Preferences{' '}
          <span lang="ar" dir="rtl">
            / تفضيلات المحتوى
          </span>
        </h2>
        <p className="text-sm text-slate-600 dark:text-slate-300">
          Choose your interests, tune recommendations, filter unwanted content, and review hidden
          accounts and topics. These preferences apply on Web and Android.
        </p>
        <button
          type="button"
          onClick={() => navigate('content-preferences')}
          className={btnPrimary}
        >
          Open Content Preferences
        </button>
      </section>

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
        <h2 className="text-base font-semibold">Notifications</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Choose which notification categories you want. These preferences are saved to your account
          and shared with the Android app. Email and push delivery depend on the configured
          providers.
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
          {NOTIFICATION_GROUPS.map((group) =>
            toggleRow(
              group.label,
              group.description,
              notifPrefs[group.key],
              (value) => void toggleNotificationGroup(group.key, value),
            ),
          )}
        </ul>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Privacy</h2>
        <ul className="divide-y divide-slate-200/70 dark:divide-slate-800/70">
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
        <div className="grid gap-3 sm:grid-cols-2">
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
              <option value="followers">Followers &amp; Friends</option>
              <option value="friends">Friends Only</option>
              <option value="nobody">Nobody</option>
            </select>
          </label>
          <label className="block">
            <span className={labelClass}>Who can see when I am online</span>
            <select
              value={prefs.presence_visibility ?? 'everyone'}
              onChange={(event) =>
                void patch({
                  presence_visibility: event.target.value as NonNullable<
                    UserPreferences['presence_visibility']
                  >,
                })
              }
              className={inputClass}
            >
              <option value="everyone">Everyone</option>
              <option value="followers">Followers</option>
              <option value="friends">Friends Only</option>
              <option value="nobody">Nobody</option>
            </select>
          </label>
          <label className="block">
            <span className={labelClass}>Who can see my last active time</span>
            <select
              value={prefs.last_seen_visibility ?? 'everyone'}
              onChange={(event) =>
                void patch({
                  last_seen_visibility: event.target.value as NonNullable<
                    UserPreferences['last_seen_visibility']
                  >,
                })
              }
              className={inputClass}
            >
              <option value="everyone">Everyone</option>
              <option value="followers">Followers</option>
              <option value="friends">Friends Only</option>
              <option value="nobody">Nobody</option>
            </select>
          </label>
        </div>
        <button
          type="button"
          onClick={() => navigate('legal/privacy')}
          className="text-sm text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
        >
          Read the Privacy Policy
        </button>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Permissions</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Chatty asks for a permission only when a feature needs it. You can change browser
          permissions from your browser site settings.
        </p>
        <ul className="space-y-2 text-sm">
          <li className="flex flex-wrap items-center justify-between gap-2">
            <span>
              <span className="block font-medium">Notifications</span>
              <span className="block text-xs text-slate-500 dark:text-slate-400">
                Browser permission status: {browserPermission}
              </span>
            </span>
            <button
              type="button"
              onClick={() => void requestBrowserNotifications()}
              disabled={browserPermission === 'granted' || browserPermission === 'unsupported'}
              className={btnSecondary}
            >
              {browserPermission === 'granted' ? 'Granted' : 'Allow notifications'}
            </button>
          </li>
          <li>
            <span className="block font-medium">Camera and microphone</span>
            <span className="block text-xs text-slate-500 dark:text-slate-400">
              Not used by the current web build. Uploading images and videos uses the file picker,
              which needs no camera or microphone permission.
            </span>
          </li>
          <li>
            <span className="block font-medium">Photos and videos</span>
            <span className="block text-xs text-slate-500 dark:text-slate-400">
              Files are selected by you with the browser file picker and uploaded only to Chatty
              storage.
            </span>
          </li>
        </ul>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Terms</h2>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Read the complete Chatty Terms of Service inside the app.
        </p>
        <button type="button" onClick={() => navigate('legal/terms')} className={btnSecondary}>
          Read the Terms of Service
        </button>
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

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <div className="flex items-center gap-3">
          <BrandMark markOnly className="h-10 w-10 shrink-0" />
          <div className="min-w-0">
            <h2 className="text-base font-semibold">About {APP_INFO.name}</h2>
            <p className="text-xs text-slate-500 dark:text-slate-400">Version {APP_INFO.version}</p>
          </div>
        </div>
        <p className="text-sm text-slate-600 dark:text-slate-300">{APP_INFO.description}</p>
        <dl className="grid gap-1 text-sm sm:grid-cols-2">
          <div className="flex gap-2">
            <dt className="text-slate-500 dark:text-slate-400">Developer:</dt>
            <dd>{APP_INFO.publisher}</dd>
          </div>
        </dl>
        <div className="flex flex-wrap gap-3 text-sm">
          <a
            href={APP_INFO.website}
            target="_blank"
            rel="noopener noreferrer"
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            Website
          </a>
          <a
            href={APP_INFO.support}
            target="_blank"
            rel="noopener noreferrer"
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            Support
          </a>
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
