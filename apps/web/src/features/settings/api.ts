import { APP_INFO } from '@/lib/appInfo';
import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export interface UserPreferences {
  readonly user_id: string;
  readonly theme: 'system' | 'light' | 'dark';
  readonly language?: 'ar' | 'fr' | 'en' | 'ru';
  readonly email_notifications: boolean;
  readonly push_notifications: boolean;
  readonly in_app_notifications: boolean;
  readonly allow_mentions: 'everyone' | 'followers' | 'nobody';
  readonly allow_messages: 'everyone' | 'followers' | 'friends' | 'nobody';
  readonly presence_visibility?: 'everyone' | 'followers' | 'friends' | 'nobody';
  readonly last_seen_visibility?: 'everyone' | 'followers' | 'friends' | 'nobody';
  readonly show_activity_status: boolean;
  readonly cookie_analytics: boolean;
  readonly updated_at: string;
}

export const DEFAULT_PREFERENCES = (userId: string): UserPreferences => ({
  user_id: userId,
  theme: 'system',
  language: 'en',
  email_notifications: true,
  push_notifications: false,
  in_app_notifications: true,
  allow_mentions: 'everyone',
  allow_messages: 'everyone',
  presence_visibility: 'everyone',
  last_seen_visibility: 'everyone',
  show_activity_status: true,
  cookie_analytics: false,
  updated_at: new Date(0).toISOString(),
});

export async function fetchPreferences(userId: string): Promise<UserPreferences> {
  const { data, error } = await supabase
    .from('user_preferences')
    .select('*')
    .eq('user_id', userId)
    .maybeSingle();
  throwIfError(error);
  if (!data) {
    return DEFAULT_PREFERENCES(userId);
  }
  return data as unknown as UserPreferences;
}

export type PreferencesPatch = Partial<
  Pick<
    UserPreferences,
    | 'theme'
    | 'language'
    | 'email_notifications'
    | 'push_notifications'
    | 'in_app_notifications'
    | 'allow_mentions'
    | 'allow_messages'
    | 'presence_visibility'
    | 'last_seen_visibility'
    | 'show_activity_status'
    | 'cookie_analytics'
  >
>;

export async function savePreferences(
  userId: string,
  patch: PreferencesPatch,
  current?: UserPreferences,
): Promise<UserPreferences> {
  const base = current ?? (await fetchPreferences(userId));
  const { data, error } = await supabase
    .from('user_preferences')
    .upsert(
      {
        user_id: userId,
        theme: base.theme,
        language: base.language ?? 'en',
        email_notifications: base.email_notifications,
        push_notifications: base.push_notifications,
        in_app_notifications: base.in_app_notifications,
        allow_mentions: base.allow_mentions,
        allow_messages: base.allow_messages,
        presence_visibility: base.presence_visibility ?? 'everyone',
        last_seen_visibility: base.last_seen_visibility ?? 'everyone',
        show_activity_status: base.show_activity_status,
        cookie_analytics: base.cookie_analytics,
        ...patch,
      },
      { onConflict: 'user_id' },
    )
    .select('*')
    .single();
  throwIfError(error);
  if (!data) {
    throw new Error('Preferences were not saved.');
  }
  return data as unknown as UserPreferences;
}

export type NotificationGroup =
  | 'follows'
  | 'likes'
  | 'comments'
  | 'mentions'
  | 'reposts'
  | 'messages'
  | 'communities'
  | 'system'
  | 'friends'
  | 'jobs'
  | 'moderation';

export const NOTIFICATION_GROUPS: readonly {
  readonly key: NotificationGroup;
  readonly label: string;
  readonly description: string;
}[] = [
  { key: 'messages', label: 'Messages', description: 'New direct and group messages' },
  { key: 'likes', label: 'Likes and reactions', description: 'Likes and reactions on your posts' },
  { key: 'comments', label: 'Comments and replies', description: 'Comments and replies to you' },
  { key: 'follows', label: 'Followers', description: 'New followers and follow requests' },
  {
    key: 'communities',
    label: 'Pages and Groups',
    description: 'Invitations, requests and group activity',
  },
  { key: 'mentions', label: 'Mentions', description: 'When someone mentions you' },
  { key: 'reposts', label: 'Reposts and quotes', description: 'Reposts and quote posts' },
  { key: 'system', label: 'System and moderation', description: 'Account and moderation notices' },
  { key: 'friends', label: 'Friends', description: 'Friend requests and acceptances' },
  { key: 'jobs', label: 'Jobs', description: 'Job applications and status updates' },
  {
    key: 'moderation',
    label: 'Moderation alerts',
    description: 'Report and moderation notifications',
  },
];

export async function fetchNotificationPreferences(
  userId: string,
): Promise<Record<NotificationGroup, boolean>> {
  const defaults = Object.fromEntries(
    NOTIFICATION_GROUPS.map((group) => [group.key, true]),
  ) as Record<NotificationGroup, boolean>;
  const { data, error } = await supabase
    .from('notification_preferences')
    .select('group_type, enabled')
    .eq('user_id', userId);
  throwIfError(error);
  for (const row of (data ?? []) as unknown as {
    group_type: NotificationGroup;
    enabled: boolean;
  }[]) {
    if (row.group_type in defaults) {
      defaults[row.group_type] = Boolean(row.enabled);
    }
  }
  return defaults;
}

export async function saveNotificationPreference(
  userId: string,
  group: NotificationGroup,
  enabled: boolean,
): Promise<void> {
  const { error } = await supabase
    .from('notification_preferences')
    .upsert({ user_id: userId, group_type: group, enabled }, { onConflict: 'user_id,group_type' });
  throwIfError(error);
}

export async function touchActivity(): Promise<void> {
  const { error } = await supabase.rpc('touch_activity');
  throwIfError(error);
}

export async function deactivateMyAccount(): Promise<void> {
  const { error } = await supabase.rpc('deactivate_my_account');
  throwIfError(error);
}

export async function deleteMyAccount(): Promise<void> {
  const { error } = await supabase.rpc('delete_my_account');
  throwIfError(error);
}

export interface UserPresenceStatus {
  readonly user_id: string;
  readonly online: boolean;
  readonly last_seen_at: string | null;
  readonly online_visible: boolean;
  readonly last_seen_visible: boolean;
}

export async function presenceHeartbeat(
  sessionId: string,
  platform = 'web',
  authSessionId: string | null = null,
): Promise<void> {
  const { error } = await supabase.rpc('presence_heartbeat', {
    p_session_id: sessionId,
    p_platform: platform,
    p_auth_session_id: authSessionId,
  });
  throwIfError(error);
}

/** Reads the Supabase Auth `session_id` claim from an access token (JWT). */
export function decodeAuthSessionId(accessToken: string | null | undefined): string | null {
  if (!accessToken) {
    return null;
  }
  try {
    const payload = accessToken.split('.')[1];
    if (!payload) {
      return null;
    }
    const normalized = payload.replace(/-/g, '+').replace(/_/g, '/');
    const padded = normalized.padEnd(Math.ceil(normalized.length / 4) * 4, '=');
    const decoded = JSON.parse(atob(padded)) as { session_id?: unknown };
    return typeof decoded.session_id === 'string' && decoded.session_id.length > 0
      ? decoded.session_id
      : null;
  } catch {
    return null;
  }
}

export interface ActiveSession {
  readonly session_id: string;
  readonly auth_session_id: string | null;
  readonly platform: string;
  readonly created_at: string;
  readonly last_seen_at: string;
  readonly is_current?: boolean;
}

export async function fetchMySessions(): Promise<ActiveSession[]> {
  const { data, error } = await supabase.rpc('list_my_sessions');
  throwIfError(error);
  return (data ?? []) as unknown as ActiveSession[];
}

/** Revokes one other Supabase Auth session (server-side token revocation). */
export async function revokeMySession(
  authSessionId: string,
  currentAuthSessionId: string | null,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('revoke_my_session', {
    p_auth_session_id: authSessionId,
    p_current_auth_session_id: currentAuthSessionId,
  });
  throwIfError(error);
  return Boolean(data);
}

/** Ends session revocation for all other devices using Supabase Auth scope. */
export async function signOutOtherDevices(): Promise<void> {
  const { error } = await supabase.auth.signOut({ scope: 'others' });
  throwIfError(error);
}

/** Ends every Supabase Auth session for this account, including the current one. */
export async function signOutAllDevices(): Promise<void> {
  const { error } = await supabase.auth.signOut({ scope: 'global' });
  throwIfError(error);
}

export async function clearOtherPresenceSessions(
  currentAuthSessionId: string | null,
): Promise<number> {
  const { data, error } = await supabase.rpc('clear_other_presence_sessions', {
    p_current_auth_session_id: currentAuthSessionId,
  });
  throwIfError(error);
  return typeof data === 'number' ? data : 0;
}

export async function changePassword(newPassword: string): Promise<void> {
  const { error } = await supabase.auth.updateUser({ password: newPassword });
  throwIfError(error);
}

export async function presenceEnd(sessionId: string): Promise<void> {
  const { error } = await supabase.rpc('presence_end', { p_session_id: sessionId });
  throwIfError(error);
}

export async function getUserPresenceStatus(userId: string): Promise<UserPresenceStatus> {
  const { data, error } = await supabase.rpc('get_user_presence_status', { p_user_id: userId });
  throwIfError(error);
  return data as unknown as UserPresenceStatus;
}

export type ReportCategory = 'bug' | 'account' | 'security' | 'abuse' | 'feature' | 'other';

export interface SubmitReportInput {
  readonly category: ReportCategory;
  readonly subject: string;
  readonly description: string;
  readonly screenshotUrl?: string | null;
}

export interface ReportSubmissionResult {
  readonly id: string;
  readonly status: string;
  readonly recipient: string;
  readonly created_at: string;
}

export async function submitUserReport(input: SubmitReportInput): Promise<ReportSubmissionResult> {
  const { data, error } = await supabase.rpc('submit_user_report', {
    p_category: input.category,
    p_subject: input.subject.trim(),
    p_description: input.description.trim(),
    p_platform: 'web',
    p_app_version: APP_INFO.version,
    p_screenshot_url: input.screenshotUrl ?? null,
  });
  throwIfError(error);
  return data as unknown as ReportSubmissionResult;
}

export async function uploadReportScreenshot(userId: string, file: File): Promise<string> {
  if (file.size > 5 * 1024 * 1024) {
    throw new Error('Screenshot file size must not exceed 5 MB.');
  }
  const allowed = ['image/jpeg', 'image/jpg', 'image/png', 'image/webp'];
  if (!allowed.includes(file.type)) {
    throw new Error('Screenshot must be a JPEG, PNG or WebP image.');
  }
  const extension = file.name.split('.').pop() ?? 'png';
  const filePath = `${userId}/${Date.now()}_${Math.random().toString(36).slice(2)}.${extension}`;
  const { error } = await supabase.storage.from('report-attachments').upload(filePath, file, {
    cacheControl: '3600',
    upsert: false,
  });
  throwIfError(error);
  const { data } = supabase.storage.from('report-attachments').getPublicUrl(filePath);
  return data.publicUrl;
}
