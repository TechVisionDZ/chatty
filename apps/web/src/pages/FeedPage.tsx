import { useCallback, useState } from 'react';

import { alertClass, btnSecondary } from '@/components/ui/styles';
import { PostCard } from '@/features/content/components/PostCard';
import { PostComposer } from '@/features/content/components/PostComposer';
import { fetchFeed, fetchTrendingHashtags } from '@/features/content/api';
import type { Post, TrendingTag } from '@/features/content/types';
import { fetchMyProfile, type ExtendedProfile } from '@/features/profile/api';
import { StoriesBar } from '@/features/stories/StoriesBar';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface FeedPageProps {
  readonly currentUserId: string;
}

export function FeedPage({ currentUserId }: FeedPageProps) {
  const [profile, setProfile] = useState<ExtendedProfile | null>(null);
  const [posts, setPosts] = useState<readonly Post[]>([]);
  const [trending, setTrending] = useState<readonly TrendingTag[]>([]);
  const [quoted, setQuoted] = useState<Post | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [hasMore, setHasMore] = useState(true);

  const refresh = useCallback(async () => {
    try {
      const [nextPosts, nextTrending] = await Promise.all([
        fetchFeed(currentUserId, { limit: 20 }),
        fetchTrendingHashtags(8),
      ]);
      setPosts(nextPosts);
      setTrending(nextTrending);
      setHasMore(nextPosts.length === 20);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(async () => {
    await refresh();
    const me = await fetchMyProfile(currentUserId).catch(() => null);
    if (me) {
      setProfile(me);
    }
  }, [refresh, currentUserId]);

  const loadMore = async () => {
    setLoadingMore(true);
    try {
      const more = await fetchFeed(currentUserId, { limit: 20, offset: posts.length });
      setPosts((previous) => [...previous, ...more]);
      setHasMore(more.length === 20);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoadingMore(false);
    }
  };

  return (
    <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_260px]">
      <div className="min-w-0 space-y-6">
        <section aria-label="Stories">
          <StoriesBar currentUserId={currentUserId} />
        </section>

        {profile && (
          <PostComposer
            currentUserId={currentUserId}
            displayName={profile.display_name}
            avatarUrl={profile.avatar_url}
            communityId={null}
            quotedPost={quoted}
            onCreated={refresh}
            onCancelQuote={() => setQuoted(null)}
          />
        )}

        {error && (
          <div
            role="alert"
            className={`flex flex-wrap items-center justify-between gap-2 ${alertClass}`}
          >
            <span>{error}</span>
            <button type="button" onClick={() => void refresh()} className={btnSecondary}>
              Try again
            </button>
          </div>
        )}

        {loading ? (
          <p role="status" className="text-sm text-slate-500 dark:text-slate-400">
            Loading your feed…
          </p>
        ) : posts.length === 0 ? (
          <div className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700 dark:text-slate-400">
            <p className="font-medium text-slate-700 dark:text-slate-200">Your feed is quiet.</p>
            <p className="mt-1">
              Publish a post above, follow people in Explore, or join a community to get started.
            </p>
          </div>
        ) : (
          <div className="space-y-4">
            {posts.map((post) => (
              <PostCard
                key={post.id}
                post={post}
                currentUserId={currentUserId}
                onChanged={refresh}
                onQuote={(target) => {
                  setQuoted(target);
                  window.scrollTo({ top: 0, behavior: 'smooth' });
                }}
              />
            ))}
            {hasMore && (
              <div className="text-center">
                <button
                  type="button"
                  onClick={() => void loadMore()}
                  disabled={loadingMore}
                  className={btnSecondary}
                >
                  {loadingMore ? 'Loading…' : 'Load more posts'}
                </button>
              </div>
            )}
          </div>
        )}
      </div>

      <aside className="space-y-4">
        <section className="rounded-2xl border border-slate-200/80 bg-white/70 p-4 dark:border-slate-800/80 dark:bg-slate-900/50">
          <h2 className="text-sm font-semibold tracking-wide uppercase">Trending hashtags</h2>
          {trending.length === 0 ? (
            <p className="mt-3 text-sm text-slate-500 dark:text-slate-400">
              Trending is calculated live from public posts with hashtags from the last 7 days. No
              hashtag activity yet.
            </p>
          ) : (
            <ol className="mt-3 space-y-2">
              {trending.map((item) => (
                <li key={item.tag}>
                  <button
                    type="button"
                    onClick={() => navigate(`explore?tag=${encodeURIComponent(item.tag)}`)}
                    className="flex w-full items-center justify-between gap-2 rounded-lg px-2 py-1.5 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800"
                  >
                    <span className="font-medium">#{item.tag}</span>
                    <span className="text-xs text-slate-500">{item.post_count} posts</span>
                  </button>
                </li>
              ))}
            </ol>
          )}
        </section>
        <section className="rounded-2xl border border-slate-200/80 bg-white/70 p-4 text-sm dark:border-slate-800/80 dark:bg-slate-900/50">
          <h2 className="text-sm font-semibold tracking-wide uppercase">Quick tips</h2>
          <ul className="mt-2 list-disc space-y-1 pl-4 text-slate-600 dark:text-slate-300">
            <li>Use #hashtags so people can discover your posts in Explore.</li>
            <li>Mention people with @username to notify them.</li>
            <li>Switch your default audience to Followers or Only me in Settings.</li>
          </ul>
        </section>
      </aside>
    </div>
  );
}
