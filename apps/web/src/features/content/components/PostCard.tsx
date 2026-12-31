import { useEffect, useState, type FormEvent } from 'react';

import { ShareToChatButton } from '@/components/ShareToChatButton';
import { Avatar } from '@/components/ui/Avatar';
import { VipBadge, VerifiedMark } from '@/components/ui/Brand';
import { Modal } from '@/components/ui/Modal';
import { alertClass, btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import { listMyCommunities, type CommunitySummary } from '@/features/communities/api';
import {
  createPost,
  deletePost,
  recordPostShare,
  setBookmark,
  setPostArchived,
  setPostHidden,
  revealAnonymousAuthor,
  setPostReaction,
  updatePostContent,
  votePoll,
} from '@/features/content/api';
import {
  EMPTY_POST_INPUT,
  REACTION_TYPES,
  type Post,
  type ReactionType,
} from '@/features/content/types';
import { fetchMyPages, type PageRecord } from '@/features/pages/api';
import { fetchMyRoles } from '@/features/profile/api';
import { REPORT_REASONS, reportContent, type ReportReason } from '@/features/moderation/api';
import { recordContentFeedback, type FeedbackType } from '@/features/recommendations/api';
import { errorMessage, formatCount, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';

import { HashtagText } from './HashtagText';

interface PostCardProps {
  readonly post: Post;
  readonly currentUserId: string;
  readonly onChanged: () => Promise<void> | void;
  readonly onQuote?: ((post: Post) => void) | undefined;
  readonly canManage?: boolean | undefined;
  readonly reason?: string | null | undefined;
  readonly onFeedback?: ((post: Post, feedback: FeedbackType) => void) | undefined;
}

function PostBody({
  post,
  currentUserId,
  onChanged,
  onQuote,
  canManage,
  reason,
  onFeedback,
}: PostCardProps) {
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState(false);
  const [editText, setEditText] = useState(post.content);
  const [reportOpen, setReportOpen] = useState(false);
  const [reportReason, setReportReason] = useState<ReportReason>('spam');
  const [reportDetails, setReportDetails] = useState('');
  const [reportNotice, setReportNotice] = useState<string | null>(null);
  const [reactionOpen, setReactionOpen] = useState(false);
  const [shareOpen, setShareOpen] = useState(false);
  const [shareNotice, setShareNotice] = useState<string | null>(null);
  const [myPages, setMyPages] = useState<readonly PageRecord[]>([]);
  const [myCommunities, setMyCommunities] = useState<readonly CommunitySummary[]>([]);
  const [sharePageId, setSharePageId] = useState('');
  const [shareCommunityId, setShareCommunityId] = useState('');

  const isOwn = post.author_id === currentUserId || Boolean(canManage);
  const [canModerate, setCanModerate] = useState(false);
  const [revealedAuthor, setRevealedAuthor] = useState<{
    author_id: string;
    username: string;
    display_name: string;
    avatar_url: string | null;
  } | null>(null);

  useEffect(() => {
    fetchMyRoles(currentUserId)
      .then((roles) => setCanModerate(roles.isModerator))
      .catch(() => undefined);
  }, [currentUserId]);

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

  const react = (type: ReactionType) => {
    const next = post.myReaction === type ? null : type;
    void run('reaction', () => setPostReaction(post.id, currentUserId, next));
    setReactionOpen(false);
  };

  const openShare = () => {
    setShareOpen(true);
    setShareNotice(null);
    void Promise.all([
      fetchMyPages(currentUserId).catch(() => [] as PageRecord[]),
      listMyCommunities(currentUserId).catch(() => [] as CommunitySummary[]),
    ]).then(([pages, communities]) => {
      setMyPages(pages);
      setMyCommunities(communities);
      setSharePageId(pages[0]?.id ?? '');
      setShareCommunityId(communities[0]?.id ?? '');
    });
  };

  const shareToFeed = () => {
    void run('share', async () => {
      await createPost({ ...EMPTY_POST_INPUT, visibility: 'public', quotedPostId: post.id });
      await recordPostShare(post.id, currentUserId, 'feed', null);
      setShareNotice('Shared to your feed.');
    });
  };

  const shareToCommunity = () => {
    if (!shareCommunityId) {
      return;
    }
    void run('share', async () => {
      await createPost({
        ...EMPTY_POST_INPUT,
        visibility: 'community',
        communityId: shareCommunityId,
        quotedPostId: post.id,
      });
      await recordPostShare(post.id, currentUserId, 'community', shareCommunityId);
      setShareNotice('Shared to the community.');
    });
  };

  const shareToPage = () => {
    if (!sharePageId) {
      return;
    }
    void run('share', async () => {
      await recordPostShare(post.id, currentUserId, 'page', sharePageId);
      setShareNotice('Shared to the page.');
    });
  };

  const copyShareLink = async () => {
    const url = `${window.location.origin}${window.location.pathname}#/post/${post.id}`;
    try {
      await navigator.clipboard.writeText(url);
      await recordPostShare(post.id, currentUserId, 'link', null);
      setShareNotice('Link copied.');
    } catch {
      setShareNotice(url);
    }
  };

  const handleHide = () => void run('hide', () => setPostHidden(post.id, true));

  const handleFeedback = async (feedback: FeedbackType) => {
    setBusy(`feedback-${feedback}`);
    setError(null);
    try {
      await recordContentFeedback({
        feedback,
        postId: feedback === 'hide_author' ? null : post.id,
        authorId: feedback === 'hide_author' ? post.author.id : null,
      });
      setReportNotice(
        feedback === 'hide_author'
          ? 'You will see fewer posts from this account.'
          : feedback === 'hide_topic'
            ? 'You will see fewer posts on this topic.'
            : 'Feedback saved. Your feed will adjust.',
      );
      onFeedback?.(post, feedback);
      await onChanged();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(null);
    }
  };
  const handleArchive = () => void run('archive', () => setPostArchived(post.id, true));
  const handleRestore = () => void run('restore', () => setPostArchived(post.id, false));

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

  const isAnonymous = post.is_anonymous;

  return (
    <article className="space-y-3">
      <header className="flex items-start gap-3">
        {isAnonymous ? (
          <span
            aria-label="Anonymous member"
            className="grid size-9 shrink-0 place-items-center rounded-full bg-slate-200 text-base dark:bg-slate-700"
          >
            🕶️
          </span>
        ) : (
          <button
            type="button"
            onClick={() => navigate(`u/${post.author.id}`)}
            aria-label={`View @${post.author.username}'s profile`}
            className="rounded-full"
          >
            <Avatar name={post.author.display_name} url={post.author.avatar_url} size="sm" />
          </button>
        )}
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-sm">
            {isAnonymous ? (
              <>
                <span className="truncate font-semibold text-slate-700 dark:text-slate-200">
                  Anonymous member
                </span>
                {canModerate && !revealedAuthor && (
                  <button
                    type="button"
                    className="text-xs text-electric-blue-600 hover:underline"
                    onClick={() =>
                      void revealAnonymousAuthor(post.id)
                        .then((author) => setRevealedAuthor(author))
                        .catch((cause) => setError(errorMessage(cause)))
                    }
                  >
                    Reveal author
                  </button>
                )}
                {revealedAuthor && (
                  <span className="text-xs text-slate-500">
                    ({revealedAuthor.display_name} @{revealedAuthor.username})
                  </span>
                )}
              </>
            ) : (
              <>
                <button
                  type="button"
                  onClick={() => navigate(`u/${post.author.id}`)}
                  className="truncate font-semibold text-slate-900 hover:underline dark:text-white"
                >
                  {post.author.display_name}
                </button>
                {post.author.is_vip ? <VipBadge /> : post.author.verified && <VerifiedMark />}
                <span className="truncate text-slate-500 dark:text-slate-400">
                  @{post.author.username}
                </span>
              </>
            )}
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
          {reason && (
            <p className="text-xs text-electric-blue-600 dark:text-ice-cyan-400">✨ {reason}</p>
          )}
        </div>
        {isOwn && !editing && (
          <div className="flex shrink-0 flex-wrap justify-end gap-1">
            {post.is_archived ? (
              <button
                type="button"
                onClick={() => void handleRestore()}
                disabled={Boolean(busy)}
                className="rounded-lg px-2 py-1 text-xs text-electric-blue-600 hover:bg-electric-blue-500/10 disabled:opacity-40"
              >
                Restore
              </button>
            ) : (
              <>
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
                  onClick={() => void handleHide()}
                  disabled={Boolean(busy)}
                  className="rounded-lg px-2 py-1 text-xs text-slate-500 hover:bg-slate-100 disabled:opacity-40 dark:hover:bg-slate-800"
                >
                  Hide
                </button>
                <button
                  type="button"
                  onClick={() => void handleArchive()}
                  disabled={Boolean(busy)}
                  className="rounded-lg px-2 py-1 text-xs text-slate-500 hover:bg-slate-100 disabled:opacity-40 dark:hover:bg-slate-800"
                >
                  Archive
                </button>
              </>
            )}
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
      {shareNotice && (
        <div
          role="status"
          className="rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-3 text-sm text-emerald-700 dark:text-emerald-300"
        >
          {shareNotice}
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
            <HashtagText text={post.content} />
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

      <footer className="relative flex flex-wrap items-center gap-1 border-t border-slate-200/70 pt-2 text-xs text-slate-500 dark:border-slate-800 dark:text-slate-400">
        <div className="relative">
          <button
            type="button"
            onClick={() => setReactionOpen((value) => !value)}
            disabled={busy !== null}
            aria-expanded={reactionOpen}
            aria-label="React to post"
            className={
              post.myReaction
                ? 'rounded-lg px-2.5 py-1.5 font-medium text-electric-blue-600 hover:bg-electric-blue-500/10 dark:text-ice-cyan-400'
                : 'rounded-lg px-2.5 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800'
            }
          >
            {post.myReaction
              ? REACTION_TYPES.find((item) => item.type === post.myReaction)?.emoji
              : '😊'}{' '}
            React
          </button>
          {reactionOpen && (
            <div
              role="menu"
              aria-label="Reaction picker"
              className="absolute bottom-full left-0 z-20 mb-1 flex gap-1 rounded-xl border border-slate-200 bg-white p-1.5 shadow-lg dark:border-slate-700 dark:bg-slate-900"
            >
              {REACTION_TYPES.map((item) => (
                <button
                  key={item.type}
                  type="button"
                  role="menuitem"
                  title={item.label}
                  aria-label={`React with ${item.label}`}
                  aria-pressed={post.myReaction === item.type}
                  onClick={() => react(item.type)}
                  className={
                    post.myReaction === item.type
                      ? 'rounded-lg bg-electric-blue-500/15 p-1.5 text-base'
                      : 'rounded-lg p-1.5 text-base hover:bg-slate-100 dark:hover:bg-slate-800'
                  }
                >
                  {item.emoji}
                </button>
              ))}
            </div>
          )}
        </div>
        {post.reactions.map((reaction) => {
          const meta = REACTION_TYPES.find((item) => item.type === reaction.type);
          return (
            <button
              key={reaction.type}
              type="button"
              onClick={() => react(reaction.type)}
              aria-label={`${meta?.label ?? reaction.type}: ${reaction.count}`}
              className="rounded-lg px-2 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800"
            >
              {meta?.emoji} {formatCount(reaction.count)}
            </button>
          );
        })}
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
        {!post.repost_of && (
          <button
            type="button"
            onClick={openShare}
            aria-label="Share post"
            className="rounded-lg px-2.5 py-1.5 hover:bg-slate-100 dark:hover:bg-slate-800"
          >
            📤 Share {post.shares_count > 0 ? formatCount(post.shares_count) : ''}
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

      {!isOwn && (
        <div
          className="flex flex-wrap items-center gap-1 border-t border-slate-200/70 pt-2 text-[11px] text-slate-500 dark:border-slate-800 dark:text-slate-400"
          role="group"
          aria-label="Tune your feed"
        >
          <span className="mr-1 font-medium">Tune feed:</span>
          <button
            type="button"
            disabled={busy !== null}
            onClick={() => void handleFeedback('not_interested')}
            className="rounded-lg px-2 py-1 hover:bg-slate-100 disabled:opacity-50 dark:hover:bg-slate-800"
          >
            Not interested
          </button>
          <button
            type="button"
            disabled={busy !== null}
            onClick={() => void handleFeedback('show_less')}
            className="rounded-lg px-2 py-1 hover:bg-slate-100 disabled:opacity-50 dark:hover:bg-slate-800"
          >
            Show less like this
          </button>
          <button
            type="button"
            disabled={busy !== null}
            onClick={() => void handleFeedback('hide_post')}
            className="rounded-lg px-2 py-1 hover:bg-slate-100 disabled:opacity-50 dark:hover:bg-slate-800"
          >
            Hide this post
          </button>
          {!post.is_anonymous && (
            <button
              type="button"
              disabled={busy !== null}
              onClick={() => void handleFeedback('hide_author')}
              className="rounded-lg px-2 py-1 hover:bg-slate-100 disabled:opacity-50 dark:hover:bg-slate-800"
            >
              Hide content from this account
            </button>
          )}
          <button
            type="button"
            disabled={busy !== null}
            onClick={() => void handleFeedback('hide_topic')}
            className="rounded-lg px-2 py-1 hover:bg-slate-100 disabled:opacity-50 dark:hover:bg-slate-800"
          >
            Hide this topic
          </button>
        </div>
      )}

      <Modal open={shareOpen} title="Share post" onClose={() => setShareOpen(false)}>
        <div className="space-y-3 text-sm">
          <button
            type="button"
            onClick={shareToFeed}
            disabled={busy !== null}
            className={btnSecondary}
          >
            Share to my feed
          </button>
          {myCommunities.length > 0 && (
            <div className="flex gap-2">
              <select
                value={shareCommunityId}
                onChange={(event) => setShareCommunityId(event.target.value)}
                aria-label="Community to share to"
                className={inputClass}
              >
                {myCommunities.map((community) => (
                  <option key={community.id} value={community.id}>
                    {community.name}
                  </option>
                ))}
              </select>
              <button
                type="button"
                onClick={shareToCommunity}
                disabled={busy !== null}
                className={btnSecondary}
              >
                Share
              </button>
            </div>
          )}
          {myPages.length > 0 && (
            <div className="flex gap-2">
              <select
                value={sharePageId}
                onChange={(event) => setSharePageId(event.target.value)}
                aria-label="Page to share to"
                className={inputClass}
              >
                {myPages.map((page) => (
                  <option key={page.id} value={page.id}>
                    {page.name}
                  </option>
                ))}
              </select>
              <button
                type="button"
                onClick={shareToPage}
                disabled={busy !== null}
                className={btnSecondary}
              >
                Share
              </button>
            </div>
          )}
          <button type="button" onClick={() => void copyShareLink()} className={btnSecondary}>
            Copy link
          </button>
          <ShareToChatButton
            currentUserId={currentUserId}
            sharedType="post"
            sharedId={post.id}
            className={`${btnSecondary} w-full`}
          />
        </div>
      </Modal>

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
          <HashtagText text={post.content} />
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
