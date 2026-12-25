import { useCallback, useState } from 'react';

import { btnSecondary } from '@/components/ui/styles';
import { fetchPost } from '@/features/content/api';
import { CommentThread } from '@/features/content/components/CommentThread';
import { PostCard } from '@/features/content/components/PostCard';
import type { Post } from '@/features/content/types';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface PostDetailPageProps {
  readonly currentUserId: string;
  readonly postId: string;
}

export function PostDetailPage({ currentUserId, postId }: PostDetailPageProps) {
  const [post, setPost] = useState<Post | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      const row = await fetchPost(postId, currentUserId);
      setPost(row);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [postId, currentUserId]);

  useAsyncEffect(() => {
    setLoading(true);
    return load();
  }, [load]);

  return (
    <div className="mx-auto max-w-2xl space-y-5">
      <button type="button" onClick={() => navigate('feed')} className={btnSecondary}>
        ← Back to feed
      </button>

      {error && (
        <div
          role="alert"
          className="rounded-xl border border-red-500/20 bg-red-500/10 p-4 text-sm text-red-600 dark:text-red-400"
        >
          {error}
        </div>
      )}

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading post…
        </p>
      ) : post ? (
        <>
          <PostCard post={post} currentUserId={currentUserId} onChanged={load} />
          <CommentThread postId={post.id} currentUserId={currentUserId} onChanged={load} />
        </>
      ) : (
        <div className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700 dark:text-slate-400">
          <p className="font-medium text-slate-700 dark:text-slate-200">
            This post is unavailable.
          </p>
          <p className="mt-1">It may have been deleted, hidden by a moderator, or is private.</p>
        </div>
      )}
    </div>
  );
}
