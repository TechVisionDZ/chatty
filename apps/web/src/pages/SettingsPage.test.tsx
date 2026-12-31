import { render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';

vi.mock('@/features/profile/api', () => ({
  fetchBlockedUsers: vi.fn(async () => []),
  fetchMutedUsers: vi.fn(async () => []),
  fetchMyProfile: vi.fn(async () => ({ deactivated_at: null })),
  unblockUser: vi.fn(),
  unmuteUser: vi.fn(),
}));

vi.mock('@/features/settings/api', () => {
  const groups = [{ key: 'comments', label: 'Comments', description: 'Comments' }];
  return {
    NOTIFICATION_GROUPS: groups,
    DEFAULT_PREFERENCES: () => ({
      theme: 'system',
      in_app_notifications: true,
      email_notifications: false,
      push_notifications: false,
      show_activity_status: true,
      cookie_analytics: false,
      allow_mentions: 'everyone',
      allow_messages: 'everyone',
    }),
    fetchPreferences: vi.fn(async () => ({
      theme: 'system',
      in_app_notifications: true,
      email_notifications: false,
      push_notifications: false,
      show_activity_status: true,
      cookie_analytics: false,
      allow_mentions: 'everyone',
      allow_messages: 'everyone',
    })),
    fetchNotificationPreferences: vi.fn(async () => ({ comments: true })),
    savePreferences: vi.fn(),
    saveNotificationPreference: vi.fn(),
    deactivateMyAccount: vi.fn(),
    deleteMyAccount: vi.fn(),
    exportMyData: vi.fn(),
    reactivateMyAccount: vi.fn(),
  };
});

vi.mock('@/lib/supabase', () => ({ supabase: { auth: { signOut: vi.fn() } } }));

import { SettingsPage } from './SettingsPage';

describe('SettingsPage About Chatty', () => {
  it('shows the logo, version, description and developer without owner or licences', async () => {
    render(<SettingsPage currentUserId="user-1" email="user@example.com" />);

    expect(await screen.findByRole('heading', { name: 'About Chatty' })).toBeInTheDocument();
    expect(screen.getByText(/Version 0\.1\.0/)).toBeInTheDocument();
    expect(
      screen.getByText(/Chatty is a modern social network for sharing posts, stories, pages/),
    ).toBeInTheDocument();
    expect(screen.getByText('TECH VISION DZ')).toBeInTheDocument();
    expect(screen.queryByText(/Owner/i)).not.toBeInTheDocument();
    expect(screen.queryByText(/Younes Meliani/i)).not.toBeInTheDocument();
    expect(screen.queryByText(/licences/i)).not.toBeInTheDocument();
  });
});
