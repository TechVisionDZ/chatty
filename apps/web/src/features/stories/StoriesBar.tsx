import { useCallback, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { Modal } from '@/components/ui/Modal';
import {
  alertClass,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import {
  createStory,
  deleteStory,
  fetchStoryViewers,
  listActiveStories,
  recordStoryView,
  type StoryActor,
  type StoryItem,
} from '@/features/stories/api';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface StoriesBarProps {
  readonly currentUserId: string;
}

export function StoriesBar({ currentUserId }: StoriesBarProps) {
  const [stories, setStories] = useState<readonly StoryItem[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [createOpen, setCreateOpen] = useState(false);
  const [file, setFile] = useState<File | null>(null);
  const [caption, setCaption] = useState('');
  const [privacy, setPrivacy] = useState<'public' | 'followers'>('followers');
  const [busy, setBusy] = useState(false);
  const [active, setActive] = useState<StoryItem | null>(null);
  const [viewers, setViewers] = useState<readonly StoryActor[] | null>(null);

  const load = useCallback(async () => {
    try {
      setStories(await listActiveStories(currentUserId));
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  }, [currentUserId]);

  useAsyncEffect(() => load(), [load]);

  const openStory = async (story: StoryItem) => {
    setActive(story);
    setViewers(null);
    if (!story.seenByMe && story.author_id !== currentUserId) {
      try {
        await recordStoryView(story.id, currentUserId);
        setStories((previous) =>
          previous.map((item) => (item.id === story.id ? { ...item, seenByMe: true } : item)),
        );
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      }
    }
  };

  const handleCreate = async (event: FormEvent) => {
    event.preventDefault();
    if (!file) {
      setError('Choose an image or video for your story.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await createStory(currentUserId, file, caption, privacy);
      setCreateOpen(false);
      setFile(null);
      setCaption('');
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const loadViewers = async (storyId: string) => {
    try {
      setViewers(await fetchStoryViewers(storyId));
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const removeActive = async (story: StoryItem) => {
    if (!window.confirm('Delete this story?')) {
      return;
    }
    try {
      await deleteStory(story.id);
      setActive(null);
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const index = active ? stories.findIndex((item) => item.id === active.id) : -1;

  return (
    <section aria-label="Stories" className="space-y-2">
      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}
      <div className="flex gap-3 overflow-x-auto pb-2">
        <button
          type="button"
          onClick={() => setCreateOpen(true)}
          className="flex w-20 shrink-0 flex-col items-center gap-1.5 rounded-xl border border-dashed border-slate-300 p-2 text-xs text-slate-600 hover:border-electric-blue-500 dark:border-slate-700 dark:text-slate-300"
        >
          <span className="grid h-12 w-12 place-items-center rounded-full bg-gradient-to-tr from-electric-blue-500 to-ice-cyan-500 text-xl text-white">
            +
          </span>
          Your story
        </button>
        {stories.map((story) => (
          <button
            key={story.id}
            type="button"
            onClick={() => void openStory(story)}
            aria-label={`View ${story.author.display_name}'s story`}
            className="flex w-20 shrink-0 flex-col items-center gap-1.5 rounded-xl p-2 text-xs hover:bg-slate-100 dark:hover:bg-slate-800"
          >
            <span
              className={
                story.seenByMe
                  ? 'rounded-full p-0.5 ring-2 ring-slate-300 dark:ring-slate-600'
                  : 'rounded-full bg-gradient-to-tr from-electric-blue-500 to-ice-cyan-500 p-0.5'
              }
            >
              <Avatar name={story.author.display_name} url={story.author.avatar_url} size="md" />
            </span>
            <span className="w-full truncate text-center text-slate-700 dark:text-slate-200">
              {story.author_id === currentUserId ? 'You' : story.author.username}
            </span>
          </button>
        ))}
      </div>

      <Modal open={createOpen} title="Add to your story" onClose={() => setCreateOpen(false)}>
        <form onSubmit={(event) => void handleCreate(event)} className="space-y-3">
          <div>
            <label htmlFor="story-file" className={labelClass}>
              Photo or video (visible for 24 hours)
            </label>
            <input
              id="story-file"
              type="file"
              accept="image/jpeg,image/png,image/webp,video/mp4,video/webm"
              onChange={(event) => setFile(event.target.files?.[0] ?? null)}
              className={inputClass}
            />
          </div>
          <div>
            <label htmlFor="story-caption" className={labelClass}>
              Caption (optional)
            </label>
            <input
              id="story-caption"
              value={caption}
              maxLength={300}
              onChange={(event) => setCaption(event.target.value)}
              className={inputClass}
            />
          </div>
          <div>
            <label htmlFor="story-privacy" className={labelClass}>
              Who can see it
            </label>
            <select
              id="story-privacy"
              value={privacy}
              onChange={(event) => setPrivacy(event.target.value as 'public' | 'followers')}
              className={inputClass}
            >
              <option value="followers">Followers</option>
              <option value="public">Public</option>
            </select>
          </div>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setCreateOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy} className={btnPrimary}>
              {busy ? 'Posting…' : 'Share story'}
            </button>
          </div>
        </form>
      </Modal>

      <Modal open={active !== null} title="Story" onClose={() => setActive(null)}>
        {active && (
          <div className="space-y-3">
            <div className="flex items-center gap-2">
              <Avatar name={active.author.display_name} url={active.author.avatar_url} size="sm" />
              <div className="min-w-0 flex-1">
                <p className="truncate text-sm font-semibold">{active.author.display_name}</p>
                <p className="text-xs text-slate-500">
                  @{active.author.username} · {formatRelativeTime(active.created_at)} ·{' '}
                  {active.privacy}
                </p>
              </div>
            </div>
            {active.media_type === 'video' ? (
              <video
                src={active.url}
                controls
                autoPlay
                className="max-h-[60vh] w-full rounded-xl bg-black object-contain"
              />
            ) : (
              <img
                src={active.url}
                alt={active.caption ?? 'Story'}
                className="max-h-[60vh] w-full rounded-xl object-contain"
              />
            )}
            {active.caption && <p className="text-sm">{active.caption}</p>}
            <p className="text-xs text-slate-500">
              Expires {new Date(active.expires_at).toLocaleString()}
            </p>
            <div className="flex flex-wrap gap-2">
              {index > 0 && (
                <button
                  type="button"
                  onClick={() => {
                    const previous = stories[index - 1];
                    if (previous) {
                      void openStory(previous);
                    }
                  }}
                  className={btnSecondary}
                >
                  ← Previous
                </button>
              )}
              {index >= 0 && index < stories.length - 1 && (
                <button
                  type="button"
                  onClick={() => {
                    const next = stories[index + 1];
                    if (next) {
                      void openStory(next);
                    }
                  }}
                  className={btnSecondary}
                >
                  Next →
                </button>
              )}
              {active.author_id === currentUserId && (
                <>
                  <button
                    type="button"
                    onClick={() => void loadViewers(active.id)}
                    className={btnSecondary}
                  >
                    Who viewed this
                  </button>
                  <button
                    type="button"
                    onClick={() => void removeActive(active)}
                    className="ml-auto rounded-lg px-3 py-2 text-sm text-red-500 hover:bg-red-500/10"
                  >
                    Delete story
                  </button>
                </>
              )}
            </div>
            {viewers && (
              <ul className="space-y-1 text-sm">
                {viewers.length === 0 ? (
                  <li className="text-slate-500">No views recorded yet.</li>
                ) : (
                  viewers.map((viewer) => (
                    <li key={viewer.id} className="flex items-center gap-2">
                      <Avatar name={viewer.display_name} url={viewer.avatar_url} size="xs" />
                      {viewer.display_name}{' '}
                      <span className="text-slate-500">@{viewer.username}</span>
                    </li>
                  ))
                )}
              </ul>
            )}
          </div>
        )}
      </Modal>
    </section>
  );
}
