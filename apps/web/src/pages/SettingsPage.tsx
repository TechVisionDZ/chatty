import { useCallback, useEffect, useState, type FormEvent } from 'react';

import { BrandMark } from '@/components/ui/Brand';
import { Icon3D } from '@/components/ui/Icon3D';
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
  disableWebPushForUser,
  enableWebPushForUser,
  getWebPushDiagnostics,
} from '@/features/notifications/push';
import {
  fetchBlockedUsers,
  fetchMutedUsers,
  unblockUser,
  unmuteUser,
  type BlockedOrMutedUser,
} from '@/features/profile/api';
import { fetchMyProfile } from '@/features/profile/api';
import {
  changePassword,
  clearOtherPresenceSessions,
  decodeAuthSessionId,
  DEFAULT_PREFERENCES,
  deactivateMyAccount,
  deleteMyAccount,
  fetchMySessions,
  fetchNotificationPreferences,
  fetchPreferences,
  NOTIFICATION_GROUPS,
  revokeMySession,
  saveNotificationPreference,
  savePreferences,
  signOutAllDevices,
  signOutOtherDevices,
  submitUserReport,
  uploadReportScreenshot,
  type ActiveSession,
  type NotificationGroup,
  type PreferencesPatch,
  type ReportCategory,
  type UserPreferences,
} from '@/features/settings/api';
import { APP_INFO } from '@/lib/appInfo';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { LANGUAGES, isLanguage, useI18n } from '@/lib/i18n';
import { navigate } from '@/lib/router';
import { applyTheme, type ThemePreference } from '@/lib/theme';
import { supabase } from '@/lib/supabase';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface SettingsPageProps {
  readonly currentUserId: string;
  readonly email: string | null;
}

export function SettingsPage({ currentUserId, email }: SettingsPageProps) {
  const { t, language, setLanguage, formatDate, formatNumber } = useI18n();
  const [prefs, setPrefs] = useState<UserPreferences>(() => DEFAULT_PREFERENCES(currentUserId));
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [blocked, setBlocked] = useState<readonly BlockedOrMutedUser[]>([]);
  const [muted, setMuted] = useState<readonly BlockedOrMutedUser[]>([]);
  const [deleteOpen, setDeleteOpen] = useState(false);
  const [deleteConfirm, setDeleteConfirm] = useState('');
  const [notifPrefs, setNotifPrefs] = useState<Record<NotificationGroup, boolean>>(
    () =>
      Object.fromEntries(NOTIFICATION_GROUPS.map((group) => [group.key, true])) as Record<
        NotificationGroup,
        boolean
      >,
  );
  const [pushDiagnostics, setPushDiagnostics] = useState(() => getWebPushDiagnostics());
  const [browserPermission, setBrowserPermission] = useState<string>(
    typeof Notification === 'undefined' ? 'unsupported' : Notification.permission,
  );
  const [sessions, setSessions] = useState<readonly ActiveSession[]>([]);
  const [sessionsLoading, setSessionsLoading] = useState(true);
  const [sessionBusy, setSessionBusy] = useState(false);
  const [currentAuthSessionId, setCurrentAuthSessionId] = useState<string | null>(null);
  const [newPassword, setNewPassword] = useState('');
  const [confirmNewPassword, setConfirmNewPassword] = useState('');
  const [passwordBusy, setPasswordBusy] = useState(false);

  const [reportOpen, setReportOpen] = useState(false);
  const [reportCategory, setReportCategory] = useState<ReportCategory>('bug');
  const [reportSubject, setReportSubject] = useState('');
  const [reportDescription, setReportDescription] = useState('');
  const [reportFile, setReportFile] = useState<File | null>(null);
  const [reportBusy, setReportBusy] = useState(false);
  const [reportNotice, setReportNotice] = useState<string | null>(null);
  const [reportError, setReportError] = useState<string | null>(null);

  const handleReportSubmit = async (event: FormEvent) => {
    event.preventDefault();
    setReportError(null);
    setReportNotice(null);
    const sub = reportSubject.trim();
    const desc = reportDescription.trim();
    if (sub.length < 3 || sub.length > 200) {
      setReportError('Subject must be between 3 and 200 characters.');
      return;
    }
    if (desc.length < 10 || desc.length > 5000) {
      setReportError('Description must be at least 10 characters.');
      return;
    }
    setReportBusy(true);
    try {
      let screenshotUrl: string | null = null;
      if (reportFile) {
        if (reportFile.size > 5 * 1024 * 1024) {
          throw new Error('Screenshot file size must not exceed 5 MB.');
        }
        screenshotUrl = await uploadReportScreenshot(currentUserId, reportFile);
      }
      await submitUserReport({
        category: reportCategory,
        subject: sub,
        description: desc,
        screenshotUrl,
      });
      setReportNotice(t('report.success'));
      setReportSubject('');
      setReportDescription('');
      setReportFile(null);
      setTimeout(() => setReportOpen(false), 2500);
    } catch (err) {
      setReportError(errorMessage(err));
    } finally {
      setReportBusy(false);
    }
  };

  const refreshSessions = useCallback(async () => {
    try {
      const rows = await fetchMySessions();
      setSessions(rows);
    } catch {
      // Session list is best-effort; the section shows an empty state on failure.
    } finally {
      setSessionsLoading(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    const loadSessions = async () => {
      try {
        let authId: string | null = null;
        const auth = supabase.auth as unknown as {
          getSession?: () => Promise<{ data: { session: { access_token?: string } | null } }>;
        };
        if (typeof auth.getSession === 'function') {
          const { data } = await auth.getSession();
          authId = decodeAuthSessionId(data.session?.access_token);
        }
        if (active) {
          setCurrentAuthSessionId(authId);
        }
        await refreshSessions();
      } catch {
        if (active) {
          setSessionsLoading(false);
        }
      }
    };
    void loadSessions();
    return () => {
      active = false;
    };
  }, [refreshSessions, currentUserId]);

  const handleRevokeSession = async (row: ActiveSession) => {
    if (!row.auth_session_id) {
      setError(t('settings.sessions.noAuthId'));
      return;
    }
    if (!window.confirm(t('settings.sessions.confirmEnd'))) {
      return;
    }
    setSessionBusy(true);
    setError(null);
    try {
      const revoked = await revokeMySession(row.auth_session_id, currentAuthSessionId);
      setNotice(revoked ? t('settings.sessions.revoked') : t('settings.sessions.alreadyExpired'));
      await refreshSessions();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setSessionBusy(false);
    }
  };

  const handleLogoutOtherDevices = async () => {
    if (!window.confirm(t('settings.sessions.confirmOthers'))) {
      return;
    }
    setSessionBusy(true);
    setError(null);
    try {
      await signOutOtherDevices();
      await clearOtherPresenceSessions(currentAuthSessionId).catch(() => 0);
      setNotice(t('settings.sessions.othersDone'));
      await refreshSessions();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setSessionBusy(false);
    }
  };

  const handleLogoutAllDevices = async () => {
    if (!window.confirm(t('settings.sessions.confirmAll'))) {
      return;
    }
    setSessionBusy(true);
    setError(null);
    try {
      await signOutAllDevices();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
      setSessionBusy(false);
    }
  };

  const handleChangePassword = async (event: FormEvent) => {
    event.preventDefault();
    setError(null);
    setNotice(null);
    if (newPassword.length < 8) {
      setError(t('settings.password.tooShort'));
      return;
    }
    if (newPassword !== confirmNewPassword) {
      setError(t('settings.password.mismatch'));
      return;
    }
    setPasswordBusy(true);
    try {
      await changePassword(newPassword);
      setNewPassword('');
      setConfirmNewPassword('');
      setNotice(t('settings.password.updated'));
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setPasswordBusy(false);
    }
  };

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
      if (isLanguage(nextPrefs.language)) {
        setLanguage(nextPrefs.language);
      }
      setPrefs(nextPrefs);
      setBlocked(nextBlocked);
      setMuted(nextMuted);
      setError(null);
      await fetchMyProfile();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId, setLanguage]);

  useAsyncEffect(() => load(), [load]);

  const patch = async (changes: PreferencesPatch) => {
    const optimistic = { ...prefs, ...changes };
    setPrefs(optimistic);
    setError(null);
    setNotice(null);
    if (changes.language && isLanguage(changes.language)) {
      setLanguage(changes.language);
    }
    try {
      const saved = await savePreferences(currentUserId, changes, prefs);
      setPrefs(saved);
      if (changes.theme) {
        applyTheme(saved.theme);
      }
      if (isLanguage(saved.language)) {
        setLanguage(saved.language);
      }
      setNotice(t('settings.saved'));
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
      setNotice(t('settings.notifSaved'));
    } catch (cause: unknown) {
      setNotifPrefs((current) => ({ ...current, [group]: previous }));
      setError(errorMessage(cause));
    }
  };

  const requestBrowserNotifications = async () => {
    if (typeof Notification === 'undefined') {
      setBrowserPermission('unsupported');
      setPushDiagnostics(getWebPushDiagnostics());
      return;
    }
    try {
      const result = await Notification.requestPermission();
      setBrowserPermission(result);
      if (result === 'granted' && prefs.push_notifications) {
        await enableWebPushForUser(currentUserId);
      }
      setPushDiagnostics(getWebPushDiagnostics());
    } catch {
      setBrowserPermission(Notification.permission);
      setPushDiagnostics(getWebPushDiagnostics());
    }
  };

  const handlePushToggle = async (enabled: boolean) => {
    setPrefs((current) => ({ ...current, push_notifications: enabled }));
    setError(null);
    setNotice(null);
    try {
      const saved = await savePreferences(
        currentUserId,
        { push_notifications: enabled },
        prefs,
      );
      setPrefs(saved);
      if (enabled) {
        const result = await enableWebPushForUser(currentUserId);
        if (result.reason === 'permission-default') {
          setNotice(t('settings.push.unconfigured'));
        } else if (result.reason === 'permission-denied' || result.reason === 'error') {
          setNotice(
            `Push preference saved${result.message ? `: ${result.message}` : ''}.`,
          );
        } else if (result.reason === 'not-configured' || result.reason === 'unsupported') {
          setNotice(t('settings.push.unconfigured'));
        }
      } else {
        await disableWebPushForUser();
      }
      setPushDiagnostics(getWebPushDiagnostics());
    } catch (cause: unknown) {
      setPrefs(prefs);
      setError(errorMessage(cause));
    }
  };

  const handleDeactivate = async () => {
    if (!window.confirm(t('settings.account.deactivate.confirm'))) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await deactivateMyAccount();
      setNotice(t('settings.account.deactivated'));
      await supabase.auth.signOut({ scope: 'local' }).catch(() => undefined);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async (event: FormEvent) => {
    event.preventDefault();
    if (deleteConfirm !== 'DELETE') {
      setError(t('settings.account.delete.type'));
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

  const sectionTitle = (icon: Parameters<typeof Icon3D>[0]['name'], label: string) => (
    <h2 className="flex items-center gap-2 text-base font-semibold">
      <Icon3D name={icon} className="size-7" decorative />
      {label}
    </h2>
  );

  if (loading) {
    return (
      <p role="status" className="text-sm text-slate-500">
        {t('settings.loading')}
      </p>
    );
  }

  return (
    <div className="mx-auto max-w-3xl space-y-6">
      <header className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex min-w-0 items-center gap-3">
          <BrandMark className="h-12 w-auto shrink-0" />
          <div className="min-w-0 space-y-0.5">
            <h1 className="text-2xl font-semibold tracking-tight">{t('settings.title')}</h1>
            <p className="text-sm break-words text-slate-500 dark:text-slate-400">
              {t('settings.signedInAs', { name: email ?? t('settings.yourAccount') })}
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
        {sectionTitle('post', t('settings.contentPrefs'))}
        <p className="text-sm text-slate-600 dark:text-slate-300">
          {t('settings.contentPrefs.desc')}
        </p>
        <button
          type="button"
          onClick={() => navigate('content-preferences')}
          className={btnPrimary}
        >
          {t('settings.contentPrefs.open')}
        </button>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        {sectionTitle('appearance', t('settings.appearance'))}
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="block max-w-xs">
            <span className={labelClass}>{t('settings.theme')}</span>
            <select
              value={prefs.theme}
              onChange={(event) => void patch({ theme: event.target.value as ThemePreference })}
              className={inputClass}
            >
              <option value="system">{t('settings.theme.system')}</option>
              <option value="light">{t('settings.theme.light')}</option>
              <option value="dark">{t('settings.theme.dark')}</option>
            </select>
          </label>
          <label className="block max-w-xs">
            <span className={labelClass}>{t('settings.language')}</span>
            <select
              value={language}
              onChange={(event) => {
                const next = event.target.value;
                if (isLanguage(next)) {
                  void patch({ language: next });
                }
              }}
              className={inputClass}
            >
              {LANGUAGES.map((item) => (
                <option key={item.code} value={item.code}>
                  {item.nativeLabel} — {item.label}
                </option>
              ))}
            </select>
            <span className="mt-1 block text-xs text-slate-500 dark:text-slate-400">
              {t('settings.language.desc')}
            </span>
          </label>
        </div>
      </section>

      <section className="space-y-1 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        {sectionTitle('notifications', t('settings.notifications'))}
        <p className="text-xs text-slate-500 dark:text-slate-400">
          {t('settings.notifications.desc')}
        </p>
        <ul className="divide-y divide-slate-200/70 dark:divide-slate-800/70">
          {toggleRow(
            t('settings.inApp'),
            t('settings.inApp.desc'),
            prefs.in_app_notifications,
            (value) => void patch({ in_app_notifications: value }),
          )}
          {toggleRow(
            t('settings.email'),
            t('settings.email.desc'),
            prefs.email_notifications,
            (value) => void patch({ email_notifications: value }),
          )}
          {toggleRow(
            t('settings.push'),
            pushDiagnostics.configured
              ? t('settings.push.configured')
              : t('settings.push.unconfigured'),
            prefs.push_notifications,
            (value) => void handlePushToggle(value),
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
        {sectionTitle('privacy', t('settings.privacy'))}
        <ul className="divide-y divide-slate-200/70 dark:divide-slate-800/70">
          {toggleRow(
            t('settings.showActivity'),
            t('settings.showActivity.desc'),
            prefs.show_activity_status,
            (value) => void patch({ show_activity_status: value }),
          )}
          {toggleRow(
            t('settings.analytics'),
            t('settings.analytics.desc'),
            prefs.cookie_analytics,
            (value) => void patch({ cookie_analytics: value }),
          )}
        </ul>
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="block">
            <span className={labelClass}>{t('settings.allowMentions')}</span>
            <select
              value={prefs.allow_mentions}
              onChange={(event) =>
                void patch({
                  allow_mentions: event.target.value as UserPreferences['allow_mentions'],
                })
              }
              className={inputClass}
            >
              <option value="everyone">{t('settings.everyone')}</option>
              <option value="followers">{t('settings.peopleIFollow')}</option>
              <option value="nobody">{t('settings.nobody')}</option>
            </select>
          </label>
          <label className="block">
            <span className={labelClass}>{t('settings.allowMessages')}</span>
            <select
              value={prefs.allow_messages}
              onChange={(event) =>
                void patch({
                  allow_messages: event.target.value as UserPreferences['allow_messages'],
                })
              }
              className={inputClass}
            >
              <option value="everyone">{t('settings.everyone')}</option>
              <option value="followers">{t('settings.friendsAndFollowers')}</option>
              <option value="friends">{t('settings.friendsOnly')}</option>
              <option value="nobody">{t('settings.nobody')}</option>
            </select>
          </label>
          <label className="block">
            <span className={labelClass}>{t('settings.onlineVisibility')}</span>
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
              <option value="everyone">{t('settings.everyone')}</option>
              <option value="followers">{t('settings.followersOnly')}</option>
              <option value="friends">{t('settings.friendsOnly')}</option>
              <option value="nobody">{t('settings.nobody')}</option>
            </select>
          </label>
          <label className="block">
            <span className={labelClass}>{t('settings.lastSeenVisibility')}</span>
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
              <option value="everyone">{t('settings.everyone')}</option>
              <option value="followers">{t('settings.followersOnly')}</option>
              <option value="friends">{t('settings.friendsOnly')}</option>
              <option value="nobody">{t('settings.nobody')}</option>
            </select>
          </label>
        </div>
        <button
          type="button"
          onClick={() => navigate('legal/privacy')}
          className="text-sm text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
        >
          {t('settings.readPrivacy')}
        </button>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        {sectionTitle('security', t('settings.permissions'))}
        <p className="text-xs text-slate-500 dark:text-slate-400">
          {t('settings.permissions.desc')}
        </p>
        <ul className="space-y-2 text-sm">
          <li className="flex flex-wrap items-center justify-between gap-2">
            <span>
              <span className="block font-medium">{t('settings.permissions.notifications')}</span>
              <span className="block text-xs text-slate-500 dark:text-slate-400">
                {browserPermission}
              </span>
            </span>
            <button
              type="button"
              onClick={() => void requestBrowserNotifications()}
              disabled={browserPermission === 'granted' || browserPermission === 'unsupported'}
              className={btnSecondary}
            >
              {browserPermission === 'granted'
                ? t('settings.permissions.granted')
                : t('settings.permissions.allow')}
            </button>
          </li>
          <li>
            <span className="block font-medium">{t('settings.permissions.camera')}</span>
            <span className="block text-xs text-slate-500 dark:text-slate-400">
              {t('settings.permissions.camera.desc')}
            </span>
          </li>
          <li>
            <span className="block font-medium">{t('settings.permissions.photos')}</span>
            <span className="block text-xs text-slate-500 dark:text-slate-400">
              {t('settings.permissions.photos.desc')}
            </span>
          </li>
        </ul>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        {sectionTitle('pages', t('settings.terms'))}
        <p className="text-sm text-slate-500 dark:text-slate-400">{t('settings.terms.desc')}</p>
        <button type="button" onClick={() => navigate('legal/terms')} className={btnSecondary}>
          {t('settings.terms.read')}
        </button>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">
          {t('settings.blocked', { count: formatNumber(blocked.length) })}
        </h2>
        {blocked.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            {t('settings.blocked.empty')}
          </p>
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
                  {t('settings.unblock')}
                </button>
              </li>
            ))}
          </ul>
        )}
        <h2 className="pt-2 text-base font-semibold">
          {t('settings.muted', { count: formatNumber(muted.length) })}
        </h2>
        {muted.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">{t('settings.muted.empty')}</p>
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
                  {t('settings.unmute')}
                </button>
              </li>
            ))}
          </ul>
        )}
        {blocked.length === 0 && muted.length === 0 && (
          <p className="text-xs text-slate-400">{t('settings.blockTip')}</p>
        )}
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        {sectionTitle('device', t('settings.security'))}
        <p className="text-xs text-slate-500 dark:text-slate-400">
          {t('settings.security.desc')}
        </p>
        {sessionsLoading ? (
          <p role="status" className="text-sm text-slate-500">
            {t('settings.sessions.loading')}
          </p>
        ) : sessions.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            {t('settings.sessions.empty')}
          </p>
        ) : (
          <ul className="space-y-2 text-sm">
            {sessions.map((row) => {
              const isCurrent =
                row.is_current === true ||
                (row.auth_session_id !== null &&
                  currentAuthSessionId !== null &&
                  row.auth_session_id === currentAuthSessionId);
              return (
                <li
                  key={row.session_id}
                  className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-slate-200/70 p-3 dark:border-slate-800/70"
                >
                  <span className="min-w-0">
                    <span className="block font-medium capitalize">
                      {row.platform === 'web' ? t('settings.sessions.web') : row.platform}
                      {isCurrent && (
                        <span className="ms-2 rounded-full bg-emerald-500/15 px-2 py-0.5 text-xs font-medium text-emerald-700 dark:text-emerald-300">
                          {t('settings.sessions.thisDevice')}
                        </span>
                      )}
                    </span>
                    <span className="block text-xs text-slate-500 dark:text-slate-400">
                      {t('settings.sessions.lastActive', {
                        time: formatRelativeTime(row.last_seen_at),
                      })}{' '}
                      ·{' '}
                      {t('settings.sessions.signedIn', {
                        date: formatDate(row.created_at, { dateStyle: 'medium' }),
                      })}
                    </span>
                  </span>
                  {!isCurrent && (
                    <button
                      type="button"
                      disabled={sessionBusy || !row.auth_session_id}
                      onClick={() => void handleRevokeSession(row)}
                      className={btnSecondary}
                      title={
                        row.auth_session_id
                          ? t('settings.sessions.end')
                          : t('settings.sessions.noAuthId')
                      }
                    >
                      {t('settings.sessions.end')}
                    </button>
                  )}
                </li>
              );
            })}
          </ul>
        )}
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            disabled={sessionBusy}
            onClick={() => void handleLogoutOtherDevices()}
            className={btnSecondary}
          >
            {t('settings.sessions.endOther')}
          </button>
          <button
            type="button"
            disabled={sessionBusy}
            onClick={() => void handleLogoutAllDevices()}
            className={btnDanger}
          >
            {t('settings.sessions.endAll')}
          </button>
        </div>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        {sectionTitle('password', t('settings.password'))}
        <p className="text-sm text-slate-500 dark:text-slate-400">
          {t('settings.password.desc')}
        </p>
        <form onSubmit={(event) => void handleChangePassword(event)} className="space-y-3">
          <label className="block">
            <span className={labelClass}>{t('settings.password.new')}</span>
            <input
              type="password"
              autoComplete="new-password"
              minLength={8}
              required
              value={newPassword}
              onChange={(event) => setNewPassword(event.target.value)}
              className={inputClass}
            />
            <span className="mt-1 block text-xs text-slate-500 dark:text-slate-400">
              {t('settings.password.hint')}
            </span>
          </label>
          <label className="block">
            <span className={labelClass}>{t('settings.password.confirm')}</span>
            <input
              type="password"
              autoComplete="new-password"
              required
              value={confirmNewPassword}
              onChange={(event) => setConfirmNewPassword(event.target.value)}
              className={inputClass}
            />
          </label>
          <button type="submit" disabled={passwordBusy} className={btnSecondary}>
            {passwordBusy ? t('settings.password.updating') : t('settings.password.update')}
          </button>
        </form>
      </section>

      <section className="space-y-3 rounded-2xl border border-red-500/30 bg-red-500/5 p-4">
        {sectionTitle('security', t('settings.account'))}
        <p className="text-sm text-slate-600 dark:text-slate-300">
          {t('settings.account.desc')}
        </p>
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            disabled={busy}
            onClick={() => void handleDeactivate()}
            className={btnSecondary}
          >
            <Icon3D name="deactivate" className="size-5" decorative />
            {t('settings.account.deactivate')}
          </button>
          <button
            type="button"
            disabled={busy}
            onClick={() => setDeleteOpen(true)}
            className={btnDanger}
          >
            <Icon3D name="delete" className="size-5" decorative />
            {t('settings.account.delete')}
          </button>
        </div>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <div className="flex items-center gap-3">
          <Icon3D name="report" className="size-6 text-amber-500" decorative />
          <div>
            <h2 className="text-base font-semibold">{t('settings.reportProblem')}</h2>
            <p className="text-xs text-slate-500 dark:text-slate-400">
              {t('settings.reportProblem.desc')}
            </p>
          </div>
        </div>
        <button
          type="button"
          onClick={() => {
            setReportError(null);
            setReportNotice(null);
            setReportOpen(true);
          }}
          className={btnPrimary}
        >
          <Icon3D name="report" className="size-5" decorative />
          {t('settings.reportProblem.open')}
        </button>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 text-sm dark:border-slate-800/80 dark:bg-slate-900/60">
        {sectionTitle('help', t('settings.legal'))}
        <div className="flex flex-wrap gap-3">
          <button
            type="button"
            onClick={() => navigate('legal/terms')}
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            {t('settings.terms')}
          </button>
          <button
            type="button"
            onClick={() => navigate('legal/privacy')}
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            {t('settings.privacy')}
          </button>
          <button
            type="button"
            onClick={() => navigate('legal/guidelines')}
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            {t('settings.legal.guidelines')}
          </button>
        </div>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <div className="flex items-center gap-3">
          <BrandMark markOnly className="h-10 w-10 shrink-0" />
          <div className="min-w-0">
            <h2 className="text-base font-semibold">
              {t('settings.about', { name: APP_INFO.name })}
            </h2>
            <p className="text-xs text-slate-500 dark:text-slate-400">
              {t('settings.version', { version: APP_INFO.version })}
            </p>
          </div>
        </div>
        <p className="text-sm text-slate-600 dark:text-slate-300">{APP_INFO.description}</p>
        <dl className="grid gap-1 text-sm sm:grid-cols-2">
          <div className="flex gap-2">
            <dt className="text-slate-500 dark:text-slate-400">{t('settings.developer')}</dt>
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
            {t('settings.website')}
          </a>
          <a
            href={APP_INFO.support}
            target="_blank"
            rel="noopener noreferrer"
            className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
          >
            {t('settings.support')}
          </a>
        </div>
      </section>

      <Modal
        open={reportOpen}
        title={t('settings.reportProblem')}
        onClose={() => setReportOpen(false)}
      >
        <form onSubmit={(event) => void handleReportSubmit(event)} className="space-y-4">
          {reportNotice && (
            <div className="rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-3 text-sm text-emerald-600 dark:text-emerald-400" role="status">
              {reportNotice}
            </div>
          )}
          {reportError && (
            <div className={alertClass} role="alert">
              {reportError}
            </div>
          )}

          <div>
            <label className={labelClass}>{t('report.category')}</label>
            <select
              value={reportCategory}
              onChange={(e) => setReportCategory(e.target.value as ReportCategory)}
              className={inputClass}
            >
              <option value="bug">{t('report.category.bug')}</option>
              <option value="account">{t('report.category.account')}</option>
              <option value="security">{t('report.category.security')}</option>
              <option value="abuse">{t('report.category.abuse')}</option>
              <option value="feature">{t('report.category.feature')}</option>
              <option value="other">{t('report.category.other')}</option>
            </select>
          </div>

          <div>
            <label className={labelClass}>{t('report.subject')} *</label>
            <input
              type="text"
              required
              value={reportSubject}
              onChange={(e) => setReportSubject(e.target.value)}
              placeholder={t('report.subject.placeholder')}
              className={inputClass}
              maxLength={200}
            />
          </div>

          <div>
            <label className={labelClass}>{t('report.description')} *</label>
            <textarea
              required
              rows={4}
              value={reportDescription}
              onChange={(e) => setReportDescription(e.target.value)}
              placeholder={t('report.description.placeholder')}
              className={inputClass}
              maxLength={5000}
            />
          </div>

          <div>
            <label className={labelClass}>{t('report.screenshot')}</label>
            <input
              type="file"
              accept="image/jpeg,image/png,image/webp"
              onChange={(e) => {
                const file = e.target.files?.[0] ?? null;
                if (file && file.size > 5 * 1024 * 1024) {
                  setReportError(t('report.error.fileSize'));
                  setReportFile(null);
                  e.target.value = '';
                } else {
                  setReportError(null);
                  setReportFile(file);
                }
              }}
              className="block w-full text-xs text-slate-500 file:mr-3 file:rounded-lg file:border-0 file:bg-slate-100 file:px-3 file:py-1.5 file:text-xs file:font-semibold file:text-slate-700 hover:file:bg-slate-200 dark:file:bg-slate-800 dark:file:text-slate-200"
            />
            {reportFile && (
              <div className="mt-2 flex items-center justify-between text-xs text-slate-500">
                <span>{reportFile.name} ({(reportFile.size / 1024 / 1024).toFixed(2)} MB)</span>
                <button
                  type="button"
                  onClick={() => setReportFile(null)}
                  className="text-rose-500 hover:underline"
                >
                  Remove
                </button>
              </div>
            )}
          </div>

          <div className="flex justify-end gap-2 pt-2">
            <button
              type="button"
              onClick={() => setReportOpen(false)}
              className={btnSecondary}
              disabled={reportBusy}
            >
              {t('app.cancel')}
            </button>
            <button
              type="submit"
              disabled={reportBusy || !reportSubject.trim() || reportDescription.trim().length < 10}
              className={btnPrimary}
            >
              {reportBusy ? t('report.submitting') : t('report.submit')}
            </button>
          </div>
        </form>
      </Modal>

      <Modal
        open={deleteOpen}
        title={t('settings.account.delete.title')}
        onClose={() => setDeleteOpen(false)}
      >
        <form onSubmit={(event) => void handleDelete(event)} className="space-y-3">
          <p className="text-sm text-slate-600 dark:text-slate-300">
            {t('settings.account.delete.desc')} {t('settings.account.delete.type')}
          </p>
          <input
            value={deleteConfirm}
            onChange={(event) => setDeleteConfirm(event.target.value)}
            aria-label={t('settings.account.delete.confirmLabel')}
            autoComplete="off"
            className={inputClass}
          />
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setDeleteOpen(false)} className={btnSecondary}>
              {t('app.cancel')}
            </button>
            <button
              type="submit"
              disabled={busy || deleteConfirm !== 'DELETE'}
              className={btnDanger}
            >
              {busy
                ? t('settings.account.deleting')
                : t('settings.account.delete.action')}
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
