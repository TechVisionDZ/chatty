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
  { value: 'harassment', label: 'Harassment or Bullying' },
  { value: 'hate', label: 'Hate speech' },
  { value: 'fake_account', label: 'Fake Account' },
  { value: 'impersonation', label: 'Impersonation' },
  { value: 'inappropriate_content', label: 'Inappropriate Content' },
  { value: 'sexual', label: 'Sexual content' },
  { value: 'violence', label: 'Violence or Threats' },
  { value: 'threats', label: 'Threats' },
  { value: 'scam', label: 'Scam or Fraud' },
  { value: 'fraud', label: 'Fraud' },
  { value: 'ip_violation', label: 'Intellectual Property Violation' },
  { value: 'self_harm', label: 'Self-harm' },
  { value: 'misinformation', label: 'Misinformation' },
  { value: 'other', label: 'Other' },
] as const;

export type ReportTargetType =
  | 'post'
  | 'comment'
  | 'user'
  | 'message'
  | 'story'
  | 'community'
  | 'page'
  | 'short'
  | 'marketplace_listing'
  | 'job';
export type ReportStatus =
  'open' | 'pending' | 'under_review' | 'resolved' | 'rejected' | 'dismissed';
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
  readonly status: ReportStatus;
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
  status: ReportStatus | null = 'open',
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

export async function moderateUpdateReportStatus(
  reportId: string,
  status: 'open' | 'pending' | 'under_review' | 'rejected',
): Promise<void> {
  const { error } = await supabase.rpc('moderate_update_report_status', {
    p_report_id: reportId,
    p_status: status,
  });
  throwIfError(error);
}

export async function moderateSetContentHidden(
  targetType:
    | 'post'
    | 'comment'
    | 'story'
    | 'message'
    | 'page'
    | 'community'
    | 'short'
    | 'marketplace_listing'
    | 'job',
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

export interface AdminPlatformOverview {
  readonly users_total: number;
  readonly users_active_7d: number;
  readonly users_suspended: number;
  readonly users_deactivated: number;
  readonly posts_total: number;
  readonly posts_hidden: number;
  readonly comments_total: number;
  readonly pages_total: number;
  readonly groups_total: number;
  readonly communities_total: number;
  readonly stories_active: number;
  readonly shorts_total: number;
  readonly shorts_hidden: number;
  readonly messages_total: number;
  readonly reports_open: number;
  readonly reports_pending: number;
  readonly reports_under_review: number;
  readonly reports_total: number;
  readonly verification_pending: number;
  readonly verification_total: number;
  readonly marketplace_listings_total: number;
  readonly marketplace_listings_active: number;
  readonly jobs_total: number;
  readonly jobs_active: number;
  readonly job_applications_total: number;
  readonly roles: Readonly<Record<string, number>>;
  readonly recent_activity: readonly AuditLogRow[];
  readonly generated_at: string;
}

export async function adminPlatformOverview(): Promise<AdminPlatformOverview> {
  const { data, error } = await supabase.rpc('admin_platform_overview');
  throwIfError(error);
  if (!data || typeof data !== 'object') {
    throw new Error('Platform overview returned no payload.');
  }
  return data as unknown as AdminPlatformOverview;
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

export async function adminIssueWarning(
  userId: string,
  reason: string,
  note: string | null,
): Promise<string> {
  const { data, error } = await supabase.rpc('admin_issue_warning', {
    p_user_id: userId,
    p_reason: reason,
    p_note: note,
  });
  throwIfError(error);
  return data as string;
}

export async function adminListUserWarnings(
  userId: string | null,
): Promise<readonly Record<string, unknown>[]> {
  const { data, error } = await supabase.rpc('admin_list_user_warnings', {
    p_user_id: userId,
  });
  throwIfError(error);
  return (data ?? []) as unknown as Record<string, unknown>[];
}

export async function adminApplyRestriction(
  userId: string,
  types: string[],
  durationHours: number,
  reason: string,
): Promise<string> {
  const { data, error } = await supabase.rpc('admin_apply_restriction', {
    p_user_id: userId,
    p_types: types,
    p_duration_hours: durationHours,
    p_reason: reason,
  });
  throwIfError(error);
  return data as string;
}

export async function adminRevokeRestriction(restrictionId: string): Promise<boolean> {
  const { data, error } = await supabase.rpc('admin_revoke_restriction', {
    p_restriction_id: restrictionId,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function adminListUserRestrictions(
  userId: string | null,
): Promise<readonly Record<string, unknown>[]> {
  const { data, error } = await supabase.rpc('admin_list_user_restrictions', {
    p_user_id: userId,
  });
  throwIfError(error);
  return (data ?? []) as unknown as Record<string, unknown>[];
}

export async function adminBanUser(
  userId: string,
  reason: string,
  note: string | null,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('admin_ban_user', {
    p_user_id: userId,
    p_reason: reason,
    p_note: note,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function adminUnbanUser(userId: string, note: string | null): Promise<boolean> {
  const { data, error } = await supabase.rpc('admin_unban_user', {
    p_user_id: userId,
    p_note: note,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function adminDeleteUser(userId: string, confirmation: string): Promise<boolean> {
  const { data, error } = await supabase.rpc('admin_delete_user', {
    p_user_id: userId,
    p_confirmation: confirmation,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function requestVerificationInfo(
  requestId: string,
  message: string,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('request_verification_info', {
    p_request_id: requestId,
    p_message: message,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function respondVerificationRequest(
  requestId: string,
  response: string,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('respond_verification_request', {
    p_request_id: requestId,
    p_response: response,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function getVerificationRequestEvents(
  requestId: string,
): Promise<readonly Record<string, unknown>[]> {
  const { data, error } = await supabase.rpc('get_verification_request_events', {
    p_request_id: requestId,
  });
  throwIfError(error);
  return (data ?? []) as unknown as Record<string, unknown>[];
}

export async function adminListContent(
  targetType: string | null,
  query: string | null,
  includeHidden = true,
  limit = 100,
): Promise<readonly Record<string, unknown>[]> {
  const { data, error } = await supabase.rpc('admin_list_content', {
    p_target_type: targetType,
    p_query: query,
    p_include_hidden: includeHidden,
    p_limit: limit,
  });
  throwIfError(error);
  return (data ?? []) as unknown as Record<string, unknown>[];
}

export async function adminEditContent(
  targetType: string,
  targetId: string,
  payload: Record<string, unknown>,
  reason: string | null,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('admin_edit_content', {
    p_target_type: targetType,
    p_target_id: targetId,
    p_payload: payload,
    p_reason: reason,
  });
  throwIfError(error);
  return Boolean(data);
}

export async function adminDeleteContent(
  targetType: string,
  targetId: string,
  confirmation: string,
  reason: string | null,
): Promise<boolean> {
  const { data, error } = await supabase.rpc('admin_delete_content', {
    p_target_type: targetType,
    p_target_id: targetId,
    p_confirmation: confirmation,
    p_reason: reason,
  });
  throwIfError(error);
  return Boolean(data);
}
