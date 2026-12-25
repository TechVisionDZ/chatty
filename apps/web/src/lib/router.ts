import { useEffect, useState } from 'react';

export interface HashLocation {
  /** Normalised path without a leading slash, e.g. `post/123`. */
  readonly path: string;
  readonly segments: readonly string[];
  readonly query: URLSearchParams;
}

const EMPTY_QUERY = new URLSearchParams();

export function parseHash(hash: string): HashLocation {
  const raw = hash.replace(/^#\/?/, '');
  const [pathPart = '', queryPart = ''] = raw.split('?');
  const cleanPath = pathPart.replace(/\/+$/, '');
  return {
    path: cleanPath || 'feed',
    segments: cleanPath ? cleanPath.split('/').filter(Boolean) : ['feed'],
    query: queryPart ? new URLSearchParams(queryPart) : new URLSearchParams(EMPTY_QUERY),
  };
}

export function navigate(path: string): void {
  const next = `#/${path.replace(/^\/+/, '')}`;
  if (window.location.hash !== next) {
    window.location.hash = next;
  }
}

export function useHashLocation(): HashLocation {
  const [location, setLocation] = useState<HashLocation>(() => parseHash(window.location.hash));

  useEffect(() => {
    const onChange = () => {
      setLocation(parseHash(window.location.hash));
      window.scrollTo({ top: 0 });
    };
    window.addEventListener('hashchange', onChange);
    return () => window.removeEventListener('hashchange', onChange);
  }, []);

  return location;
}
