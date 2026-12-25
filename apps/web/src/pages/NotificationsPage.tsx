import { useCallback, useState } from 'react';

import { alertClass, btnPrimary, btnSecondary } from '@/components/ui/styles';
import {
  NOTIFICATION_GROUPS,
  deleteNotification,
  fetchNotificationPreferences,
  listNotifications,
  markAllNotificationsRead,
  markNotificationRead,
  setNotificationPreference,
  type NotificationGroup,
  type NotificationItem,
} from '@/features/notifications/api';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface NotificationsPageProps {
  readonly currentUserId: string;
}

function describe(notification: NotificationItem): string {
  const actor = notification.actor ? `@${notification.actor.username}` : 'Someone';
  switch (notification.type) {
    case 'follow':
      return `${actor} started following you`;
    case 'follow_request':
      return `${actor} requested to follow you`;
    case 'follow_accepted':
      return `${actor} accepted your follow request`;
    case 'like':
      return `${actor} liked your post`;
    case 'comment':
      return `${actor} commented on your post`;
    case 'reply':
      return `${actor} replied to your comment`;
    case 'mention':
      return `${actor} mentioned you`;
    case 'repost':
      return `${actor} reposted your post`;
    case 'quote':
      return `${actor} quoted your post`;
    case 'message':
      return `${actor} sent you a message`;
    case 'community_invitation':
      return `${actor} invited you to a community`;
    case 'community_join_request':
      return `${actor} requested to join your community`;
    case 'community_approved':
      return 'Your community join request was approved';
    case 'community_role':
      return 'Your community role was updated';
    case 'system':
      return 'Chatty system notice';
    case 'moderation':
      return 'Moderation notice';
    default:
      return 'New notification';
  }
}

function targetFor(notification: NotificationItem): string | null {
  const data = notification.data;
  const postId = typeof data.post_id === 'string' ? data.post_id : null;
  if (postId) {
    return `post/${postId}`;
  }
  if (notification.type === 'message') {
    return 'messages';
  }
  switch (notification.entity_type) {
    case 'user':
      return notification.entity_id
        ? `u/${notification.entity_id}`
        : notification.actor_id
          ? `u/${notification.actor_id}`
          : null;
    case 'community':
      return notification.entity_id ? `c/${notification.entity_id}` : 'communities';
    case 'conversation':
      return notification.entity_id ? `messages/${notification.entity_id}` : 'messages';
    case 'post':
      return notification.entity_id ? `post/${notification.entity_id}` : null;
    default:
      return null;
  }
}

export function NotificationsPage({ currentUserId }: NotificationsPageProps) {
  const [items, setItems] = useState<readonly NotificationItem[]>([]);
  const [groups, setGroups] = useState<Readonly<Record<NotificationGroup, boolean>> | null>(null);
  const [tab, setTab] = useState<'all' | 'unread'>('all');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      setItems(await listNotifications(currentUserId, 80));
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(async () => {
    await load();
    const nextPrefs = await fetchNotificationPreferences(currentUserId).catch(() => null);
    if (nextPrefs) {
      setGroups(nextPrefs);
    }
  }, [load, currentUserId]);

  const open = async (notification: NotificationItem) => {
    try {
      if (!notification.is_read) {
        await markNotificationRead(notification.id);
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
    const target = targetFor(notification);
    if (target) {
      navigate(target);
    } else {
      await load();
    }
  };

  const markAll = async () => {
    setBusy(true);
    setError(null);
    try {
      await markAllNotificationsRead();
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const toggleGroup = async (group: NotificationGroup, enabled: boolean) => {
    if (!groups) {
      return;
    }
    setGroups({ ...groups, [group]: enabled });
    try {
      await setNotificationPreference(currentUserId, group, enabled);
    } catch (cause: unknown) {
      setGroups({ ...groups, [group]: !enabled });
      setError(errorMessage(cause));
    }
  };

  const visible = tab === 'unread' ? items.filter((item) => !item.is_read) : items;
  const unread = items.filter((item) => !item.is_read).length;

  return (
    <div className="mx-auto max-w-3xl space-y-5">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Notifications</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            In-app notifications are generated by database triggers. Push and email delivery are not
            configured on this project yet — email and push toggles below only store your
            preference.
          </p>
        </div>
        <button
          type="button"
          onClick={() => void markAll()}
          disabled={busy || unread === 0}
          className={btnSecondary}
        >
          Mark all read
        </button>
      </header>

      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}

      <div
        role="tablist"
        aria-label="Notification filter"
        className="flex gap-1 border-b border-slate-200 dark:border-slate-800"
      >
        {(['all', 'unread'] as const).map((value) => (
          <button
            key={value}
            type="button"
            role="tab"
            aria-selected={tab === value}
            onClick={() => setTab(value)}
            className={
              tab === value
                ? 'border-b-2 border-electric-blue-500 px-4 py-2 text-sm font-semibold text-electric-blue-600 capitalize dark:text-ice-cyan-400'
                : 'border-b-2 border-transparent px-4 py-2 text-sm text-slate-500 capitalize hover:text-slate-800 dark:text-slate-400'
            }
          >
            {value} {value === 'unread' && unread > 0 ? `(${unread})` : ''}
          </button>
        ))}
      </div>

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading notifications…
        </p>
      ) : visible.length === 0 ? (
        <p className="rounded-xl border border-dashed border-slate-300 p-6 text-center text-sm text-slate-500 dark:border-slate-700 dark:text-slate-400">
          {tab === 'unread' ? 'You are all caught up.' : 'No notifications yet.'}
        </p>
      ) : (
        <ul className="space-y-2">
          {visible.map((notification) => (
            <li key={notification.id}>
              <div
                className={
                  notification.is_read
                    ? 'flex items-center gap-3 rounded-xl border border-slate-200/70 bg-white/60 p-3 dark:border-slate-800/70 dark:bg-slate-900/40'
                    : 'flex items-center gap-3 rounded-xl border border-electric-blue-500/40 bg-electric-blue-500/5 p-3'
                }
              >
                <button
                  type="button"
                  onClick={() => void open(notification)}
                  className="flex min-w-0 flex-1 items-start gap-3 text-left"
                >
                  {notification.actor?.avatar_url ? (
                    <img
                      src={notification.actor.avatar_url}
                      alt=""
                      className="h-9 w-9 rounded-full object-cover"
                    />
                  ) : (
                    <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-gradient-to-tr from-electric-blue-500 to-ice-cyan-500 text-xs font-bold text-white">
                      {(notification.actor?.display_name ?? 'C').charAt(0).toUpperCase()}
                    </span>
                  )}
                  <span className="min-w-0">
                    <span className="block text-sm text-slate-800 dark:text-slate-100">
                      {describe(notification)}
                    </span>
                    <span className="block text-xs text-slate-500 dark:text-slate-400">
                      {formatRelativeTime(notification.created_at)}
                      {!notification.is_read ? ' · Unread' : ''}
                    </span>
                  </span>
                </button>
                <button
                  type="button"
                  aria-label="Delete notification"
                  onClick={() =>
                    void deleteNotification(notification.id)
                      .then(load)
                      .catch((cause: unknown) => setError(errorMessage(cause)))
                  }
                  className="rounded-lg px-2 py-1 text-xs text-slate-400 hover:bg-red-500/10 hover:text-red-500"
                >
                  ✕
                </button>
              </div>
            </li>
          ))}
        </ul>
      )}

      <section
        aria-labelledby="prefs-heading"
        className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/70 p-4 dark:border-slate-800/80 dark:bg-slate-900/50"
      >
        <h2 id="prefs-heading" className="text-base font-semibold">
          Notification preferences
        </h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Choose which notification groups are generated for you. All toggles are enforced
          server-side by the notification pipeline.
        </p>
        {!groups ? (
          <p className="text-sm text-slate-500">Loading preferences…</p>
        ) : (
          <ul className="divide-y divide-slate-200/70 dark:divide-slate-800/70">
            {NOTIFICATION_GROUPS.map((group) => (
              <li key={group.key} className="flex items-center justify-between gap-3 py-2.5">
                <span>
                  <span className="block text-sm font-medium">{group.label}</span>
                  <span className="block text-xs text-slate-500 dark:text-slate-400">
                    {group.description}
                  </span>
                </span>
                <label className="inline-flex cursor-pointer items-center gap-2 text-xs text-slate-500">
                  <span>{groups[group.key] ? 'On' : 'Off'}</span>
                  <input
                    type="checkbox"
                    className="sr-only"
                    checked={groups[group.key]}
                    onChange={(event) => void toggleGroup(group.key, event.target.checked)}
                    aria-label={`${group.label} notifications`}
                  />
                  <span
                    aria-hidden="true"
                    className={
                      groups[group.key]
                        ? 'relative h-5 w-9 rounded-full bg-electric-blue-600 transition-colors after:absolute after:top-0.5 after:left-0.5 after:h-4 after:w-4 after:translate-x-4 after:rounded-full after:bg-white after:transition-transform'
                        : 'relative h-5 w-9 rounded-full bg-slate-300 transition-colors after:absolute after:top-0.5 after:left-0.5 after:h-4 after:w-4 after:rounded-full after:bg-white after:transition-transform dark:bg-slate-700'
                    }
                  />
                </label>
              </li>
            ))}
          </ul>
        )}
      </section>

      <div>
        <button type="button" onClick={() => navigate('feed')} className={btnPrimary}>
          Back to feed
        </button>
      </div>
    </div>
  );
}
