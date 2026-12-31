/**
 * Chatty brand mark backed by the official restored "Chatty Web" artwork.
 * `markOnly` uses the speech-bubble crop for compact chrome; the default uses the
 * full bubble-and-wordmark artwork. Both assets come from the original JPEG.
 */
const FULL_LOGO = '/brand/chatty-web-logo.png';
const MARK_LOGO = '/brand/chatty-web-mark.png';

interface BrandMarkProps {
  readonly className?: string;
  readonly markOnly?: boolean;
}

export function BrandMark({ className = '', markOnly = false }: BrandMarkProps) {
  return (
    <img
      src={markOnly ? MARK_LOGO : FULL_LOGO}
      alt="Chatty"
      draggable={false}
      className={`object-contain select-none ${className}`}
    />
  );
}

/**
 * Compact gold verification shield used for the Chatty Platform Owner and the
 * Platform Owner's Pages. The visual is icon-only so it stays aligned with the
 * username; screen readers receive a descriptive label.
 */
export function OwnerBadge({
  label = 'Platform owner',
}: {
  readonly label?: string | null | undefined;
}) {
  const accessible = `Verified ${label ?? 'platform owner'}`;
  return (
    <span
      role="img"
      aria-label={accessible}
      title={accessible}
      className="inline-flex size-4 shrink-0 items-center justify-center align-middle"
    >
      <svg
        viewBox="0 0 24 24"
        aria-hidden="true"
        className="size-4 drop-shadow-[0_1px_1px_rgba(0,0,0,0.15)]"
      >
        <path
          d="M12 1.75 4.5 4.6v6.1c0 4.55 3.05 8.55 7.5 10.05 4.45-1.5 7.5-5.5 7.5-10.05V4.6L12 1.75Z"
          fill="#F5C342"
          stroke="#B7791F"
          strokeWidth="1.4"
          strokeLinejoin="round"
        />
        <path
          d="M7.9 9.1 9.3 7l2.7 2.3L12 6.4l2.9 4.7L17 8.1l-1 5.4H8l-1-5.4 2.9 2.3"
          fill="#7C4A03"
        />
        <circle cx="7.4" cy="8.3" r="1" fill="#7C4A03" />
        <circle cx="12" cy="6.1" r="1" fill="#7C4A03" />
        <circle cx="16.6" cy="8.3" r="1" fill="#7C4A03" />
      </svg>
    </span>
  );
}

/**
 * Backwards-compatible alias. VIP title text is intentionally not rendered;
 * verification is shown only as the compact gold shield.
 */
export function VipBadge({ title }: { readonly title?: string | null | undefined }) {
  // The supplied owner title is retained as data only; the badge stays icon-only.
  void title;
  return <OwnerBadge label="Platform owner" />;
}

/** Blue verified mark for approved profiles and Pages. */
export function VerifiedMark({
  label = 'Verified account',
}: {
  readonly label?: string | null | undefined;
}) {
  const accessible = label ?? 'Verified account';
  return (
    <span
      role="img"
      aria-label={accessible}
      title={accessible}
      className="inline-flex size-4 shrink-0 items-center justify-center align-middle"
    >
      <svg viewBox="0 0 24 24" aria-hidden="true" className="size-4">
        <path
          d="M12 1.75 4.5 4.6v6.1c0 4.55 3.05 8.55 7.5 10.05 4.45-1.5 7.5-5.5 7.5-10.05V4.6L12 1.75Z"
          fill="#0066FF"
          stroke="#0052CC"
          strokeWidth="1.4"
          strokeLinejoin="round"
        />
        <path
          d="m8.2 12.1 2.6 2.6 5-5.4"
          fill="none"
          stroke="#FFFFFF"
          strokeWidth="2"
          strokeLinecap="round"
          strokeLinejoin="round"
        />
      </svg>
    </span>
  );
}
