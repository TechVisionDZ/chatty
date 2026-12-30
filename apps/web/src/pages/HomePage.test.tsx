import { render, screen } from '@testing-library/react';
import { describe, expect, it } from 'vitest';

import { HomePage } from './HomePage';

describe('HomePage', () => {
  it('identifies the product', () => {
    render(<HomePage />);

    expect(screen.getByRole('heading', { level: 1, name: 'Chatty' })).toBeInTheDocument();
    expect(screen.getByRole('img', { name: 'Chatty' })).toHaveAttribute(
      'src',
      '/brand/chatty-web-logo.png',
    );
    expect(screen.queryByText(/Global Social Network/i)).not.toBeInTheDocument();
  });

  it('reports platform components and the remote backend status', () => {
    render(<HomePage />);

    expect(screen.getByRole('heading', { name: 'Web client' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Android client' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Supabase backend' })).toBeInTheDocument();
    expect(screen.getByText('Awaiting remote setup')).toBeInTheDocument();
  });
});
