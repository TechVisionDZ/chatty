import { useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { alertClass, btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import { createPost, toMediaDraft, uploadPublicMedia } from '@/features/content/api';
import {
  EMPTY_POST_INPUT,
  type CreatePostInput,
  type MediaDraft,
  type Post,
  type PostVisibility,
} from '@/features/content/types';
import { errorMessage, formatRelativeTime } from '@/lib/format';

interface PostComposerProps {
  readonly currentUserId: string;
  readonly displayName: string;
  readonly avatarUrl: string | null;
  readonly communityId: string | null;
  readonly pageId?: string | null | undefined;
  readonly quotedPost: Post | null;
  readonly onCreated: () => Promise<void> | void;
  readonly onCancelQuote?: (() => void) | undefined;
  readonly initialVisibility?: PostVisibility | undefined;
}

const MAX_MEDIA = 4;

export function PostComposer({
  currentUserId,
  displayName,
  avatarUrl,
  communityId,
  pageId = null,
  quotedPost,
  onCreated,
  onCancelQuote,
  initialVisibility,
}: PostComposerProps) {
  const [content, setContent] = useState('');
  const [visibility, setVisibility] = useState<PostVisibility>(
    communityId ? 'community' : (initialVisibility ?? 'public'),
  );
  const [files, setFiles] = useState<File[]>([]);
  const [altText, setAltText] = useState('');
  const [pollEnabled, setPollEnabled] = useState(false);
  const [pollOptions, setPollOptions] = useState<string[]>(['', '']);
  const [location, setLocation] = useState('');
  const [linkUrl, setLinkUrl] = useState('');
  const [linkTitle, setLinkTitle] = useState('');
  const [linkDescription, setLinkDescription] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [anonymous, setAnonymous] = useState(false);

  const chooseFiles = (selected: FileList | null) => {
    if (!selected) {
      return;
    }
    const next = [...files, ...Array.from(selected)].slice(0, MAX_MEDIA);
    const videoCount = next.filter((file) => file.type.startsWith('video/')).length;
    if (videoCount > 1 || (videoCount === 1 && next.length > 1)) {
      setError('Attach either up to 4 images, or a single video on its own.');
      return;
    }
    const oversized = next.find(
      (file) => file.size > (file.type.startsWith('video/') ? 50 * 1024 * 1024 : 10 * 1024 * 1024),
    );
    if (oversized) {
      setError(
        `${oversized.name} exceeds the ${oversized.type.startsWith('video/') ? '50 MB video' : '10 MB image'} limit.`,
      );
      return;
    }
    setError(null);
    setFiles(next);
  };

  const reset = () => {
    setContent('');
    setFiles([]);
    setAltText('');
    setPollEnabled(false);
    setPollOptions(['', '']);
    setLocation('');
    setLinkUrl('');
    setLinkTitle('');
    setLinkDescription('');
    setVisibility(communityId ? 'community' : 'public');
    setAnonymous(false);
  };

  const handleSubmit = async (event: FormEvent) => {
    event.preventDefault();
    setError(null);

    const trimmed = content.trim();
    const pollValues =
      pollEnabled && !pageId ? pollOptions.map((value) => value.trim()).filter(Boolean) : [];
    if (!trimmed && files.length === 0 && pollValues.length === 0 && !quotedPost) {
      setError('Write something, attach media, add a poll or quote a post.');
      return;
    }
    if (pollEnabled) {
      if (files.length > 0 || quotedPost) {
        setError('Polls cannot be combined with media or a quoted post.');
        return;
      }
      if (pollValues.length < 2) {
        setError('Add at least two poll options.');
        return;
      }
    }
    if (linkUrl.trim() && !/^https?:\/\/\S+$/i.test(linkUrl.trim())) {
      setError('Link must start with http:// or https://');
      return;
    }

    setBusy(true);
    try {
      const media: MediaDraft[] = [];
      for (const file of files) {
        const isVideo = file.type.startsWith('video/');
        const uploaded = await uploadPublicMedia(
          isVideo ? 'post-videos' : 'posts',
          currentUserId,
          file,
        );
        media.push({
          ...toMediaDraft(uploaded, isVideo ? 'video' : 'image'),
          alt_text: altText.trim() ? altText.trim().slice(0, 300) : null,
        });
      }

      const input: CreatePostInput = {
        ...EMPTY_POST_INPUT,
        content: trimmed,
        visibility: communityId ? 'community' : visibility,
        communityId,
        pageId,
        media,
        pollOptions: pollEnabled ? pollValues : null,
        quotedPostId: quotedPost?.id ?? null,
        location: location.trim() || null,
        linkUrl: linkUrl.trim() || null,
        linkTitle: linkTitle.trim() || null,
        linkDescription: linkDescription.trim() || null,
        linkImage: null,
        isAnonymous: Boolean(communityId) && anonymous,
      };
      await createPost(input);
      reset();
      onCancelQuote?.();
      await onCreated();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  return (
    <form
      onSubmit={(event) => void handleSubmit(event)}
      className="rounded-2xl border border-slate-200/80 bg-white/80 p-4 shadow-sm dark:border-slate-800/80 dark:bg-slate-900/60"
    >
      <div className="flex gap-3">
        <Avatar name={displayName} url={avatarUrl} size="sm" />
        <div className="min-w-0 flex-1 space-y-3">
          <label htmlFor="composer-content" className="sr-only">
            What's happening?
          </label>
          <textarea
            id="composer-content"
            value={content}
            onChange={(event) => setContent(event.target.value)}
            rows={3}
            maxLength={2000}
            placeholder={communityId ? 'Post to this community…' : "What's happening?"}
            className="w-full resize-y rounded-xl border border-slate-200 bg-white/70 px-3 py-2 text-sm focus:ring-2 focus:ring-electric-blue-500 focus:outline-none dark:border-slate-700 dark:bg-slate-900/60"
          />

          {quotedPost && (
            <div className="rounded-xl border border-slate-200 p-3 text-sm dark:border-slate-700">
              <div className="mb-1 flex items-center justify-between text-xs text-slate-500">
                <span>
                  Quoting {quotedPost.author.display_name} ·{' '}
                  {formatRelativeTime(quotedPost.created_at)}
                </span>
                {onCancelQuote && (
                  <button type="button" onClick={onCancelQuote} className="hover:underline">
                    Remove
                  </button>
                )}
              </div>
              <p className="line-clamp-3 whitespace-pre-wrap">{quotedPost.content}</p>
            </div>
          )}

          {error && (
            <div role="alert" className={alertClass}>
              {error}
            </div>
          )}

          {files.length > 0 && (
            <div className="space-y-2">
              <ul className="grid grid-cols-2 gap-2 sm:grid-cols-4">
                {files.map((file, index) => (
                  <li
                    key={`${file.name}-${index}`}
                    className="relative overflow-hidden rounded-xl border border-slate-200 dark:border-slate-700"
                  >
                    {file.type.startsWith('video/') ? (
                      <video
                        src={URL.createObjectURL(file)}
                        muted
                        className="h-24 w-full bg-black object-cover"
                      />
                    ) : (
                      <img
                        src={URL.createObjectURL(file)}
                        alt=""
                        className="h-24 w-full object-cover"
                      />
                    )}
                    <button
                      type="button"
                      onClick={() => setFiles((previous) => previous.filter((_, i) => i !== index))}
                      aria-label={`Remove ${file.name}`}
                      className="absolute top-1 right-1 rounded-md bg-slate-950/70 px-1.5 py-0.5 text-xs text-white"
                    >
                      ✕
                    </button>
                  </li>
                ))}
              </ul>
              <input
                value={altText}
                onChange={(event) => setAltText(event.target.value)}
                maxLength={300}
                placeholder="Describe attachments for accessibility (optional)"
                aria-label="Media alt text"
                className={inputClass}
              />
            </div>
          )}

          {pollEnabled && (
            <div className="space-y-2 rounded-xl border border-slate-200 p-3 dark:border-slate-700">
              <p className="text-xs font-semibold tracking-wider text-slate-500 uppercase">
                Poll options
              </p>
              {pollOptions.map((option, index) => (
                <div key={index} className="flex gap-2">
                  <input
                    value={option}
                    maxLength={100}
                    onChange={(event) =>
                      setPollOptions((previous) =>
                        previous.map((value, i) => (i === index ? event.target.value : value)),
                      )
                    }
                    placeholder={`Option ${index + 1}`}
                    aria-label={`Poll option ${index + 1}`}
                    className={inputClass}
                  />
                  {pollOptions.length > 2 && (
                    <button
                      type="button"
                      onClick={() =>
                        setPollOptions((previous) => previous.filter((_, i) => i !== index))
                      }
                      aria-label={`Remove poll option ${index + 1}`}
                      className="rounded-lg px-2 text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800"
                    >
                      ✕
                    </button>
                  )}
                </div>
              ))}
              {pollOptions.length < 4 && (
                <button
                  type="button"
                  onClick={() => setPollOptions((previous) => [...previous, ''])}
                  className="text-xs font-medium text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
                >
                  + Add option
                </button>
              )}
            </div>
          )}

          <div className="grid gap-2 sm:grid-cols-2">
            <label className="text-xs text-slate-500 dark:text-slate-400">
              <span className="mb-1 block">Location (optional)</span>
              <input
                value={location}
                onChange={(event) => setLocation(event.target.value)}
                maxLength={100}
                placeholder="e.g. Algiers"
                className={inputClass}
              />
            </label>
            <label className="text-xs text-slate-500 dark:text-slate-400">
              <span className="mb-1 block">Link URL (optional)</span>
              <input
                value={linkUrl}
                onChange={(event) => setLinkUrl(event.target.value)}
                maxLength={1000}
                placeholder="https://example.com"
                className={inputClass}
              />
            </label>
            {linkUrl.trim() && (
              <>
                <input
                  value={linkTitle}
                  onChange={(event) => setLinkTitle(event.target.value)}
                  maxLength={200}
                  placeholder="Link title (optional)"
                  aria-label="Link title"
                  className={inputClass}
                />
                <input
                  value={linkDescription}
                  onChange={(event) => setLinkDescription(event.target.value)}
                  maxLength={500}
                  placeholder="Link description (optional)"
                  aria-label="Link description"
                  className={inputClass}
                />
              </>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <label className={btnSecondary}>
              <span>Add media</span>
              <input
                type="file"
                accept="image/jpeg,image/png,image/webp,image/gif,video/mp4,video/webm,video/quicktime"
                multiple
                className="sr-only"
                onChange={(event) => {
                  chooseFiles(event.target.files);
                  event.target.value = '';
                }}
              />
            </label>
            <button
              type="button"
              onClick={() => {
                setPollEnabled((previous) => !previous);
                setFiles([]);
              }}
              disabled={Boolean(quotedPost) || Boolean(pageId)}
              aria-pressed={pollEnabled}
              className={btnSecondary}
            >
              {pollEnabled ? 'Remove poll' : 'Add poll'}
            </button>
            {!communityId && !pageId && (
              <label className="ml-auto flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
                <span>Audience</span>
                <select
                  value={visibility}
                  onChange={(event) => setVisibility(event.target.value as PostVisibility)}
                  aria-label="Post audience"
                  className="rounded-lg border border-slate-200 bg-white/80 px-2 py-1.5 text-xs dark:border-slate-700 dark:bg-slate-900"
                >
                  <option value="public">Public</option>
                  <option value="followers">Followers</option>
                  <option value="private">Only me</option>
                </select>
              </label>
            )}
            {communityId && (
              <label className="flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
                <input
                  type="checkbox"
                  checked={anonymous}
                  onChange={(event) => setAnonymous(event.target.checked)}
                />
                Post anonymously
              </label>
            )}
            <span className="text-xs text-slate-400">{content.length}/2000</span>
            <button type="submit" disabled={busy} className={btnPrimary}>
              {busy ? 'Publishing…' : 'Publish'}
            </button>
          </div>
        </div>
      </div>
    </form>
  );
}
