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
  readonly email_notifications: boolean;
  readonly push_notifications: boolean;
  readonly in_app_notifications: boolean;
  readonly allow_mentions: 'everyone' | 'followers' | 'nobody';
  readonly allow_messages: 'everyone' | 'followers' | 'nobody';
  readonly show_activity_status: boolean;
  readonly cookie_analytics: boolean;
  readonly updated_at: string;
}

export const DEFAULT_PREFERENCES = (userId: string): UserPreferences => ({
  user_id: userId,
  theme: 'system',
  email_notifications: true,
  push_notifications: false,
  in_app_notifications: true,
  allow_mentions: 'everyone',
  allow_messages: 'everyone',
  show_activity_status: false,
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
    | 'email_notifications'
    | 'push_notifications'
    | 'in_app_notifications'
    | 'allow_mentions'
    | 'allow_messages'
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
        email_notifications: base.email_notifications,
        push_notifications: base.push_notifications,
        in_app_notifications: base.in_app_notifications,
        allow_mentions: base.allow_mentions,
        allow_messages: base.allow_messages,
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

export async function touchActivity(): Promise<void> {
  const { error } = await supabase.rpc('touch_activity');
  throwIfError(error);
}

export async function exportMyData(): Promise<Record<string, unknown>> {
  const { data, error } = await supabase.rpc('export_my_data');
  throwIfError(error);
  if (!data || typeof data !== 'object') {
    throw new Error('Data export returned no payload.');
  }
  return data as Record<string, unknown>;
}

export async function deactivateMyAccount(): Promise<void> {
  const { error } = await supabase.rpc('deactivate_my_account');
  throwIfError(error);
}

export async function reactivateMyAccount(): Promise<void> {
  const { error } = await supabase.rpc('reactivate_my_account');
  throwIfError(error);
}

export async function deleteMyAccount(): Promise<void> {
  const { error } = await supabase.rpc('delete_my_account');
  throwIfError(error);
}
