import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export const REPORT_REASONS = [
  { value: 'spam', label: 'Spam' },
  { value: 'harassment', label: 'Harassment or bullying' },
  { value: 'hate', label: 'Hate speech' },
  { value: 'violence', label: 'Violence or threats' },
  { value: 'sexual', label: 'Sexual content' },
  { value: 'self_harm', label: 'Self-harm' },
  { value: 'misinformation', label: 'Misinformation' },
  { value: 'impersonation', label: 'Impersonation' },
  { value: 'other', label: 'Other' },
] as const;

export type ReportTargetType = 'post' | 'comment' | 'user' | 'message' | 'story' | 'community';
export type ReportReason = (typeof REPORT_REASONS)[number]['value'];

export async function reportContent(
  targetType: ReportTargetType,
  targetId: string,
  reason: ReportReason,
  details: string | null,
): Promise<string> {
  const { data, error } = await supabase.rpc('report_content', {
    p_target_type: targetType,
    p_target_id: targetId,
    p_reason: reason,
    p_details: details?.trim() || null,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('The report could not be filed.');
  }
  return data;
}

export interface ModerationReport {
  readonly id: string;
  readonly reporter_id: string;
  readonly reporter_username: string;
  readonly target_type: ReportTargetType;
  readonly target_id: string;
  readonly reason: string;
  readonly details: string | null;
  readonly status: 'open' | 'resolved' | 'dismissed';
  readonly resolution: string | null;
  readonly created_at: string;
  readonly resolved_at: string | null;
  readonly target_author_id: string | null;
  readonly target_author_username: string | null;
  readonly target_preview: string | null;
}

export type ReportResolution =
  'dismissed' | 'resolved_no_action' | 'content_removed' | 'user_suspended';

export async function listModerationReports(
  status: 'open' | 'resolved' | 'dismissed' | null = 'open',
  limit = 100,
): Promise<ModerationReport[]> {
  const { data, error } = await supabase.rpc('list_moderation_reports', {
    p_status: status,
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as ModerationReport[];
}

export async function resolveReport(
  reportId: string,
  resolution: ReportResolution,
  note: string | null,
): Promise<void> {
  const { error } = await supabase.rpc('moderate_resolve_report', {
    p_report_id: reportId,
    p_resolution: resolution,
    p_note: note?.trim() || null,
  });
  throwIfError(error);
}

export async function moderateSetContentHidden(
  targetType: 'post' | 'comment' | 'story' | 'message',
  targetId: string,
  hidden: boolean,
  reason: string | null,
): Promise<void> {
  const { error } = await supabase.rpc('moderate_set_content_hidden', {
    p_target_type: targetType,
    p_target_id: targetId,
    p_hidden: hidden,
    p_reason: reason?.trim() || null,
  });
  throwIfError(error);
}

export async function moderateSetUserSuspension(
  userId: string,
  suspended: boolean,
  reason: string | null,
): Promise<void> {
  const { error } = await supabase.rpc('moderate_set_user_suspension', {
    p_user_id: userId,
    p_suspended: suspended,
    p_reason: reason?.trim() || null,
  });
  throwIfError(error);
}

export interface AdminDashboardStats {
  readonly users_total: number;
  readonly users_active_7d: number;
  readonly users_suspended: number;
  readonly users_deactivated: number;
  readonly posts_total: number;
  readonly posts_hidden: number;
  readonly comments_total: number;
  readonly communities_total: number;
  readonly stories_active: number;
  readonly messages_total: number;
  readonly reports_open: number;
  readonly reports_total: number;
  readonly roles: Readonly<Record<string, number>>;
  readonly generated_at: string;
}

export async function adminDashboardStats(): Promise<AdminDashboardStats> {
  const { data, error } = await supabase.rpc('admin_dashboard_stats');
  throwIfError(error);
  if (!data || typeof data !== 'object') {
    throw new Error('Dashboard stats returned no payload.');
  }
  return data as unknown as AdminDashboardStats;
}

export interface AdminUserRow {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly email: string | null;
  readonly avatar_url: string | null;
  readonly is_private: boolean;
  readonly is_suspended: boolean;
  readonly suspended_reason: string | null;
  readonly deactivated_at: string | null;
  readonly verified: boolean;
  readonly followers_count: number;
  readonly created_at: string;
  readonly last_active_at: string | null;
  readonly roles: readonly string[];
}

export async function adminListUsers(query: string, limit = 50): Promise<AdminUserRow[]> {
  const { data, error } = await supabase.rpc('admin_list_users', {
    p_query: query.trim() || null,
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as AdminUserRow[];
}

export async function adminSetRole(
  userId: string,
  role: 'admin' | 'moderator',
  grant: boolean,
): Promise<void> {
  const { error } = await supabase.rpc('admin_set_role', {
    p_user_id: userId,
    p_role: role,
    p_grant: grant,
  });
  throwIfError(error);
}

export async function adminSetSetting(key: string, value: unknown): Promise<void> {
  const { error } = await supabase.rpc('admin_set_setting', {
    p_key: key,
    p_value: value,
  });
  throwIfError(error);
}

export interface AuditLogRow {
  readonly id: string;
  readonly actor_id: string | null;
  readonly actor_username: string | null;
  readonly action: string;
  readonly entity_type: string;
  readonly entity_id: string | null;
  readonly metadata: Record<string, unknown>;
  readonly created_at: string;
}

export async function adminListAuditLogs(limit = 100): Promise<AuditLogRow[]> {
  const { data, error } = await supabase.rpc('admin_list_audit_logs', { p_limit: limit });
  throwIfError(error);
  return (data ?? []) as unknown as AuditLogRow[];
}

export interface ModerationActionRow {
  readonly id: string;
  readonly moderator_id: string | null;
  readonly moderator_username: string | null;
  readonly action: string;
  readonly target_type: string;
  readonly target_id: string | null;
  readonly reason: string | null;
  readonly metadata: Record<string, unknown>;
  readonly created_at: string;
}

export async function adminListModerationActions(limit = 100): Promise<ModerationActionRow[]> {
  const { data, error } = await supabase.rpc('admin_list_moderation_actions', {
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as ModerationActionRow[];
}
