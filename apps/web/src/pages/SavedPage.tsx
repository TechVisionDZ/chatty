import { useCallback, useState } from 'react';

import { alertClass, btnSecondary } from '@/components/ui/styles';
import { fetchBookmarkedPosts } from '@/features/content/api';
import { PostCard } from '@/features/content/components/PostCard';
import type { Post } from '@/features/content/types';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface SavedPageProps {
  readonly currentUserId: string;
}

export function SavedPage({ currentUserId }: SavedPageProps) {
  const [posts, setPosts] = useState<readonly Post[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      setPosts(await fetchBookmarkedPosts(currentUserId));
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(() => load(), [load]);

  return (
    <div className="mx-auto max-w-2xl space-y-5">
      <header className="space-y-1">
        <h1 className="text-2xl font-semibold tracking-tight">Saved posts</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Posts you bookmarked are collected here on every device.
        </p>
      </header>
      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}
      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading saved posts…
        </p>
      ) : posts.length === 0 ? (
        <div className="space-y-3 rounded-2xl border border-dashed border-slate-300 p-6 text-center dark:border-slate-700">
          <p className="text-sm text-slate-500 dark:text-slate-400">
            No saved posts yet. Bookmark posts to find them here.
          </p>
          <button type="button" onClick={() => navigate('feed')} className={btnSecondary}>
            Go to your feed
          </button>
        </div>
      ) : (
        <div className="space-y-4">
          {posts.map((post) => (
            <PostCard key={post.id} post={post} currentUserId={currentUserId} onChanged={load} />
          ))}
        </div>
      )}
    </div>
  );
}
