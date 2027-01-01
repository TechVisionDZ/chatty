import { useCallback, useMemo, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { Icon3D } from '@/components/ui/Icon3D';
import { alertClass, btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import { addComment, deleteComment, fetchComments, setCommentLike } from '@/features/content/api';
import type { CommentItem } from '@/features/content/types';
import { REPORT_REASONS, reportContent, type ReportReason } from '@/features/moderation/api';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { useI18n } from '@/lib/i18n';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface CommentThreadProps {
  readonly postId: string;
  readonly currentUserId: string;
  readonly onChanged?: (() => Promise<void> | void) | undefined;
}

interface CommentNodeProps {
  readonly comment: CommentItem;
  readonly children: readonly CommentItem[];
  readonly all: readonly CommentItem[];
  readonly currentUserId: string;
  readonly onReply: (comment: CommentItem) => void;
  readonly onRefresh: () => Promise<void>;
  readonly depth: number;
}

function commentIdentityRoute(comment: CommentItem): string {
  const type = comment.publishing_identity_type ?? 'profile';
  const id = comment.publishing_identity_id ?? comment.author_id ?? comment.author.id;
  if (type === 'page') {
    return `p/${id}`;
  }
  if (type === 'group') {
    return `c/${id}`;
  }
  return `u/${id}`;
}

function CommentNode({
  comment,
  children,
  all,
  currentUserId,
  onReply,
  onRefresh,
  depth,
}: CommentNodeProps) {
  const { t, locale } = useI18n();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [reporting, setReporting] = useState(false);
  const [reason, setReason] = useState<ReportReason>('spam');

  const actorId = comment.actor_id ?? comment.author_id;
  const isOwn = actorId === currentUserId || comment.author_id === currentUserId;

  const act = async (action: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try {
      await action();
      await onRefresh();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  return (
    <li className={depth > 0 ? 'ms-5 border-s border-slate-200 ps-4 dark:border-slate-800' : ''}>
      <div className="rounded-xl border border-slate-200/70 bg-white/70 p-3 dark:border-slate-800/70 dark:bg-slate-900/50">
        <div className="flex items-center gap-2 text-xs">
          <Avatar name={comment.author.display_name} url={comment.author.avatar_url} size="xs" />
          <button
            type="button"
            onClick={() => navigate(commentIdentityRoute(comment))}
            className="font-semibold text-slate-800 hover:underline dark:text-slate-100"
          >
            {comment.author.display_name}
          </button>
          {comment.publishing_identity_type &&
            comment.publishing_identity_type !== 'profile' && (
              <span className="rounded-full border border-slate-300 px-1.5 py-0.5 text-[10px] text-slate-500 dark:border-slate-700 dark:text-slate-400">
                {t(`identity.${comment.publishing_identity_type}`)}
              </span>
            )}
          <span className="text-slate-500 dark:text-slate-400">@{comment.author.username}</span>
          <span className="text-slate-400">
            · {formatRelativeTime(comment.created_at, Date.now(), locale)}
          </span>
          {comment.edited_at && <span className="text-slate-400">· {t('post.edited')}</span>}
        </div>
        <p className="mt-2 text-sm whitespace-pre-wrap text-slate-700 dark:text-slate-200">
          {comment.is_hidden ? t('post.hiddenComment') : comment.content}
        </p>
        {error && (
          <p role="alert" className="mt-2 text-xs text-red-500">
            {error}
          </p>
        )}
        <div className="mt-2 flex flex-wrap items-center gap-1 text-xs text-slate-500 dark:text-slate-400">
          <button
            type="button"
            disabled={busy}
            aria-pressed={comment.liked}
            aria-label={`${t('reaction.like')}: ${comment.likes_count}`}
            onClick={() =>
              void act(() => setCommentLike(comment.id, currentUserId, !comment.liked))
            }
            className="inline-flex items-center gap-1 rounded-lg px-2 py-1 hover:bg-slate-100 disabled:opacity-50 dark:hover:bg-slate-800"
          >
            {comment.liked ? '♥' : '♡'} {comment.likes_count}
          </button>
          <button
            type="button"
            onClick={() => onReply(comment)}
            className="inline-flex items-center gap-1 rounded-lg px-2 py-1 hover:bg-slate-100 dark:hover:bg-slate-800"
          >
            <Icon3D name="comment" className="size-4" decorative />
            {t('post.reply')}
          </button>
          {isOwn && (
            <button
              type="button"
              disabled={busy}
              onClick={() => {
                if (window.confirm(t('post.deleteCommentConfirm'))) {
                  void act(() => deleteComment(comment.id));
                }
              }}
              className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-red-500 hover:bg-red-500/10 disabled:opacity-50"
            >
              {t('post.delete')}
            </button>
          )}
          {!isOwn && !reporting && (
            <button
              type="button"
              onClick={() => setReporting(true)}
              className="inline-flex items-center gap-1 rounded-lg px-2 py-1 hover:bg-red-500/10 hover:text-red-500"
            >
              {t('post.report')}
            </button>
          )}
          {reporting && (
            <span className="flex items-center gap-1">
              <select
                value={reason}
                onChange={(event) => setReason(event.target.value as ReportReason)}
                aria-label={t('post.reportReason')}
                className="rounded-md border border-slate-200 bg-white px-1 py-0.5 text-xs dark:border-slate-700 dark:bg-slate-900"
              >
                {REPORT_REASONS.map((item) => (
                  <option key={item.value} value={item.value}>
                    {item.label}
                  </option>
                ))}
              </select>
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  void act(async () => {
                    await reportContent('comment', comment.id, reason, null);
                    setReporting(false);
                  })
                }
                className="rounded-lg bg-red-500/10 px-2 py-1 text-red-500 disabled:opacity-50"
              >
                {t('post.send')}
              </button>
              <button type="button" onClick={() => setReporting(false)} className="px-1">
                {t('post.cancel')}
              </button>
            </span>
          )}
        </div>
      </div>
      {children.length > 0 && (
        <ul className="mt-2 space-y-2">
          {children.map((child) => (
            <CommentNode
              key={child.id}
              comment={child}
              children={all.filter((item) => item.parent_id === child.id)}
              all={all}
              currentUserId={currentUserId}
              onReply={onReply}
              onRefresh={onRefresh}
              depth={depth + 1}
            />
          ))}
        </ul>
      )}
    </li>
  );
}

export function CommentThread({ postId, currentUserId, onChanged }: CommentThreadProps) {
  const { t } = useI18n();
  const [comments, setComments] = useState<readonly CommentItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [content, setContent] = useState('');
  const [replyTo, setReplyTo] = useState<CommentItem | null>(null);
  const [replyContent, setReplyContent] = useState('');
  const [busy, setBusy] = useState(false);

  const refresh = useCallback(async () => {
    try {
      const rows = await fetchComments(postId, currentUserId);
      setComments(rows);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [postId, currentUserId]);

  useAsyncEffect(() => {
    setLoading(true);
    return refresh();
  }, [refresh]);

  const roots = useMemo(() => comments.filter((comment) => comment.parent_id === null), [comments]);

  const submit = async (event: FormEvent, parentId: string | null, text: string) => {
    event.preventDefault();
    if (!text.trim()) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await addComment(postId, currentUserId, text, parentId);
      if (parentId) {
        setReplyTo(null);
        setReplyContent('');
      } else {
        setContent('');
      }
      await refresh();
      await onChanged?.();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  return (
    <section aria-label={t('post.comments')} className="space-y-4">
      <h2 className="text-lg font-semibold tracking-tight">
        {t('post.comments')} {comments.length > 0 ? `(${comments.length})` : ''}
      </h2>
      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}
      <form onSubmit={(event) => void submit(event, null, content)} className="space-y-2">
        <label htmlFor={`comment-${postId}`} className="sr-only">
          {t('post.addComment')}
        </label>
        <textarea
          id={`comment-${postId}`}
          value={content}
          onChange={(event) => setContent(event.target.value)}
          rows={2}
          maxLength={1000}
          placeholder={t('post.addComment')}
          className={inputClass}
        />
        <button type="submit" disabled={busy || !content.trim()} className={btnPrimary}>
          {busy ? t('post.posting') : t('post.postComment')}
        </button>
      </form>

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          {t('post.loadingComments')}
        </p>
      ) : comments.length === 0 ? (
        <p className="text-sm text-slate-500 dark:text-slate-400">{t('post.noComments')}</p>
      ) : (
        <ul className="space-y-3">
          {roots.map((comment) => (
            <li key={comment.id}>
              <CommentNode
                comment={comment}
                children={comments.filter((item) => item.parent_id === comment.id)}
                all={comments}
                currentUserId={currentUserId}
                onReply={(target) => {
                  setReplyTo(target);
                  setReplyContent('');
                }}
                onRefresh={refresh}
                depth={0}
              />
              {replyTo?.id === comment.id && (
                <form
                  onSubmit={(event) => void submit(event, comment.id, replyContent)}
                  className="mt-2 ms-5 space-y-2"
                >
                  <label htmlFor={`reply-${comment.id}`} className="sr-only">
                    {t('post.replyTo', { name: comment.author.display_name })}
                  </label>
                  <textarea
                    id={`reply-${comment.id}`}
                    value={replyContent}
                    onChange={(event) => setReplyContent(event.target.value)}
                    rows={2}
                    maxLength={1000}
                    placeholder={t('post.replyPlaceholder', { username: comment.author.username })}
                    className={inputClass}
                  />
                  <div className="flex gap-2">
                    <button
                      type="submit"
                      disabled={busy || !replyContent.trim()}
                      className={btnPrimary}
                    >
                      {t('post.postReply')}
                    </button>
                    <button type="button" onClick={() => setReplyTo(null)} className={btnSecondary}>
                      {t('post.cancel')}
                    </button>
                  </div>
                </form>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
