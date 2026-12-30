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

export const VIP_TITLE = 'المالك الشخصي ل Chatty';

export function VipBadge({ title = VIP_TITLE }: { readonly title?: string | null | undefined }) {
  return (
    <span
      dir="auto"
      title={title ?? VIP_TITLE}
      aria-label={`VIP: ${title ?? VIP_TITLE}`}
      className="inline-flex items-center gap-1 rounded-full border border-amber-400/70 bg-gradient-to-r from-amber-300 via-yellow-300 to-amber-400 px-2 py-0.5 text-[11px] font-bold text-amber-950 shadow-sm"
    >
      <span aria-hidden="true">👑</span>
      <span>{title ?? VIP_TITLE}</span>
    </span>
  );
}

export function OwnerBadge({
  title = 'Chatty Platform Owner',
}: {
  readonly title?: string | null | undefined;
}) {
  return (
    <span
      dir="auto"
      title={title ?? 'Chatty Platform Owner'}
      aria-label={`Owner badge: ${title ?? 'Chatty Platform Owner'}`}
      className="inline-flex items-center gap-1 rounded-full border border-amber-400/70 bg-gradient-to-r from-amber-300 via-yellow-300 to-amber-400 px-2 py-0.5 text-[11px] font-bold text-amber-950 shadow-sm"
    >
      <span aria-hidden="true">🟡</span>
      <span>{title ?? 'Chatty Platform Owner'}</span>
    </span>
  );
}

export function VerifiedMark() {
  return (
    <span
      title="Verified account"
      aria-label="Verified account"
      className="inline-flex size-4 shrink-0 items-center justify-center rounded-full bg-electric-blue-500 text-[10px] font-bold text-white"
    >
      <span aria-hidden="true">✓</span>
    </span>
  );
}
