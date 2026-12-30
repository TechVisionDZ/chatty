import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  fetchPages: vi.fn(),
  fetchMyPages: vi.fn(),
  createPage: vi.fn(),
}));

vi.mock('@/features/pages/api', () => ({
  fetchPages: mocks.fetchPages,
  fetchMyPages: mocks.fetchMyPages,
  createPage: mocks.createPage,
}));
vi.mock('@/lib/supabase', () => ({ supabase: { from: vi.fn() } }));

import { PagesPage } from './PagesPage';

beforeEach(() => {
  mocks.fetchPages.mockReset();
  mocks.fetchMyPages.mockReset();
  mocks.fetchPages.mockResolvedValue([
    {
      id: 'page-1',
      owner_id: 'user-9',
      name: 'Tech Vision DZ',
      username: 'techvisiondz',
      avatar_url: null,
      cover_url: null,
      description: null,
      category: 'Technology',
      contact_info: null,
      website: null,
      social_links: null,
      is_private: false,
      verification_status: 'none',
      verified: false,
      followers_count: 12,
      likes_count: 0,
      created_at: '2026-01-01T00:00:00Z',
      updated_at: '2026-01-01T00:00:00Z',
    },
  ]);
  mocks.fetchMyPages.mockResolvedValue([]);
});

describe('PagesPage', () => {
  it('shows page discovery and creation controls', async () => {
    render(<PagesPage currentUserId="user-1" />);

    expect(screen.getByRole('heading', { name: 'Pages' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Create page' })).toBeInTheDocument();
    expect(await screen.findByText(/Tech Vision DZ/)).toBeInTheDocument();
  });
});
