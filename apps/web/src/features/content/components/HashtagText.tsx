import { navigate } from '@/lib/router';

import { parseHashtags, type HashtagSegment } from '../hashtags';

interface HashtagTextProps {
  readonly text: string;
  readonly className?: string | undefined;
  readonly hashtagClassName?: string | undefined;
  readonly onHashtagClick?: ((tag: string) => void) | undefined;
}

function renderSegment(segment: HashtagSegment, index: number, hashtagClassName: string) {
  if (segment.type !== 'hashtag' || !segment.tag) {
    return <span key={index}>{segment.value}</span>;
  }
  const tag = segment.tag;
  return (
    <button
      key={index}
      type="button"
      onClick={(event) => {
        event.stopPropagation();
        navigate(`hashtag/${encodeURIComponent(tag)}`);
      }}
      className={
        hashtagClassName ??
        'inline font-medium text-electric-blue-600 hover:underline dark:text-ice-cyan-400'
      }
      aria-label={`View posts with hashtag ${segment.value}`}
    >
      {segment.value}
    </button>
  );
}

export function HashtagText({
  text,
  className,
  hashtagClassName = 'inline font-medium text-electric-blue-600 hover:underline dark:text-ice-cyan-400',
}: HashtagTextProps) {
  const segments = parseHashtags(text);
  if (segments.length === 0) {
    return null;
  }
  return (
    <span className={className}>
      {segments.map((segment, index) => renderSegment(segment, index, hashtagClassName))}
    </span>
  );
}
