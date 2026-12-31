import { useCallback, useEffect, useState, type FormEvent } from 'react';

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
  adminDashboardStats,
  adminListAuditLogs,
  adminListModerationActions,
  adminListUsers,
  adminPlatformOverview,
  adminSetRole,
  adminSetSetting,
  listModerationReports,
  moderateSetContentHidden,
  moderateSetUserSuspension,
  moderateUpdateReportStatus,
  resolveReport,
  type AdminDashboardStats,
  type AdminPlatformOverview,
  type AdminUserRow,
  type AuditLogRow,
  type ModerationActionRow,
  type ModerationReport,
  type ReportResolution,
  type ReportStatus,
} from '@/features/moderation/api';
import {
  fetchMyRoles,
  listVerificationRequests,
  reviewVerificationRequest,
  type VerificationRequestRow,
} from '@/features/profile/api';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { supabase } from '@/lib/supabase';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface AdminPageProps {
  readonly currentUserId: string;
}

type AdminTab =
  'overview' | 'reports' | 'users' | 'actions' | 'audit' | 'settings' | 'verification';

const SETTING_KEYS = [
  { key: 'platform.name', label: 'Platform name', type: 'string' },
  { key: 'platform.registration_open', label: 'Registration open', type: 'boolean' },
  { key: 'platform.max_post_length', label: 'Max post length', type: 'number' },
  { key: 'platform.max_media_per_post', label: 'Max media per post', type: 'number' },
  {
    key: 'moderation.auto_hide_reports',
    label: 'Auto-hide content after N open reports',
    type: 'number',
  },
] as const;

export function AdminPage({ currentUserId }: AdminPageProps) {
  const [roles, setRoles] = useState<{ isAdmin: boolean; isModerator: boolean } | null>(null);
  const [tab, setTab] = useState<AdminTab>('overview');
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const [stats, setStats] = useState<AdminDashboardStats | null>(null);
  const [overview, setOverview] = useState<AdminPlatformOverview | null>(null);
  const [reports, setReports] = useState<readonly ModerationReport[]>([]);
  const [reportStatus, setReportStatus] = useState<ReportStatus>('open');
  const [users, setUsers] = useState<readonly AdminUserRow[]>([]);
  const [userQuery, setUserQuery] = useState('');
  const [actions, setActions] = useState<readonly ModerationActionRow[]>([]);
  const [audit, setAudit] = useState<readonly AuditLogRow[]>([]);
  const [verificationRequests, setVerificationRequests] = useState<
    readonly VerificationRequestRow[]
  >([]);
  const [verificationFilter, setVerificationFilter] = useState('pending');
  const [settings, setSettings] = useState<Record<string, string>>({});
  const [resolving, setResolving] = useState<ModerationReport | null>(null);
  const [resolution, setResolution] = useState<ReportResolution>('content_removed');
  const [resolutionNote, setResolutionNote] = useState('');
  const [suspending, setSuspending] = useState<AdminUserRow | null>(null);
  const [suspendReason, setSuspendReason] = useState('');

  useEffect(() => {
    fetchMyRoles(currentUserId)
      .then((next) => {
        setRoles(next);
        if (next.isAdmin) {
          setTab('overview');
        } else if (next.isModerator) {
          setTab('reports');
        }
      })
      .catch((cause: unknown) => setError(errorMessage(cause)));
  }, [currentUserId]);

  const loadTab = useCallback(async () => {
    if (!roles) {
      return;
    }
    setError(null);
    try {
      if (tab === 'overview' && roles.isAdmin) {
        const [nextStats, nextOverview] = await Promise.all([
          adminDashboardStats(),
          adminPlatformOverview(),
        ]);
        setStats(nextStats);
        setOverview(nextOverview);
      } else if (tab === 'reports') {
        setReports(await listModerationReports(reportStatus, 100));
      } else if (tab === 'users' && roles.isAdmin) {
        setUsers(await adminListUsers(userQuery, 50));
      } else if (tab === 'actions') {
        setActions(await adminListModerationActions(50));
      } else if (tab === 'verification') {
        setVerificationRequests(
          await listVerificationRequests(verificationFilter || 'pending', 100),
        );
      } else if (tab === 'audit' && roles.isAdmin) {
        setAudit(await adminListAuditLogs(100));
      } else if (tab === 'settings' && roles.isAdmin) {
        const { data, error: settingsError } = await supabase
          .from('platform_settings')
          .select('key, value')
          .order('key');
        if (settingsError) {
          throw new Error(settingsError.message);
        }
        const next: Record<string, string> = {};
        for (const row of (data ?? []) as unknown as { key: string; value: unknown }[]) {
          next[row.key] = typeof row.value === 'string' ? row.value : JSON.stringify(row.value);
        }
        setSettings(next);
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  }, [roles, tab, reportStatus, userQuery, verificationFilter]);

  useAsyncEffect(() => loadTab(), [loadTab]);

  const run = async (label: string, action: () => Promise<unknown>) => {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await action();
      setNotice(label);
      await loadTab();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  if (roles === null) {
    return error ? (
      <div role="alert" className={alertClass}>
        {error}
      </div>
    ) : (
      <p role="status" className="text-sm text-slate-500">
        Checking permissions…
      </p>
    );
  }

  if (!roles.isAdmin && !roles.isModerator) {
    return (
      <div className="mx-auto max-w-xl space-y-3 rounded-2xl border border-slate-200 bg-white/80 p-6 dark:border-slate-800 dark:bg-slate-900/60">
        <h1 className="text-xl font-semibold">Admin console</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          You do not have moderator or administrator permissions. Access is enforced on the server
          by database roles; this message is only informational.
        </p>
      </div>
    );
  }

  const tabs: readonly {
    readonly id: AdminTab;
    readonly label: string;
    readonly adminOnly: boolean;
  }[] = [
    { id: 'overview', label: 'Overview', adminOnly: true },
    { id: 'reports', label: 'Reports', adminOnly: false },
    { id: 'users', label: 'Users & roles', adminOnly: true },
    { id: 'actions', label: 'Moderation log', adminOnly: false },
    { id: 'audit', label: 'Audit log', adminOnly: true },
    { id: 'verification', label: 'Verification', adminOnly: false },
    { id: 'settings', label: 'Settings', adminOnly: true },
  ];

  const visibleTabs = tabs.filter((item) => roles.isAdmin || !item.adminOnly);

  const submitResolution = async (event: FormEvent) => {
    event.preventDefault();
    if (!resolving) {
      return;
    }
    const target = resolving;
    setResolving(null);
    await run('Report resolved.', async () => {
      await resolveReport(target.id, resolution, resolutionNote);
      if (resolution === 'user_suspended' && target.target_author_id) {
        // Suspension of the author requires an explicit reason; keep the note as reason.
        await moderateSetUserSuspension(
          target.target_author_id,
          true,
          resolutionNote || 'Suspended via report resolution',
        );
      }
      if (
        resolution === 'content_removed' &&
        target.target_type !== 'user' &&
        target.target_type !== 'community'
      ) {
        await moderateSetContentHidden(
          target.target_type as 'post' | 'comment' | 'story' | 'message',
          target.target_id,
          true,
          resolutionNote || `Removed via report ${target.id}`,
        );
      }
      setResolutionNote('');
    });
  };

  const submitSuspend = async (event: FormEvent) => {
    event.preventDefault();
    if (!suspending) {
      return;
    }
    const target = suspending;
    setSuspending(null);
    await run(target.is_suspended ? 'Account reinstated.' : 'Account suspended.', async () => {
      await moderateSetUserSuspension(
        target.id,
        !target.is_suspended,
        target.is_suspended ? suspendReason || null : suspendReason || 'Suspended by moderator',
      );
      setSuspendReason('');
    });
  };

  const reviewVerification = async (request: VerificationRequestRow, approve: boolean) => {
    await run(approve ? 'Verification approved.' : 'Verification rejected.', async () => {
      await reviewVerificationRequest(
        request.id,
        approve,
        approve ? undefined : (window.prompt('Reason for rejection') ?? 'Not approved'),
      );
    });
  };

  const submitSetting = async (key: string, type: (typeof SETTING_KEYS)[number]['type']) => {
    const raw = settings[key] ?? '';
    let value: unknown = raw;
    if (type === 'boolean') {
      if (raw !== 'true' && raw !== 'false') {
        setError('Enter true or false.');
        return;
      }
      value = raw === 'true';
    } else if (type === 'number') {
      const parsed = Number(raw);
      if (!Number.isFinite(parsed)) {
        setError('Enter a valid number.');
        return;
      }
      value = parsed;
    }
    await run('Setting saved.', () => adminSetSetting(key, value));
  };

  return (
    <div className="mx-auto max-w-4xl space-y-5">
      <header>
        <h1 className="text-2xl font-semibold tracking-tight">Admin console</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Signed in as {roles.isAdmin ? 'administrator' : 'moderator'}. Every action below is
          authorised and audited server-side.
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

      <div
        role="tablist"
        aria-label="Admin sections"
        className="flex flex-wrap gap-1 border-b border-slate-200 dark:border-slate-800"
      >
        {visibleTabs.map((item) => (
          <button
            key={item.id}
            type="button"
            role="tab"
            aria-selected={tab === item.id}
            onClick={() => setTab(item.id)}
            className={
              tab === item.id
                ? 'border-b-2 border-electric-blue-500 px-3 py-2 text-sm font-semibold text-electric-blue-600 dark:text-ice-cyan-400'
                : 'border-b-2 border-transparent px-3 py-2 text-sm text-slate-500 hover:text-slate-800 dark:text-slate-400'
            }
          >
            {item.label}
          </button>
        ))}
      </div>

      {tab === 'overview' && (
        <>
          {!stats ? (
            <p role="status" className="text-sm text-slate-500">
              Loading statistics…
            </p>
          ) : (
            <div className="grid gap-3 sm:grid-cols-3">
              {[
                ['Total users', stats.users_total],
                ['Active in last 7 days', stats.users_active_7d],
                ['Suspended users', stats.users_suspended],
                ['Deactivated users', stats.users_deactivated],
                ['Posts total', stats.posts_total],
                ['Hidden posts', stats.posts_hidden],
                ['Comments', stats.comments_total],
                ['Communities', stats.communities_total],
                ['Pages', overview?.pages_total ?? '—'],
                ['Groups', overview?.groups_total ?? '—'],
                ['Active stories', stats.stories_active],
                ['Shorts total', overview?.shorts_total ?? '—'],
                ['Hidden shorts', overview?.shorts_hidden ?? '—'],
                ['Messages', stats.messages_total],
                ['Open reports', stats.reports_open],
                ['Pending reports', overview?.reports_pending ?? '—'],
                ['Under review', overview?.reports_under_review ?? '—'],
                ['Total reports', stats.reports_total],
                ['Pending verification', overview?.verification_pending ?? '—'],
                ['Marketplace listings', overview?.marketplace_listings_total ?? '—'],
                ['Active listings', overview?.marketplace_listings_active ?? '—'],
                ['Jobs total', overview?.jobs_total ?? '—'],
                ['Active jobs', overview?.jobs_active ?? '—'],
                ['Job applications', overview?.job_applications_total ?? '—'],
              ].map(([label, value]) => (
                <div
                  key={String(label)}
                  className="rounded-xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60"
                >
                  <p className="text-xs tracking-wide text-slate-500 uppercase dark:text-slate-400">
                    {label}
                  </p>
                  <p className="mt-1 text-2xl font-semibold">{String(value)}</p>
                </div>
              ))}
              <div className="rounded-xl border border-slate-200/80 bg-white/80 p-4 sm:col-span-3 dark:border-slate-800/80 dark:bg-slate-900/60">
                <p className="text-xs tracking-wide text-slate-500 uppercase dark:text-slate-400">
                  Role assignments
                </p>
                <p className="mt-1 text-sm">
                  {Object.entries(stats.roles ?? {})
                    .map(([role, count]) => `${role}: ${count}`)
                    .join(' · ') || 'No elevated roles assigned.'}
                </p>
                <p className="mt-1 text-xs text-slate-400">
                  Generated {new Date(stats.generated_at).toLocaleString()}
                </p>
              </div>
              {overview && overview.recent_activity.length > 0 && (
                <div className="rounded-xl border border-slate-200/80 bg-white/80 p-4 sm:col-span-3 dark:border-slate-800/80 dark:bg-slate-900/60">
                  <p className="text-xs tracking-wide text-slate-500 uppercase dark:text-slate-400">
                    Recent activity
                  </p>
                  <ul className="mt-2 space-y-1 text-xs text-slate-600 dark:text-slate-300">
                    {overview.recent_activity.slice(0, 10).map((entry) => (
                      <li key={entry.id}>
                        {formatRelativeTime(entry.created_at)} — {entry.action} ({entry.entity_type}
                        ){entry.actor_username ? ` by @${entry.actor_username}` : ''}
                      </li>
                    ))}
                  </ul>
                </div>
              )}
            </div>
          )}
        </>
      )}

      {tab === 'reports' && (
        <div className="space-y-3">
          <div className="flex items-center gap-2">
            <label htmlFor="report-status" className="text-sm text-slate-500">
              Status
            </label>
            <select
              id="report-status"
              value={reportStatus}
              onChange={(event) => setReportStatus(event.target.value as ReportStatus)}
              className="rounded-lg border border-slate-200 bg-white px-2 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900"
            >
              <option value="open">Open / Pending</option>
              <option value="pending">Pending</option>
              <option value="under_review">Under review</option>
              <option value="resolved">Resolved</option>
              <option value="rejected">Rejected</option>
              <option value="dismissed">Dismissed</option>
            </select>
            <button type="button" onClick={() => void loadTab()} className={btnSecondary}>
              Refresh
            </button>
          </div>
          {reports.length === 0 ? (
            <p className="rounded-xl border border-dashed border-slate-300 p-6 text-center text-sm text-slate-500 dark:border-slate-700">
              No {reportStatus} reports.
            </p>
          ) : (
            <ul className="space-y-2">
              {reports.map((report) => (
                <li
                  key={report.id}
                  className="space-y-2 rounded-xl border border-slate-200/80 bg-white/80 p-4 text-sm dark:border-slate-800/80 dark:bg-slate-900/60"
                >
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="rounded-full bg-red-500/10 px-2 py-0.5 text-xs font-medium text-red-600 dark:text-red-400">
                      {report.target_type}
                    </span>
                    <span className="font-semibold">{report.reason}</span>
                    <span className="text-xs text-slate-500">
                      by @{report.reporter_username || 'unknown'} ·{' '}
                      {formatRelativeTime(report.created_at)}
                    </span>
                    <span className="ml-auto text-xs text-slate-500">
                      {report.status}
                      {report.resolution ? ` · ${report.resolution}` : ''}
                    </span>
                  </div>
                  <p className="text-xs text-slate-500 dark:text-slate-400">
                    Target: {report.target_id}
                    {report.target_author_username
                      ? ` · author @${report.target_author_username}`
                      : ''}
                  </p>
                  {report.target_preview && (
                    <p className="rounded-lg bg-slate-100 p-2 text-xs text-slate-700 dark:bg-slate-800 dark:text-slate-200">
                      {report.target_preview}
                    </p>
                  )}
                  {report.details && (
                    <p className="text-xs text-slate-600 dark:text-slate-300">
                      Details: {report.details}
                    </p>
                  )}
                  <div className="flex flex-wrap gap-2">
                    {['open', 'pending', 'under_review'].includes(report.status) && (
                      <button
                        type="button"
                        onClick={() => {
                          setResolution('content_removed');
                          setResolutionNote('');
                          setResolving(report);
                        }}
                        className={btnPrimary}
                      >
                        Resolve…
                      </button>
                    )}
                    {report.status !== 'under_review' &&
                      ['open', 'pending'].includes(report.status) && (
                        <button
                          type="button"
                          disabled={busy}
                          onClick={() =>
                            void run('Report marked under review.', () =>
                              moderateUpdateReportStatus(report.id, 'under_review'),
                            )
                          }
                          className={btnSecondary}
                        >
                          Mark under review
                        </button>
                      )}
                    {report.status !== 'rejected' &&
                      ['open', 'pending', 'under_review'].includes(report.status) && (
                        <button
                          type="button"
                          disabled={busy}
                          onClick={() =>
                            void run('Report rejected.', () =>
                              moderateUpdateReportStatus(report.id, 'rejected'),
                            )
                          }
                          className={btnSecondary}
                        >
                          Reject
                        </button>
                      )}
                    {[
                      'post',
                      'comment',
                      'story',
                      'message',
                      'page',
                      'short',
                      'marketplace_listing',
                      'job',
                    ].includes(report.target_type) && (
                      <button
                        type="button"
                        disabled={busy}
                        onClick={() =>
                          void run('Content hidden.', () =>
                            moderateSetContentHidden(
                              report.target_type as
                                | 'post'
                                | 'comment'
                                | 'story'
                                | 'message'
                                | 'page'
                                | 'short'
                                | 'marketplace_listing'
                                | 'job',
                              report.target_id,
                              true,
                              'Hidden by moderator',
                            ),
                          )
                        }
                        className={btnSecondary}
                      >
                        Hide {report.target_type.replace('_', ' ')}
                      </button>
                    )}
                    {report.target_author_id && (
                      <button
                        type="button"
                        disabled={busy}
                        onClick={() =>
                          void run('Author suspended.', () =>
                            moderateSetUserSuspension(
                              report.target_author_id ?? '',
                              true,
                              'Suspended from report review',
                            ),
                          )
                        }
                        className={btnDanger}
                      >
                        Suspend author
                      </button>
                    )}
                  </div>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}

      {tab === 'users' && (
        <div className="space-y-3">
          <form
            onSubmit={(event) => {
              event.preventDefault();
              void loadTab();
            }}
            className="flex gap-2"
          >
            <label htmlFor="admin-user-search" className="sr-only">
              Search users
            </label>
            <input
              id="admin-user-search"
              type="search"
              value={userQuery}
              onChange={(event) => setUserQuery(event.target.value)}
              placeholder="Search username, name or email"
              className={inputClass}
            />
            <button type="submit" className={btnPrimary}>
              Search
            </button>
          </form>
          <ul className="space-y-2">
            {users.map((user) => (
              <li
                key={user.id}
                className="space-y-2 rounded-xl border border-slate-200/80 bg-white/80 p-4 text-sm dark:border-slate-800/80 dark:bg-slate-900/60"
              >
                <div className="flex flex-wrap items-center gap-2">
                  <strong>{user.display_name}</strong>
                  <span className="text-slate-500">@{user.username}</span>
                  {user.email && <span className="text-xs text-slate-400">{user.email}</span>}
                  {user.is_suspended && (
                    <span className="rounded-full bg-red-500/10 px-2 py-0.5 text-xs text-red-500">
                      Suspended
                    </span>
                  )}
                  {user.deactivated_at && (
                    <span className="rounded-full bg-slate-500/10 px-2 py-0.5 text-xs text-slate-500">
                      Deactivated
                    </span>
                  )}
                  {user.roles.map((role) => (
                    <span
                      key={role}
                      className="text-electric-blue-700 dark:text-ice-cyan-300 rounded-full bg-electric-blue-500/10 px-2 py-0.5 text-xs"
                    >
                      {role}
                    </span>
                  ))}
                </div>
                <p className="text-xs text-slate-500">
                  Joined {new Date(user.created_at).toLocaleDateString()} · {user.followers_count}{' '}
                  followers
                  {user.last_active_at
                    ? ` · last active ${formatRelativeTime(user.last_active_at)}`
                    : ''}
                </p>
                {user.is_suspended && user.suspended_reason && (
                  <p className="text-xs text-red-500">Reason: {user.suspended_reason}</p>
                )}
                <div className="flex flex-wrap gap-2">
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void run(
                        user.roles.includes('admin')
                          ? 'Admin role removed.'
                          : 'Admin role granted.',
                        () => adminSetRole(user.id, 'admin', !user.roles.includes('admin')),
                      )
                    }
                    className={btnSecondary}
                  >
                    {user.roles.includes('admin') ? 'Revoke admin' : 'Make admin'}
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void run(
                        user.roles.includes('moderator')
                          ? 'Moderator role removed.'
                          : 'Moderator role granted.',
                        () => adminSetRole(user.id, 'moderator', !user.roles.includes('moderator')),
                      )
                    }
                    className={btnSecondary}
                  >
                    {user.roles.includes('moderator') ? 'Revoke moderator' : 'Make moderator'}
                  </button>
                  <button
                    type="button"
                    disabled={busy || user.id === currentUserId}
                    onClick={() => {
                      setSuspendReason('');
                      setSuspending(user);
                    }}
                    className={user.is_suspended ? btnSecondary : btnDanger}
                  >
                    {user.is_suspended ? 'Reinstate…' : 'Suspend…'}
                  </button>
                </div>
              </li>
            ))}
          </ul>
        </div>
      )}

      {tab === 'actions' && (
        <ul className="space-y-1.5 text-sm">
          {actions.length === 0 && (
            <p className="text-sm text-slate-500">No moderation actions recorded yet.</p>
          )}
          {actions.map((action) => (
            <li
              key={action.id}
              className="rounded-lg border border-slate-200/70 bg-white/70 p-3 dark:border-slate-800/70 dark:bg-slate-900/50"
            >
              <span className="font-medium">{action.action}</span> on {action.target_type}{' '}
              <span className="font-mono text-xs text-slate-500">{action.target_id}</span>
              {action.moderator_username ? ` by @${action.moderator_username}` : ''} ·{' '}
              {formatRelativeTime(action.created_at)}
              {action.reason && <p className="text-xs text-slate-500">Reason: {action.reason}</p>}
            </li>
          ))}
        </ul>
      )}

      {tab === 'audit' && (
        <ul className="space-y-1.5 text-sm">
          {audit.length === 0 && <p className="text-sm text-slate-500">No audit entries yet.</p>}
          {audit.map((entry) => (
            <li
              key={entry.id}
              className="rounded-lg border border-slate-200/70 bg-white/70 p-3 dark:border-slate-800/70 dark:bg-slate-900/50"
            >
              <span className="font-medium">{entry.action}</span> · {entry.entity_type}{' '}
              <span className="font-mono text-xs text-slate-500">{entry.entity_id ?? '—'}</span>
              {entry.actor_username ? ` by @${entry.actor_username}` : ''} ·{' '}
              {formatRelativeTime(entry.created_at)}
            </li>
          ))}
        </ul>
      )}

      {tab === 'verification' && (
        <div className="space-y-2">
          <label className="text-xs">
            <span className="mr-2">Status</span>
            <select
              value={verificationFilter}
              onChange={(event) => setVerificationFilter(event.target.value)}
              className="rounded border border-slate-300 bg-white px-2 py-1 text-xs dark:border-slate-700 dark:bg-slate-900"
            >
              <option value="pending">Pending</option>
              <option value="approved">Approved</option>
              <option value="rejected">Rejected</option>
              <option value="">All</option>
            </select>
          </label>
          <ul className="space-y-1.5 text-sm">
            {verificationRequests.length === 0 && (
              <p className="text-sm text-slate-500">No pending verification requests.</p>
            )}
            {verificationRequests.map((request) => (
              <li
                key={request.id}
                className="space-y-2 rounded-lg border border-slate-200/70 bg-white/70 p-3 dark:border-slate-800/70 dark:bg-slate-900/50"
              >
                <div>
                  <span className="font-medium">{request.target_name ?? request.display_name}</span>{' '}
                  <span className="rounded-full border border-slate-300 px-2 py-0.5 text-[10px] uppercase dark:border-slate-700">
                    {request.target_type}
                  </span>{' '}
                  by @{request.username} · {formatRelativeTime(request.created_at)}
                </div>
                <div className="space-y-1 text-xs text-slate-600 dark:text-slate-300">
                  {request.category && <p>Category: {request.category}</p>}
                  {request.official_name && <p>Official name: {request.official_name}</p>}
                  {request.account_username && <p>Username: @{request.account_username}</p>}
                  {request.identification_info && (
                    <p className="whitespace-pre-wrap">
                      Identification: {request.identification_info}
                    </p>
                  )}
                  {request.reason && (
                    <p className="whitespace-pre-wrap">Reason: {request.reason}</p>
                  )}
                  {Array.isArray(request.evidence) && request.evidence.length > 0 && (
                    <ul className="list-disc pl-4">
                      {request.evidence.map((item, index) => {
                        const url =
                          typeof item === 'string' ? item : ((item as { url?: string })?.url ?? '');
                        return url ? (
                          <li key={`${request.id}-evidence-${index}`}>
                            <a
                              href={url}
                              target="_blank"
                              rel="noreferrer"
                              className="text-electric-blue-600 underline"
                            >
                              {url}
                            </a>
                          </li>
                        ) : null;
                      })}
                    </ul>
                  )}
                  {request.proof_documents && (
                    <p className="whitespace-pre-wrap">Proof: {request.proof_documents}</p>
                  )}
                  {request.reviewed_at && (
                    <p>
                      Reviewed {new Date(request.reviewed_at).toLocaleString()}
                      {request.reviewer_id ? ` by ${request.reviewer_id}` : ''}
                    </p>
                  )}
                </div>
                <div className="flex gap-2">
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void reviewVerification(request, true)}
                    className={btnPrimary}
                  >
                    Approve
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void reviewVerification(request, false)}
                    className={btnDanger}
                  >
                    Reject
                  </button>
                </div>
              </li>
            ))}
          </ul>
        </div>
      )}

      {tab === 'settings' && (
        <div className="space-y-3">
          {SETTING_KEYS.map((setting) => (
            <div
              key={setting.key}
              className="flex flex-wrap items-end gap-2 rounded-xl border border-slate-200/80 bg-white/80 p-3 dark:border-slate-800/80 dark:bg-slate-900/60"
            >
              <label className="min-w-52 flex-1">
                <span className={labelClass}>{setting.label}</span>
                <input
                  value={settings[setting.key] ?? ''}
                  onChange={(event) =>
                    setSettings({ ...settings, [setting.key]: event.target.value })
                  }
                  className={inputClass}
                />
              </label>
              <button
                type="button"
                disabled={busy}
                onClick={() => void submitSetting(setting.key, setting.type)}
                className={btnSecondary}
              >
                Save
              </button>
            </div>
          ))}
          <p className="text-xs text-slate-500 dark:text-slate-400">
            Settings are stored server-side in <code>chatty.platform_settings</code>. Some values
            are descriptive; server validation remains authoritative regardless of these settings.
          </p>
        </div>
      )}

      <Modal open={resolving !== null} title="Resolve report" onClose={() => setResolving(null)}>
        <form onSubmit={(event) => void submitResolution(event)} className="space-y-3">
          <label className="block">
            <span className={labelClass}>Resolution</span>
            <select
              value={resolution}
              onChange={(event) => setResolution(event.target.value as ReportResolution)}
              className={inputClass}
            >
              <option value="content_removed">Content removed (hide target)</option>
              <option value="user_suspended">User suspended</option>
              <option value="resolved_no_action">Resolved — no action</option>
              <option value="dismissed">Dismissed</option>
            </select>
          </label>
          <label className="block">
            <span className={labelClass}>Note / reason (recorded in the moderation log)</span>
            <textarea
              value={resolutionNote}
              onChange={(event) => setResolutionNote(event.target.value)}
              rows={3}
              maxLength={500}
              className={inputClass}
            />
          </label>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setResolving(null)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy} className={btnPrimary}>
              Apply resolution
            </button>
          </div>
        </form>
      </Modal>

      <Modal
        open={suspending !== null}
        title={suspending?.is_suspended ? 'Reinstate account' : 'Suspend account'}
        onClose={() => setSuspending(null)}
      >
        <form onSubmit={(event) => void submitSuspend(event)} className="space-y-3">
          <p className="text-sm text-slate-600 dark:text-slate-300">
            {suspending?.is_suspended
              ? `Reinstate @${suspending.username}?`
              : `Suspend @${suspending?.username}? Suspended accounts cannot sign in to interact and their profile is hidden.`}
          </p>
          <label className="block">
            <span className={labelClass}>Reason</span>
            <textarea
              value={suspendReason}
              onChange={(event) => setSuspendReason(event.target.value)}
              rows={2}
              maxLength={300}
              className={inputClass}
            />
          </label>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setSuspending(null)} className={btnSecondary}>
              Cancel
            </button>
            <button
              type="submit"
              disabled={busy}
              className={suspending?.is_suspended ? btnPrimary : btnDanger}
            >
              Confirm
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
