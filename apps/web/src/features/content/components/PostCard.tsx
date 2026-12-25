import { useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { Modal } from '@/components/ui/Modal';
import { alertClass, btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import {
  createPost,
  deletePost,
  setBookmark,
  setPostLike,
  updatePostContent,
  votePoll,
} from '@/features/content/api';
import { EMPTY_POST_INPUT, type Post } from '@/features/content/types';
import { REPORT_REASONS, reportContent, type ReportReason } from '@/features/moderation/api';
import { errorMessage, formatCount, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';

interface PostCardProps {
  readonly post: Post;
  readonly currentUserId: string;
  readonly onChanged: () => Promise<void> | void;
  readonly onQuote?: ((post: Post) => void) | undefined;
}

function PostBody({ post, currentUserId, onChanged, onQuote }: PostCardProps) {
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState(false);
  const [editText, setEditText] = useState(post.content);
  const [reportOpen, setReportOpen] = useState(false);
  const [reportReason, setReportReason] = useState<ReportReason>('spam');
  const [reportDetails, setReportDetails] = useState('');
  const [reportNotice, setReportNotice] = useState<string | null>(null);

  const isOwn = post.author_id === currentUserId;

  const run = async (label: string, action: () => Promise<void>) => {
    setBusy(label);
    setError(null);
    try {
      await action();
      await onChanged();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(null);
    }
  };

  const handleLike = () => run('like', () => setPostLike(post.id, currentUserId, !post.liked));
  const handleBookmark = () =>
    run('bookmark', () => setBookmark(post.id, currentUserId, !post.bookmarked));

  const handleRepost = () => {
    if (post.repost_of) {
      return;
    }
    void run('repost', async () => {
      await createPost({
        ...EMPTY_POST_INPUT,
        visibility: 'public',
        repostOf: post.id,
      });
    });
  };

  const handleVote = (optionId: string) => run('poll', () => votePoll(optionId));

  const handleDelete = () => {
    if (!window.confirm('Delete this post permanently?')) {
      return;
    }
    void run('delete', () => deletePost(post.id));
  };

  const handleSaveEdit = async (event: FormEvent) => {
    event.preventDefault();
    const trimmed = editText.trim();
    if (!trimmed) {
      setError('Post content cannot be empty.');
      return;
    }
    await run('edit', () => updatePostContent(post.id, trimmed));
    setEditing(false);
  };

  const handleReport = async (event: FormEvent) => {
    event.preventDefault();
    setBusy('report');
    setError(null);
    try {
      await reportContent('post', post.id, reportReason, reportDetails);
      setReportOpen(false);
      setReportNotice('Thanks — our moderation team will review this post.');
      setReportDetails('');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(null);
    }
  };

  const totalVotes = post.poll.reduce((sum, option) => sum + option.votes_count, 0);

  return (
    <article className="space-y-3">
      <header className="flex items-start gap-3">
        <button
          type="button"
          onClick={() => navigate(`u/${post.author.id}`)}
          aria-label={`View @${post.author.username}'s profile`}
          className="rounded-full"
        >
          <Avatar name={post.author.display_name} url={post.author.avatar_url} size="sm" />
        </button>
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-sm">
            <button
              type="button"
              onClick={() => navigate(`u/${post.author.id}`)}
              className="truncate font-semibold text-slate-900 hover:underline dark:text-white"
            >
              {post.author.display_name}
            </button>
            {post.author.verified && (
              <span
                title="Verified account"
                aria-label="Verified account"
                className="text-electric-blue-500"
              >
                ✓
              </span>
            )}
            <span className="truncate text-slate-500 dark:text-slate-400">
              @{post.author.username}
            </span>
            <span aria-hidden="true" className="text-slate-400">
              ·
            </span>
            <time
              dateTime={post.created_at}
              title={new Date(post.created_at).toLocaleString()}
              className="text-xs text-slate-500 dark:text-slate-400"
            >
              {formatRelativeTime(post.created_at)}
            </time>
            {post.edited_at && (
              <span
                className="text-xs text-slate-400"
                title={new Date(post.edited_at).toLocaleString()}
              >
                · edited
              </span>
            )}
            {post.visibility !== 'public' && (
              <span className="rounded-full border border-slate-300 px-2 py-0.5 text-[10px] font-medium tracking-wide text-slate-500 uppercase dark:border-slate-700 dark:text-slate-400">
                {post.visibility}
              </span>
            )}
          </div>
          {post.location && (
            <p className="text-xs text-slate-500 dark:text-slate-400">📍 {post.location}</p>
          )}
        </div>
        {isOwn && !editing && (
          <div className="flex shrink-0 gap-1">
            <button
              type="button"
              onClick={() => {
                setEditText(post.content);
                setEditing(true);
              }}
              disabled={Boolean(busy) || post.repost_of !== null}
              className="rounded-lg px-2 py-1 text-xs text-slate-500 hover:bg-slate-100 disabled:opacity-40 dark:hover:bg-slate-800"
            >
              Edit
            </button>
            <button
              type="button"
              onClick={handleDelete}
              disabled={Boolean(busy)}
              className="rounded-lg px-2 py-1 text-xs text-red-500 hover:bg-red-500/10 disabled:opacity-40"
            >
              Delete
            </button>
          </div>
        )}
      </header>

      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}
      {reportNotice && (
        <div className="rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-3 text-sm text-emerald-700 dark:text-emerald-300">
          {reportNotice}
        </div>
      )}

      {editing ? (
        <form onSubmit={(event) => void handleSaveEdit(event)} className="space-y-2">
          <textarea
            value={editText}
            onChange={(event) => setEditText(event.target.value)}
            rows={3}
            maxLength={2000}
            aria-label="Edit post content"
            className={inputClass}
          />
          <div className="flex gap-2">
            <button type="submit" disabled={busy !== null} className={btnPrimary}>
              {busy === 'edit' ? 'Saving…' : 'Save changes'}
            </button>
            <button type="button" onClick={() => setEditing(false)} className={btnSecondary}>
              Cancel
            </button>
          </div>
        </form>
      ) : (
        post.content && (
          <p className="text-[15px] leading-relaxed break-words whitespace-pre-wrap text-slate-800 dark:text-slate-100">
            {post.content}
          </p>
        )
      )}

      {post.media.length > 0 && (
        <div
          className={
            post.media.length === 1
              ? 'overflow-hidden rounded-xl'
              : 'grid grid-cols-2 gap-1 overflow-hidden rounded-xl'
          }
        >
          {post.media.map((item) =>
            item.media_type === 'video' ? (
              <video
                key={item.id}
                controls
                preload="metadata"
                poster={item.thumbnail_url ?? undefined}
                src={item.url}
                className="max-h-[480px] w-full bg-black object-contain"
              />
            ) : (
              <img
                key={item.id}
                src={item.url}
                alt={item.alt_text ?? 'Post attachment'}
                loading="lazy"
                className="max-h-[480px] w-full object-cover"
              />
            ),
          )}
        </div>
      )}

      {post.poll.length > 0 && (
        <fieldset className="space-y-2">
          <legend className="sr-only">Poll</legend>
          {post.poll.map((option) => {
            const percent =
              totalVotes > 0 ? Math.round((option.votes_count / totalVotes) * 100) : 0;
            const chosen = post.votedOptionId === option.id;
            return (
              <button
                key={option.id}
                type="button"
                disabled={busy !== null}
                onClick={() => void handleVote(option.id)}
                aria-pressed={chosen}
                className={
                  chosen
                    ? 'relative w-full overflow-hidden rounded-lg border border-electric-blue-500 px-3 py-2 text-left text-sm'
                    : 'relative w-full overflow-hidden rounded-lg border border-slate-200 px-3 py-2 text-left text-sm hover:border-electric-blue-500/60 dark:border-slate-700'
                }
              >
                <span
                  aria-hidden="true"
                  className="absolute inset-y-0 left-0 bg-electric-blue-500/10"
                  style={{ width: `${percent}%` }}
                />
                <span className="relative flex justify-between gap-3">
                  <span>
                    {chosen ? '✓ ' : ''}
                    {option.option_text}
                  </span>
                  <span className="text-slate-500 dark:text-slate-400">{percent}%</span>
                </span>
              </button>
            );
          })}
          <p className="text-xs text-slate-500 dark:text-slate-400">
            {formatCount(totalVotes)} {totalVotes === 1 ? 'vote' : 'votes'} · click an option to
            vote or change your vote
          </p>
        </fieldset>
      )}

      {post.link_url && (
        <a
          href={post.link_url}
          target="_blank"
          rel="noopener noreferrer nofollow"
          className="block overflow-hidden rounded-xl border border-slate-200 transition-colors hover:border-electric-blue-500/50 dark:border-slate-700"
        >
          {post.link_image && (
            <img
              src={post.link_image}
              alt=""
              loading="lazy"
              className="max-h-56 w-full object-cover"
            />
          )}
          <span className="block space-y-1 p-3">
            {post.link_title && <span className="block font-semibold">{post.link_title}</span>}
            {post.link_description && (
              <span className="block text-sm text-slate-500 dark:text-slate-400">
                {post.link_description}
              </span>
            )}
            <span className="block truncate text-xs text-electric-blue-600 dark:text-ice-cyan-400">
              {post.link_url}
            </span>
          </span>
        </a>
      )}

      {post.quoted_post_id !== null && (
        <div className="rounded-xl border border-slate-200/80 p-3 dark:border-slate-700/80">
          {post.quoted ? (
            <QuotedPreview post={post.quoted} />
          ) : (
            <p className="text-sm text-slate-500 dark:text-slate-400">
              Quoted post is no longer available.
            </p>
          )}
        </div>
      )}

      <footer className="flex flex-wrap items-center gap-1 border-t border-slate-200/70 pt-2 text-xs text-slate-500 dark:border-slate-800 dark:text-slate-400">
        <button
          type="button"
          onClick={() => void handleLike()}
          disabled={busy !== null}
          aria-pressed={post.liked}
          aria-label={post.liked ? 'Unlike post' : 'Like post'}
          className={
            post.liked
              ? 'rounded-lg px-2.5 py-1.5 font-medium text-pink-600 hover:bg-pink-500/10 dark:text-pink-400'
              : 'rounded-lg px-2.5 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800'
          }
        >
          {post.liked ? '♥' : '♡'} {formatCount(post.likes_count)}
        </button>
        <button
          type="button"
          onClick={() => navigate(`post/${post.id}`)}
          aria-label="View comments"
          className="rounded-lg px-2.5 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800"
        >
          💬 {formatCount(post.comments_count)}
        </button>
        {!post.repost_of && (
          <button
            type="button"
            onClick={handleRepost}
            disabled={busy !== null}
            aria-label="Repost"
            className="rounded-lg px-2.5 py-1.5 hover:bg-slate-100 disabled:opacity-50 dark:hover:bg-slate-800"
          >
            🔁 {formatCount(post.reposts_count)}
          </button>
        )}
        {onQuote && !post.repost_of && (
          <button
            type="button"
            onClick={() => onQuote(post)}
            aria-label="Quote post"
            className="rounded-lg px-2.5 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800"
          >
            ❝ Quote
          </button>
        )}
        <button
          type="button"
          onClick={() => void handleBookmark()}
          disabled={busy !== null}
          aria-pressed={post.bookmarked}
          aria-label={post.bookmarked ? 'Remove bookmark' : 'Bookmark post'}
          className={
            post.bookmarked
              ? 'rounded-lg px-2.5 py-1.5 font-medium text-electric-blue-600 hover:bg-electric-blue-500/10 dark:text-ice-cyan-400'
              : 'rounded-lg px-2.5 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800'
          }
        >
          🔖 {post.bookmarked ? 'Saved' : 'Save'}
        </button>
        {post.repost_of && (
          <button
            type="button"
            onClick={() => navigate(`post/${post.repost_of ?? post.id}`)}
            className="rounded-lg px-2.5 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800"
          >
            View original
          </button>
        )}
        {!isOwn && (
          <button
            type="button"
            onClick={() => setReportOpen(true)}
            className="ml-auto rounded-lg px-2.5 py-1.5 hover:bg-red-500/10 hover:text-red-500"
          >
            Report
          </button>
        )}
      </footer>

      <Modal open={reportOpen} title="Report post" onClose={() => setReportOpen(false)}>
        <form onSubmit={(event) => void handleReport(event)} className="space-y-3">
          <label className="block text-sm">
            <span className="mb-1 block text-xs font-semibold tracking-wider text-slate-500 uppercase">
              Reason
            </span>
            <select
              value={reportReason}
              onChange={(event) => setReportReason(event.target.value as ReportReason)}
              className={inputClass}
            >
              {REPORT_REASONS.map((reason) => (
                <option key={reason.value} value={reason.value}>
                  {reason.label}
                </option>
              ))}
            </select>
          </label>
          <label className="block text-sm">
            <span className="mb-1 block text-xs font-semibold tracking-wider text-slate-500 uppercase">
              Details (optional)
            </span>
            <textarea
              value={reportDetails}
              onChange={(event) => setReportDetails(event.target.value)}
              maxLength={1000}
              rows={3}
              className={inputClass}
            />
          </label>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setReportOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy !== null} className={btnPrimary}>
              {busy === 'report' ? 'Submitting…' : 'Submit report'}
            </button>
          </div>
        </form>
      </Modal>
    </article>
  );
}

function QuotedPreview({ post }: { readonly post: Post }) {
  return (
    <button
      type="button"
      onClick={() => navigate(`post/${post.id}`)}
      className="block w-full space-y-1 text-left"
    >
      <span className="flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
        <Avatar name={post.author.display_name} url={post.author.avatar_url} size="xs" />
        <span className="font-semibold text-slate-700 dark:text-slate-200">
          {post.author.display_name}
        </span>
        <span>@{post.author.username}</span>
        <span>· {formatRelativeTime(post.created_at)}</span>
      </span>
      {post.content && (
        <span className="line-clamp-4 block text-sm whitespace-pre-wrap text-slate-700 dark:text-slate-200">
          {post.content}
        </span>
      )}
      {post.media[0] && post.media[0].media_type === 'image' && (
        <img
          src={post.media[0].url}
          alt=""
          loading="lazy"
          className="max-h-40 w-full rounded-lg object-cover"
        />
      )}
    </button>
  );
}

export function PostCard(props: PostCardProps) {
  const { post } = props;
  if (post.repost_of) {
    const original = post.repost;
    return (
      <div className="rounded-2xl border border-slate-200/80 bg-white/80 p-4 shadow-sm dark:border-slate-800/80 dark:bg-slate-900/60">
        <p className="mb-2 flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
          <span aria-hidden="true">🔁</span>
          <button
            type="button"
            onClick={() => navigate(`u/${post.author.id}`)}
            className="font-medium hover:underline"
          >
            {post.author.display_name}
          </button>{' '}
          reposted · {formatRelativeTime(post.created_at)}
        </p>
        {original ? (
          <div className="rounded-xl border border-slate-200/80 p-3 dark:border-slate-700/80">
            <PostBody {...props} post={original} />
          </div>
        ) : (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            The original post is no longer available.
          </p>
        )}
      </div>
    );
  }
  return (
    <div className="rounded-2xl border border-slate-200/80 bg-white/80 p-4 shadow-sm dark:border-slate-800/80 dark:bg-slate-900/60">
      <PostBody {...props} />
    </div>
  );
}
