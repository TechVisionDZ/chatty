import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  listNotificationsMock,
  fetchPreferencesMock,
  setPreferenceMock,
  markReadMock,
  markAllMock,
  deleteMock,
} = vi.hoisted(() => ({
  listNotificationsMock: vi.fn(),
  fetchPreferencesMock: vi.fn(),
  setPreferenceMock: vi.fn(),
  markReadMock: vi.fn(),
  markAllMock: vi.fn(),
  deleteMock: vi.fn(),
}));

vi.mock('@/features/notifications/api', () => ({
  NOTIFICATION_GROUPS: [
    { key: 'likes', label: 'Likes', description: 'Likes on your posts' },
    { key: 'follows', label: 'Follows', description: 'New followers' },
  ],
  listNotifications: listNotificationsMock,
  fetchNotificationPreferences: fetchPreferencesMock,
  setNotificationPreference: setPreferenceMock,
  markNotificationRead: markReadMock,
  markAllNotificationsRead: markAllMock,
  deleteNotification: deleteMock,
}));

import { NotificationsPage } from './NotificationsPage';

const ITEM = {
  id: 'n-1',
  user_id: 'user-1',
  actor_id: 'user-2',
  type: 'like',
  group_type: 'likes' as const,
  entity_type: 'post',
  entity_id: 'post-9',
  data: { post_id: 'post-9' },
  is_read: false,
  created_at: new Date().toISOString(),
  actor: {
    id: 'user-2',
    username: 'bob',
    display_name: 'Bob',
    avatar_url: null,
  },
};

beforeEach(() => {
  listNotificationsMock.mockReset().mockResolvedValue([ITEM]);
  fetchPreferencesMock.mockReset().mockResolvedValue({ likes: true, follows: true });
  setPreferenceMock.mockReset().mockResolvedValue(undefined);
  markReadMock.mockReset().mockResolvedValue(undefined);
  markAllMock.mockReset().mockResolvedValue(1);
  deleteMock.mockReset().mockResolvedValue(undefined);
  window.location.hash = '#/notifications';
});

describe('NotificationsPage', () => {
  it('renders notifications with a human-readable description', async () => {
    render(<NotificationsPage currentUserId="user-1" />);

    expect(await screen.findByText('@bob liked your post')).toBeInTheDocument();
    expect(screen.getByText(/Unread/)).toBeInTheDocument();
  });

  it('stores a notification preference when a toggle changes', async () => {
    render(<NotificationsPage currentUserId="user-1" />);

    const toggle = await screen.findByRole('checkbox', { name: 'Likes notifications' });
    expect(toggle).toBeChecked();
    fireEvent.click(toggle);

    expect(setPreferenceMock).toHaveBeenCalledWith('user-1', 'likes', false);
  });

  it('marks a notification read and navigates to the related post', async () => {
    render(<NotificationsPage currentUserId="user-1" />);

    fireEvent.click(await screen.findByText('@bob liked your post'));

    expect(markReadMock).toHaveBeenCalledWith('n-1');
    await waitFor(() => expect(window.location.hash).toBe('#/post/post-9'));
  });

  it('marks all notifications read', async () => {
    render(<NotificationsPage currentUserId="user-1" />);

    fireEvent.click(await screen.findByRole('button', { name: 'Mark all read' }));

    expect(markAllMock).toHaveBeenCalled();
    await waitFor(() => expect(listNotificationsMock).toHaveBeenCalledTimes(2));
  });
});
