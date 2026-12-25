import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export type NotificationGroup =
  'follows' | 'likes' | 'comments' | 'mentions' | 'reposts' | 'messages' | 'communities' | 'system';

export const NOTIFICATION_GROUPS: readonly {
  readonly key: NotificationGroup;
  readonly label: string;
  readonly description: string;
}[] = [
  { key: 'follows', label: 'Follows', description: 'New followers and follow requests' },
  { key: 'likes', label: 'Likes', description: 'Likes on your posts' },
  { key: 'comments', label: 'Comments', description: 'Comments and replies' },
  { key: 'mentions', label: 'Mentions', description: 'When someone mentions you' },
  { key: 'reposts', label: 'Reposts & quotes', description: 'Reposts and quote posts' },
  { key: 'messages', label: 'Messages', description: 'New direct and group messages' },
  { key: 'communities', label: 'Communities', description: 'Invitations and membership updates' },
  { key: 'system', label: 'System & moderation', description: 'Account and moderation notices' },
];

export interface NotificationItem {
  readonly id: string;
  readonly user_id: string;
  readonly actor_id: string | null;
  readonly type: string;
  readonly group_type: NotificationGroup;
  readonly entity_type: string | null;
  readonly entity_id: string | null;
  readonly data: Record<string, unknown>;
  readonly is_read: boolean;
  readonly created_at: string;
  readonly actor: {
    readonly id: string;
    readonly username: string;
    readonly display_name: string;
    readonly avatar_url: string | null;
  } | null;
}

interface NotificationRow {
  readonly id: string;
  readonly user_id: string;
  readonly actor_id: string | null;
  readonly type: string;
  readonly group_type: NotificationGroup;
  readonly entity_type: string | null;
  readonly entity_id: string | null;
  readonly data: Record<string, unknown>;
  readonly is_read: boolean;
  readonly created_at: string;
}

export async function listNotifications(userId: string, limit = 60): Promise<NotificationItem[]> {
  const { data, error } = await supabase
    .from('notifications')
    .select('*')
    .eq('user_id', userId)
    .order('created_at', { ascending: false })
    .limit(limit);
  throwIfError(error);
  const rows = (data ?? []) as unknown as NotificationRow[];
  const actorIds = [
    ...new Set(rows.map((row) => row.actor_id).filter((id): id is string => Boolean(id))),
  ];
  const actors = new Map<
    string,
    { id: string; username: string; display_name: string; avatar_url: string | null }
  >();
  if (actorIds.length > 0) {
    const actorResult = await supabase
      .from('profiles')
      .select('id, username, display_name, avatar_url')
      .in('id', actorIds);
    throwIfError(actorResult.error);
    for (const actor of (actorResult.data ?? []) as unknown as {
      id: string;
      username: string;
      display_name: string;
      avatar_url: string | null;
    }[]) {
      actors.set(actor.id, actor);
    }
  }
  return rows.map((row) => ({
    ...row,
    actor: row.actor_id ? (actors.get(row.actor_id) ?? null) : null,
  }));
}

export async function markNotificationRead(notificationId: string): Promise<void> {
  const { error } = await supabase
    .from('notifications')
    .update({ is_read: true })
    .eq('id', notificationId);
  throwIfError(error);
}

export async function markAllNotificationsRead(): Promise<number> {
  const { data, error } = await supabase.rpc('mark_all_notifications_read');
  throwIfError(error);
  return typeof data === 'number' ? data : 0;
}

export async function deleteNotification(notificationId: string): Promise<void> {
  const { error } = await supabase.from('notifications').delete().eq('id', notificationId);
  throwIfError(error);
}

export async function fetchNotificationPreferences(
  userId: string,
): Promise<Record<NotificationGroup, boolean>> {
  const { data, error } = await supabase
    .from('notification_preferences')
    .select('group_type, enabled')
    .eq('user_id', userId);
  throwIfError(error);
  const result: Record<NotificationGroup, boolean> = {
    follows: true,
    likes: true,
    comments: true,
    mentions: true,
    reposts: true,
    messages: true,
    communities: true,
    system: true,
  };
  for (const row of (data ?? []) as unknown as {
    group_type: NotificationGroup;
    enabled: boolean;
  }[]) {
    result[row.group_type] = row.enabled;
  }
  return result;
}

export async function setNotificationPreference(
  userId: string,
  group: NotificationGroup,
  enabled: boolean,
): Promise<void> {
  const { error } = await supabase
    .from('notification_preferences')
    .upsert({ user_id: userId, group_type: group, enabled }, { onConflict: 'user_id,group_type' });
  throwIfError(error);
}
