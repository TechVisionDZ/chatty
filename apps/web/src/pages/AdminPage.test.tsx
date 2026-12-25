import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { fetchMyRolesMock } = vi.hoisted(() => ({
  fetchMyRolesMock: vi.fn(),
}));

vi.mock('@/features/profile/api', () => ({
  fetchMyRoles: fetchMyRolesMock,
}));

vi.mock('@/lib/supabase', () => ({
  supabase: { from: vi.fn() },
}));

import { AdminPage } from './AdminPage';

beforeEach(() => {
  fetchMyRolesMock.mockReset();
});

describe('AdminPage', () => {
  it('explains that console access is server-enforced for regular members', async () => {
    fetchMyRolesMock.mockResolvedValue({ isAdmin: false, isModerator: false });

    render(<AdminPage currentUserId="user-1" />);

    expect(
      await screen.findByText(/do not have moderator or administrator permissions/i),
    ).toBeInTheDocument();
    expect(screen.queryByRole('tab')).not.toBeInTheDocument();
  });

  it('reports a role lookup failure', async () => {
    fetchMyRolesMock.mockRejectedValue(new Error('Permission denied for schema chatty'));

    render(<AdminPage currentUserId="user-1" />);

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'Permission denied for schema chatty',
    );
  });
});
