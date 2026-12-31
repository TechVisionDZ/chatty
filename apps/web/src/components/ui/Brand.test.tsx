import { render, screen } from '@testing-library/react';
import { describe, expect, it } from 'vitest';

import { OwnerBadge, VerifiedMark, VipBadge } from './Brand';

describe('verification badges', () => {
  it('renders the owner badge as an icon-only accessible shield', () => {
    const { container } = render(<OwnerBadge />);
    const badge = screen.getByRole('img', { name: 'Verified Platform owner' });
    expect(badge.tagName).toBe('SPAN');
    expect(badge.textContent).toBe('');
    expect(container.querySelector('svg')).not.toBeNull();
  });

  it('never renders owner title text inside the VIP badge', () => {
    const { container } = render(<VipBadge title="المالك الشخصي لـ Chatty" />);
    expect(container.textContent).not.toContain('المالك الشخصي');
    expect(screen.getByRole('img', { name: 'Verified Platform owner' })).toBeDefined();
  });

  it('renders the blue verified mark with a screen-reader label', () => {
    render(<VerifiedMark />);
    expect(screen.getByRole('img', { name: 'Verified account' })).toBeDefined();
  });
});
