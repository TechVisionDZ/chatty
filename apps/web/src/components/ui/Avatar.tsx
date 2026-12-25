import { classNames } from '@/lib/format';

interface AvatarProps {
  readonly name: string;
  readonly url: string | null | undefined;
  readonly size?: 'xs' | 'sm' | 'md' | 'lg';
  readonly className?: string;
}

const SIZE_CLASS: Record<NonNullable<AvatarProps['size']>, string> = {
  xs: 'h-7 w-7 text-[10px]',
  sm: 'h-9 w-9 text-xs',
  md: 'h-11 w-11 text-sm',
  lg: 'h-16 w-16 text-xl',
};

export function Avatar({ name, url, size = 'sm', className }: AvatarProps) {
  const initial = (name.trim().charAt(0) || '?').toUpperCase();
  if (url) {
    return (
      <img
        src={url}
        alt=""
        className={classNames('shrink-0 rounded-full object-cover', SIZE_CLASS[size], className)}
      />
    );
  }
  return (
    <div
      aria-hidden="true"
      className={classNames(
        'flex shrink-0 items-center justify-center rounded-full bg-gradient-to-tr from-electric-blue-500 to-ice-cyan-500 font-bold text-white',
        SIZE_CLASS[size],
        className,
      )}
    >
      {initial}
    </div>
  );
}
