import { fireEvent, render, screen, within } from '@testing-library/react';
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

  it('shows only Home and Me in the bottom navigation', () => {
    render(
      <AppShell currentUserId="user-1" currentPath="feed">
        <p>Content</p>
      </AppShell>,
    );

    const bottomNav = screen.getByRole('navigation', { name: 'Mobile primary' });
    const links = Array.from(bottomNav.querySelectorAll('a')).map((link) =>
      link.textContent?.trim(),
    );
    expect(links).toEqual(['🏠Home', '👤Me']);
    expect(bottomNav.querySelector('a[href="#/u/user-1"]')).not.toBeNull();
  });

  it('exposes primary destinations through the hamburger menu', () => {
    render(
      <AppShell currentUserId="user-1" currentPath="pages">
        <p>Content</p>
      </AppShell>,
    );

    const menuButton = screen.getByRole('button', { name: 'Open navigation menu' });
    expect(menuButton).toHaveAttribute('aria-expanded', 'false');

    fireEvent.click(menuButton);

    const menu = screen.getByRole('dialog', { name: 'Chatty navigation' });
    const nav = within(menu).getByRole('navigation', { name: 'Main navigation' });
    for (const label of [
      'Explore',
      'Messages',
      'Groups',
      'Pages',
      'Notifications',
      'Saved',
      'Settings',
    ]) {
      expect(within(nav).getByRole('link', { name: label })).toBeInTheDocument();
    }
    expect(within(nav).queryByRole('link', { name: 'Home' })).not.toBeInTheDocument();
    expect(within(nav).queryByRole('link', { name: 'Me' })).not.toBeInTheDocument();
    const pagesLink = within(nav).getByRole('link', { name: 'Pages' });
    expect(pagesLink).toHaveAttribute('href', '#/pages');
    expect(pagesLink).toHaveAttribute('aria-current', 'page');
  });

  it('adds Admin to the menu only for administrators and moderators', () => {
    render(
      <AppShell currentUserId="user-1" isAdmin>
        <p>Content</p>
      </AppShell>,
    );
    fireEvent.click(screen.getByRole('button', { name: 'Open navigation menu' }));
    expect(screen.getByRole('link', { name: /admin/i })).toHaveAttribute('href', '#/admin');
  });

  it('has accessible menu controls', () => {
    render(
      <AppShell currentUserId="user-1">
        <p>Content</p>
      </AppShell>,
    );
    fireEvent.click(screen.getByRole('button', { name: 'Open navigation menu' }));
    expect(screen.getAllByRole('button', { name: 'Close navigation menu' }).length).toBeGreaterThan(
      0,
    );
  });
});
