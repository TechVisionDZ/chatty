import { useCallback, useState } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { PostCard } from '@/features/content/components/PostCard';
import {
  fetchHashtagOverview,
  fetchHashtagPosts,
  type HashtagOverview,
} from '@/features/content/api';
import type { Post } from '@/features/content/types';
import { fetchShortsFeed, type ShortItem } from '@/features/shorts/api';
import { errorMessage, formatCount, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface HashtagPageProps {
  readonly currentUserId: string;
  readonly tag: string;
}

function normalizeTag(tag: string): string {
  return tag.replace(/^#+/, '').trim().toLowerCase();
}

export function HashtagPage({ currentUserId, tag }: HashtagPageProps) {
  const normalized = normalizeTag(tag);
  const [overview, setOverview] = useState<HashtagOverview | null>(null);
  const [posts, setPosts] = useState<readonly Post[]>([]);
  const [shorts, setShorts] = useState<readonly ShortItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (!normalized) {
      setLoading(false);
      setError('Enter a hashtag to explore.');
      return;
    }
    setLoading(true);
    setError(null);
    try {
      const [nextOverview, nextPosts, nextShorts] = await Promise.all([
        fetchHashtagOverview(normalized),
        fetchHashtagPosts(currentUserId, normalized, 30),
        fetchShortsFeed({ hashtag: normalized, limit: 30 }),
      ]);
      setOverview(nextOverview);
      setPosts(nextPosts);
      setShorts(nextShorts);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId, normalized]);

  useAsyncEffect(() => load(), [load]);

  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <header className="space-y-1">
        <h1 className="text-2xl font-semibold tracking-tight">#{normalized || 'hashtag'}</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Posts and Shorts using this hashtag across Chatty.
        </p>
      </header>

      {error && (
        <div
          role="alert"
          className="rounded-xl border border-red-500/20 bg-red-500/10 p-3 text-sm text-red-700 dark:text-red-300"
        >
          {error}
        </div>
      )}

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading hashtag…
        </p>
      ) : (
        <>
          {overview && (
            <section className="grid grid-cols-2 gap-3 sm:grid-cols-4">
              <div className="rounded-xl border border-slate-200/80 bg-white/80 p-3 dark:border-slate-800/80 dark:bg-slate-900/60">
                <p className="text-xs text-slate-500 dark:text-slate-400">Posts</p>
                <p className="text-lg font-semibold">{formatCount(overview.post_count)}</p>
              </div>
              <div className="rounded-xl border border-slate-200/80 bg-white/80 p-3 dark:border-slate-800/80 dark:bg-slate-900/60">
                <p className="text-xs text-slate-500 dark:text-slate-400">Shorts</p>
                <p className="text-lg font-semibold">{formatCount(overview.short_count)}</p>
              </div>
              <div className="rounded-xl border border-slate-200/80 bg-white/80 p-3 dark:border-slate-800/80 dark:bg-slate-900/60">
                <p className="text-xs text-slate-500 dark:text-slate-400">Last 7 days</p>
                <p className="text-lg font-semibold">{formatCount(overview.weekly_count)}</p>
              </div>
              <div className="rounded-xl border border-slate-200/80 bg-white/80 p-3 dark:border-slate-800/80 dark:bg-slate-900/60">
                <p className="text-xs text-slate-500 dark:text-slate-400">Trending rank</p>
                <p className="text-lg font-semibold">
                  {overview.rank != null ? `#${overview.rank}` : '—'}
                </p>
              </div>
            </section>
          )}

          <section className="space-y-2">
            <h2 className="text-sm font-semibold tracking-wide uppercase">Shorts</h2>
            {shorts.length === 0 ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">
                No Shorts use this hashtag yet.
              </p>
            ) : (
              <div className="grid gap-3 sm:grid-cols-2">
                {shorts.map((short) => (
                  <button
                    key={short.id}
                    type="button"
                    onClick={() => navigate(`shorts/${short.id}`)}
                    className="overflow-hidden rounded-xl border border-slate-200/80 bg-white/80 text-left dark:border-slate-800/80 dark:bg-slate-900/60"
                  >
                    <div className="flex aspect-video items-center justify-center bg-black text-xs text-white/70">
                      {short.thumbnail_url ? (
                        <img
                          src={short.thumbnail_url}
                          alt=""
                          className="h-full w-full object-cover"
                        />
                      ) : (
                        <span>Short video</span>
                      )}
                    </div>
                    <div className="space-y-1 p-3">
                      <div className="flex items-center gap-2">
                        <Avatar
                          name={short.author_display_name}
                          url={short.author_avatar_url}
                          size="xs"
                        />
                        <span className="truncate text-xs font-medium">
                          {short.author_display_name}
                        </span>
                      </div>
                      {short.caption && (
                        <p className="line-clamp-2 text-sm text-slate-700 dark:text-slate-200">
                          {short.caption}
                        </p>
                      )}
                      <p className="text-xs text-slate-500 dark:text-slate-400">
                        {formatCount(short.views_count)} views ·{' '}
                        {formatRelativeTime(short.created_at)}
                      </p>
                    </div>
                  </button>
                ))}
              </div>
            )}
          </section>

          <section className="space-y-2">
            <h2 className="text-sm font-semibold tracking-wide uppercase">Posts</h2>
            {posts.length === 0 ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">
                No posts use this hashtag yet.
              </p>
            ) : (
              <div className="space-y-4">
                {posts.map((post) => (
                  <PostCard
                    key={post.id}
                    post={post}
                    currentUserId={currentUserId}
                    onChanged={load}
                  />
                ))}
              </div>
            )}
          </section>
        </>
      )}
    </div>
  );
}
