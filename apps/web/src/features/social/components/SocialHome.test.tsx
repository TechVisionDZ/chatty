import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

import type { SocialGraph } from '../hooks/useSocialGraph';

const { useSocialGraphMock } = vi.hoisted(() => ({
  useSocialGraphMock: vi.fn(),
}));

vi.mock('../hooks/useSocialGraph', () => ({
  useSocialGraph: useSocialGraphMock,
}));

import { SocialHome } from './SocialHome';

function graph(overrides: Partial<SocialGraph> = {}): SocialGraph {
  return {
    profile: {
      id: 'user-1',
      username: 'alice',
      display_name: 'Alice',
      bio: 'Hello there',
      avatar_url: null,
      cover_url: null,
      is_private: false,
      followers_count: 3,
      following_count: 2,
      created_at: '2026-01-01T00:00:00Z',
    },
    suggestions: [
      {
        id: 'user-2',
        username: 'bob',
        display_name: 'Bob',
        bio: null,
        avatar_url: null,
        followers_count: 4,
        mutual_count: 2,
        created_at: '2026-01-02T00:00:00Z',
      },
    ],
    requests: [],
    results: [],
    query: '',
    loading: false,
    searchLoading: false,
    error: null,
    busyId: null,
    setQuery: vi.fn(),
    statusFor: vi.fn().mockReturnValue('none'),
    follow: vi.fn().mockResolvedValue(undefined),
    unfollow: vi.fn().mockResolvedValue(undefined),
    accept: vi.fn().mockResolvedValue(undefined),
    reject: vi.fn().mockResolvedValue(undefined),
    ...overrides,
  };
}

beforeEach(() => {
  useSocialGraphMock.mockReset();
});

describe('SocialHome', () => {
  it('shows the signed-in profile and suggestions and follows a suggested user', () => {
    const state = graph();
    useSocialGraphMock.mockReturnValue(state);

    render(<SocialHome currentUserId="user-1" />);

    expect(screen.getByRole('heading', { name: 'Your profile' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Alice' })).toBeInTheDocument();
    expect(screen.getByText('@alice')).toBeInTheDocument();
    expect(screen.getByText(/2 mutual · 4 followers/)).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: 'Follow @bob' }));
    expect(state.follow).toHaveBeenCalledWith('user-2');
  });

  it('shows incoming follow requests and accepts one', () => {
    const state = graph({
      requests: [
        {
          follower_id: 'user-7',
          username: 'carol',
          display_name: 'Carol',
          avatar_url: null,
          created_at: '2026-01-03T00:00:00Z',
        },
      ],
    });
    useSocialGraphMock.mockReturnValue(state);

    render(<SocialHome currentUserId="user-1" />);

    fireEvent.click(screen.getByRole('button', { name: 'Accept request from @carol' }));
    expect(state.accept).toHaveBeenCalledWith('user-7');
  });

  it('renders an alert when no profile can be loaded', () => {
    useSocialGraphMock.mockReturnValue(
      graph({ profile: null, error: 'Permission denied for schema chatty' }),
    );

    render(<SocialHome currentUserId="user-1" />);

    expect(screen.getByRole('alert')).toHaveTextContent('Permission denied for schema chatty');
  });
});
