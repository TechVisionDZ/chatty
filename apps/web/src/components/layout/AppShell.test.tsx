import { render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase', () => ({
  supabase: { from: vi.fn() },
}));

import { AppShell } from './AppShell';

describe('Chatty branding', () => {
  it('shows the Chatty brand and never Global Social Network', () => {
    render(
      <AppShell>
        <p>Content</p>
      </AppShell>,
    );

    const logos = screen.getAllByRole('img', { name: 'Chatty' });
    expect(logos.length).toBeGreaterThanOrEqual(2);
    expect(logos[0]).toHaveAttribute('src', '/brand/chatty-web-logo.png');
    expect(logos[1]).toHaveAttribute('src', '/brand/chatty-web-mark.png');
    expect(screen.queryByText(/Global Social Network/i)).not.toBeInTheDocument();
  });

  it('exposes Pages in the primary navigation', () => {
    render(
      <AppShell>
        <p>Content</p>
      </AppShell>,
    );

    const links = screen.getAllByRole('link', { name: /pages/i });
    expect(links.length).toBeGreaterThan(0);
    expect(links[0]).toHaveAttribute('href', '#/pages');
  });
});
