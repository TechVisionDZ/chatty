import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react';

import { ShareToChatButton } from '@/components/ShareToChatButton';
import { Avatar } from '@/components/ui/Avatar';
import { Modal } from '@/components/ui/Modal';
import {
  alertClass,
  btnDanger,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import { reportContent } from '@/features/moderation/api';
import { fetchFollowStatus } from '@/features/profile/api';
import { copyShareLink } from '@/features/relationships/share';
import {
  addShortComment,
  deleteShort,
  deleteShortComment,
  fetchShortComments,
  fetchShortsFeed,
  recordShortView,
  toggleShortLike,
  uploadShortVideo,
  type ShortComment,
  type ShortItem,
} from '@/features/shorts/api';
import { followUser, unfollowUser } from '@/features/social/api';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface ShortsPageProps {
  readonly currentUserId: string;
  readonly focusShortId?: string | null;
  readonly hashtag?: string | null;
}

const SHORT_REASONS = [
  ['spam', 'Spam'],
  ['inappropriate_content', 'Inappropriate Content'],
  ['harassment', 'Harassment or Bullying'],
  ['violence', 'Violence or Threats'],
  ['fake_account', 'Fake Account'],
  ['scam', 'Scam or Fraud'],
  ['ip_violation', 'Intellectual Property Violation'],
  ['other', 'Other'],
] as const;

export function ShortsPage({ currentUserId, focusShortId, hashtag }: ShortsPageProps) {
  const [shorts, setShorts] = useState<readonly ShortItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [activeIndex, setActiveIndex] = useState(0);
  const [muted, setMuted] = useState(false);
  const [commentsFor, setCommentsFor] = useState<ShortItem | null>(null);
  const [comments, setComments] = useState<readonly ShortComment[]>([]);
  const [commentText, setCommentText] = useState('');
  const [uploadOpen, setUploadOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [videoFile, setVideoFile] = useState<File | null>(null);
  const [thumbFile, setThumbFile] = useState<File | null>(null);
  const [caption, setCaption] = useState('');
  const [reportFor, setReportFor] = useState<ShortItem | null>(null);
  const [reportReason, setReportReason] = useState<string>('inappropriate_content');
  const [reportDetails, setReportDetails] = useState('');
  const [followStates, setFollowStates] = useState<Record<string, string>>({});
  const [cursor, setCursor] = useState<string | null>(null);
  const [hasMore, setHasMore] = useState(false);
  const containerRef = useRef<HTMLDivElement | null>(null);

  const load = useCallback(
    async (append = false, nextCursor: string | null = null) => {
      if (!append) {
        setLoading(true);
      }
      try {
        const rows = await fetchShortsFeed({
          limit: 10,
          cursor: nextCursor,
          hashtag: hashtag ?? null,
        });
        setShorts((prev) => (append ? [...prev, ...rows] : rows));
        setCursor(rows.at(-1)?.created_at ?? null);
        setHasMore(rows.length === 10);
        setError(null);
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      } finally {
        setLoading(false);
      }
    },
    [hashtag],
  );

  useAsyncEffect(() => load(false, null), [load]);

  useEffect(() => {
    if (!focusShortId || shorts.length === 0) {
      return;
    }
    const index = shorts.findIndex((item) => item.id === focusShortId);
    if (index >= 0) {
      const timer = window.setTimeout(() => {
        setActiveIndex(index);
        const node = document.getElementById(`short-${focusShortId}`);
        node?.scrollIntoView({ behavior: 'smooth', block: 'start' });
      }, 0);
      return () => window.clearTimeout(timer);
    }
    return undefined;
  }, [focusShortId, shorts]);

  useEffect(() => {
    if (!containerRef.current) {
      return;
    }
    const root = containerRef.current;
    const cards = Array.from(root.querySelectorAll<HTMLElement>('[data-short-index]'));
    if (cards.length === 0) {
      return;
    }
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting && entry.intersectionRatio >= 0.55) {
            const index = Number(entry.target.getAttribute('data-short-index'));
            if (!Number.isNaN(index)) {
              setActiveIndex(index);
            }
          }
        }
      },
      { root, threshold: [0.55, 0.8] },
    );
    cards.forEach((card) => observer.observe(card));
    return () => observer.disconnect();
  }, [shorts.length]);

  useEffect(() => {
    const root = containerRef.current;
    if (!root) {
      return;
    }
    const syncPlayback = () => {
      const videos = Array.from(root.querySelectorAll<HTMLVideoElement>('video'));
      videos.forEach((video, index) => {
        video.muted = muted || index !== activeIndex;
        if (index === activeIndex && !document.hidden) {
          const playResult = video.play();
          if (playResult && typeof playResult.catch === 'function') {
            playResult.catch(() => undefined);
          }
        } else {
          video.pause();
        }
      });
    };
    syncPlayback();
    document.addEventListener('visibilitychange', syncPlayback);
    return () => document.removeEventListener('visibilitychange', syncPlayback);
  }, [activeIndex, shorts.length, muted]);

  useEffect(() => {
    const active = shorts[activeIndex];
    if (!active) {
      return;
    }
    const timer = window.setTimeout(() => {
      void recordShortView(active.id, false).catch(() => undefined);
    }, 900);
    return () => window.clearTimeout(timer);
  }, [activeIndex, shorts]);

  useEffect(() => {
    const active = shorts[activeIndex];
    if (!active || active.author_id === currentUserId) {
      return;
    }
    let cancelled = false;
    fetchFollowStatus(currentUserId, active.author_id)
      .then((status) => {
        if (!cancelled) {
          setFollowStates((prev) => ({ ...prev, [active.author_id]: status }));
        }
      })
      .catch(() => undefined);
    return () => {
      cancelled = true;
    };
  }, [activeIndex, shorts, currentUserId]);

  const active = shorts[activeIndex];

  useEffect(() => {
    if (!active || activeIndex < shorts.length - 2 || !hasMore || loading) {
      return;
    }
    const timer = window.setTimeout(() => {
      void load(true, cursor);
    }, 0);
    return () => window.clearTimeout(timer);
  }, [activeIndex, shorts.length, hasMore, loading, cursor, load, active]);

  const handleLike = async (short: ShortItem) => {
    try {
      const liked = await toggleShortLike(short.id);
      setShorts((prev) =>
        prev.map((row) =>
          row.id === short.id
            ? {
                ...row,
                liked_by_me: liked,
                likes_count: Math.max(0, row.likes_count + (liked ? 1 : -1)),
              }
            : row,
        ),
      );
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const handleFollow = async (short: ShortItem) => {
    const current = followStates[short.author_id] ?? 'none';
    try {
      if (current === 'accepted') {
        await unfollowUser(short.author_id);
        setFollowStates((prev) => ({ ...prev, [short.author_id]: 'none' }));
      } else {
        const status = await followUser(short.author_id);
        setFollowStates((prev) => ({ ...prev, [short.author_id]: status }));
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const openComments = async (short: ShortItem) => {
    setCommentsFor(short);
    setCommentText('');
    try {
      setComments(await fetchShortComments(short.id));
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const submitComment = async (event: FormEvent) => {
    event.preventDefault();
    if (!commentsFor || !commentText.trim()) {
      return;
    }
    setBusy(true);
    try {
      await addShortComment(commentsFor.id, commentText);
      setCommentText('');
      setComments(await fetchShortComments(commentsFor.id));
      setShorts((prev) =>
        prev.map((row) =>
          row.id === commentsFor.id ? { ...row, comments_count: row.comments_count + 1 } : row,
        ),
      );
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleDeleteComment = async (commentId: string) => {
    try {
      await deleteShortComment(commentId);
      if (commentsFor) {
        setComments(await fetchShortComments(commentsFor.id));
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const handleUpload = async (event: FormEvent) => {
    event.preventDefault();
    if (!videoFile) {
      setError('Select a video file first.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await uploadShortVideo(currentUserId, videoFile, thumbFile, caption);
      setUploadOpen(false);
      setVideoFile(null);
      setThumbFile(null);
      setCaption('');
      setNotice('Short published.');
      await load(false, null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async (short: ShortItem) => {
    if (!window.confirm('Delete this short permanently?')) {
      return;
    }
    try {
      await deleteShort(short.id);
      setShorts((prev) => prev.filter((row) => row.id !== short.id));
      setNotice('Short deleted.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const handleShare = async (short: ShortItem) => {
    try {
      const url = await copyShareLink({ kind: 'short', id: short.id });
      setNotice(`Link copied: ${url}`);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const submitReport = async (event: FormEvent) => {
    event.preventDefault();
    if (!reportFor) {
      return;
    }
    setBusy(true);
    try {
      await reportContent('short', reportFor.id, reportReason as never, reportDetails || null);
      setReportFor(null);
      setReportDetails('');
      setNotice('Report submitted for review.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Shorts</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Vertical short videos from the Chatty community.
          </p>
        </div>
        <button type="button" onClick={() => setUploadOpen(true)} className={btnPrimary}>
          Upload short
        </button>
      </div>

      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}
      {notice && (
        <div
          role="status"
          className="rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-3 text-sm text-emerald-700 dark:text-emerald-300"
        >
          {notice}
        </div>
      )}

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading shorts…
        </p>
      ) : shorts.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700">
          No shorts yet. Upload the first one!
        </div>
      ) : (
        <div
          ref={containerRef}
          className="h-[72vh] snap-y snap-mandatory space-y-3 overflow-y-auto rounded-2xl"
        >
          {shorts.map((short, index) => (
            <article
              key={short.id}
              id={`short-${short.id}`}
              data-short-index={index}
              className="relative flex h-[72vh] snap-start flex-col justify-end overflow-hidden rounded-2xl bg-black"
            >
              <video
                src={short.video_url}
                poster={short.thumbnail_url ?? undefined}
                className="absolute inset-0 h-full w-full object-contain"
                autoPlay={index === activeIndex}
                loop
                muted={index !== activeIndex}
                playsInline
                controls={false}
                onClick={(event) => {
                  const video = event.currentTarget;
                  if (video.paused) {
                    void video.play();
                  } else {
                    video.pause();
                  }
                }}
              />
              <div className="relative z-10 space-y-2 bg-gradient-to-t from-black/85 via-black/40 to-transparent p-4 pt-16 text-white">
                <div className="flex items-center gap-2">
                  <Avatar
                    name={short.author_display_name}
                    url={short.author_avatar_url}
                    size="sm"
                  />
                  <button
                    type="button"
                    onClick={() => navigate(`u/${short.author_id}`)}
                    className="text-sm font-semibold hover:underline"
                  >
                    {short.author_display_name}
                    {short.author_verified && <span className="ml-1 text-sky-300">✓</span>}
                  </button>
                  {short.author_id !== currentUserId && (
                    <button
                      type="button"
                      onClick={() => void handleFollow(short)}
                      className="ml-auto rounded-full border border-white/40 px-3 py-1 text-xs font-medium"
                    >
                      {followStates[short.author_id] === 'accepted'
                        ? 'Following'
                        : followStates[short.author_id] === 'pending'
                          ? 'Requested'
                          : 'Follow'}
                    </button>
                  )}
                </div>
                {short.caption && <p className="text-sm whitespace-pre-wrap">{short.caption}</p>}
                <div className="flex flex-wrap gap-1">
                  {(short.hashtags ?? []).map((tag) => (
                    <button
                      key={tag}
                      type="button"
                      onClick={() => navigate(`hashtag/${encodeURIComponent(tag)}`)}
                      className="rounded-full bg-white/15 px-2 py-0.5 text-xs hover:bg-white/25"
                    >
                      #{tag}
                    </button>
                  ))}
                </div>
                <div className="flex flex-wrap items-center gap-3 pt-1 text-xs">
                  <button
                    type="button"
                    onClick={() => void handleLike(short)}
                    className="rounded-full bg-white/15 px-3 py-1.5"
                  >
                    {short.liked_by_me ? '♥' : '♡'} {short.likes_count}
                  </button>
                  <button
                    type="button"
                    onClick={() => void openComments(short)}
                    className="rounded-full bg-white/15 px-3 py-1.5"
                  >
                    💬 {short.comments_count}
                  </button>
                  <button
                    type="button"
                    onClick={() => void handleShare(short)}
                    className="rounded-full bg-white/15 px-3 py-1.5"
                  >
                    ↗ {short.shares_count}
                  </button>
                  <ShareToChatButton
                    currentUserId={currentUserId}
                    sharedType="short"
                    sharedId={short.id}
                    className="rounded-full bg-white/15 px-3 py-1.5 text-white"
                    label="Send in chat"
                  />
                  <button
                    type="button"
                    onClick={() => setMuted((value) => !value)}
                    className="rounded-full bg-white/15 px-3 py-1.5"
                    aria-label={muted ? 'Unmute active short' : 'Mute active short'}
                  >
                    {muted ? 'Unmute' : 'Mute'}
                  </button>
                  <span className="text-white/70">👁 {short.views_count}</span>
                  <span className="text-white/60">{formatRelativeTime(short.created_at)}</span>
                  <button
                    type="button"
                    onClick={() => {
                      setReportReason('inappropriate_content');
                      setReportFor(short);
                    }}
                    className="ml-auto text-white/70 underline"
                  >
                    Report
                  </button>
                  {short.author_id === currentUserId && (
                    <button
                      type="button"
                      onClick={() => void handleDelete(short)}
                      className="text-red-300 underline"
                    >
                      Delete
                    </button>
                  )}
                </div>
              </div>
            </article>
          ))}
        </div>
      )}

      {uploadOpen && (
        <Modal open title="Upload a short" onClose={() => setUploadOpen(false)}>
          <form onSubmit={handleUpload} className="space-y-3">
            <label className="block">
              <span className={labelClass}>Video (MP4, WebM or MOV, up to 100 MB)</span>
              <input
                type="file"
                accept="video/mp4,video/webm,video/quicktime"
                onChange={(event) => setVideoFile(event.target.files?.[0] ?? null)}
                className={inputClass}
                required
              />
            </label>
            <label className="block">
              <span className={labelClass}>Thumbnail (optional)</span>
              <input
                type="file"
                accept="image/*"
                onChange={(event) => setThumbFile(event.target.files?.[0] ?? null)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Caption and hashtags</span>
              <textarea
                value={caption}
                onChange={(event) => setCaption(event.target.value)}
                maxLength={2200}
                rows={3}
                className={inputClass}
                placeholder="Describe your short with #hashtags"
              />
            </label>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={() => setUploadOpen(false)} className={btnSecondary}>
                Cancel
              </button>
              <button type="submit" disabled={busy} className={btnPrimary}>
                {busy ? 'Uploading…' : 'Publish short'}
              </button>
            </div>
          </form>
        </Modal>
      )}

      {commentsFor && (
        <Modal
          open
          title={`Comments (${commentsFor.comments_count})`}
          onClose={() => setCommentsFor(null)}
        >
          <div className="max-h-80 space-y-2 overflow-y-auto">
            {comments.length === 0 ? (
              <p className="text-sm text-slate-500">No comments yet.</p>
            ) : (
              comments.map((comment) => (
                <div
                  key={comment.id}
                  className="rounded-xl border border-slate-200/80 p-2 dark:border-slate-800"
                >
                  <div className="flex items-center gap-2">
                    <Avatar
                      name={comment.author_display_name}
                      url={comment.author_avatar_url}
                      size="sm"
                    />
                    <button
                      type="button"
                      onClick={() => {
                        setCommentsFor(null);
                        navigate(`u/${comment.author_id}`);
                      }}
                      className="text-xs font-semibold hover:underline"
                    >
                      {comment.author_display_name}
                    </button>
                    <span className="text-xs text-slate-400">
                      {formatRelativeTime(comment.created_at)}
                    </span>
                    {comment.author_id === currentUserId && (
                      <button
                        type="button"
                        onClick={() => void handleDeleteComment(comment.id)}
                        className="ml-auto text-xs text-red-500 underline"
                      >
                        Delete
                      </button>
                    )}
                  </div>
                  <p className="mt-1 text-sm">{comment.content}</p>
                </div>
              ))
            )}
          </div>
          <form onSubmit={submitComment} className="mt-3 flex gap-2">
            <input
              value={commentText}
              onChange={(event) => setCommentText(event.target.value)}
              placeholder="Add a comment…"
              maxLength={1000}
              className={inputClass}
            />
            <button type="submit" disabled={busy} className={btnPrimary}>
              Post
            </button>
          </form>
        </Modal>
      )}

      {reportFor && (
        <Modal open title="Report short" onClose={() => setReportFor(null)}>
          <form onSubmit={submitReport} className="space-y-3">
            <label className="block">
              <span className={labelClass}>Reason</span>
              <select
                value={reportReason}
                onChange={(event) => setReportReason(event.target.value)}
                className={inputClass}
              >
                {SHORT_REASONS.map(([value, label]) => (
                  <option key={value} value={value}>
                    {label}
                  </option>
                ))}
              </select>
            </label>
            <label className="block">
              <span className={labelClass}>Additional details (optional)</span>
              <textarea
                value={reportDetails}
                onChange={(event) => setReportDetails(event.target.value)}
                maxLength={1000}
                rows={3}
                className={inputClass}
              />
            </label>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={() => setReportFor(null)} className={btnSecondary}>
                Cancel
              </button>
              <button type="submit" disabled={busy} className={btnDanger}>
                Submit report
              </button>
            </div>
          </form>
        </Modal>
      )}
    </div>
  );
}
