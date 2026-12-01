import { render, screen } from '@testing-library/react';
import { describe, expect, it } from 'vitest';

import { HomePage } from './HomePage';

describe('HomePage', () => {
  it('identifies the product and its current phase', () => {
    render(<HomePage />);

    expect(
      screen.getByRole('heading', { level: 1, name: 'Global Social Network' }),
    ).toBeInTheDocument();
    expect(screen.getByText('Phase 01 · Foundation')).toBeInTheDocument();
  });

  it('reports the foundation components without claiming product features', () => {
    render(<HomePage />);

    expect(screen.getByRole('heading', { name: 'Web client' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Android client' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Supabase backend' })).toBeInTheDocument();
    expect(screen.getByText('Not configured')).toBeInTheDocument();
  });
});
