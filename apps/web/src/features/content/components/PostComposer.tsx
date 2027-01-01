import { useEffect, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { Icon3D } from '@/components/ui/Icon3D';
import { alertClass, btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import { listMyCommunities, type CommunitySummary } from '@/features/communities/api';
import { createPost, toMediaDraft, uploadPublicMedia } from '@/features/content/api';
import {
  EMPTY_POST_INPUT,
  type CreatePostInput,
  type MediaDraft,
  type Post,
  type PostVisibility,
} from '@/features/content/types';
import { fetchMyPages, type PageRecord } from '@/features/pages/api';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { useI18n } from '@/lib/i18n';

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
  const { t } = useI18n();
  const fixedIdentity = pageId ? `page:${pageId}` : communityId ? `group:${communityId}` : 'profile';
  const [identity, setIdentity] = useState(fixedIdentity);
  const [myPages, setMyPages] = useState<readonly PageRecord[]>([]);
  const [myGroups, setMyGroups] = useState<readonly CommunitySummary[]>([]);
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

  useEffect(() => {
    setIdentity(fixedIdentity);
  }, [fixedIdentity]);

  useEffect(() => {
    if (pageId || communityId) {
      return;
    }
    let active = true;
    void Promise.all([
      fetchMyPages(currentUserId).catch(() => [] as PageRecord[]),
      listMyCommunities(currentUserId).catch(() => [] as CommunitySummary[]),
    ]).then(([pages, groups]) => {
      if (active) {
        setMyPages(pages);
        setMyGroups(groups);
      }
    });
    return () => {
      active = false;
    };
  }, [currentUserId, pageId, communityId]);

  const activePageId = pageId ?? (identity.startsWith('page:') ? identity.slice(5) : null);
  const activeCommunityId =
    communityId ?? (identity.startsWith('group:') ? identity.slice(6) : null);
  const selectedPage = myPages.find((page) => page.id === activePageId) ?? null;
  const selectedGroup = myGroups.find((group) => group.id === activeCommunityId) ?? null;
  const identityName = selectedPage?.name ?? selectedGroup?.name ?? displayName;
  const identityAvatar = selectedPage?.avatar_url ?? selectedGroup?.avatar_url ?? avatarUrl;
  const canChooseIdentity = !pageId && !communityId && (myPages.length > 0 || myGroups.length > 0);

  const chooseFiles = (selected: FileList | null) => {
    if (!selected) {
      return;
    }
    const next = [...files, ...Array.from(selected)].slice(0, MAX_MEDIA);
    const videoCount = next.filter((file) => file.type.startsWith('video/')).length;
    if (videoCount > 1 || (videoCount === 1 && next.length > 1)) {
      setError(t('composer.error.mediaMix'));
      return;
    }
    const oversized = next.find(
      (file) => file.size > (file.type.startsWith('video/') ? 50 * 1024 * 1024 : 10 * 1024 * 1024),
    );
    if (oversized) {
      setError(
        t('composer.error.oversized', {
          name: oversized.name,
          limit: oversized.type.startsWith('video/')
            ? t('composer.error.videoLimit')
            : t('composer.error.imageLimit'),
        }),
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
    setVisibility(activeCommunityId ? 'community' : 'public');
    setAnonymous(false);
  };

  const handleSubmit = async (event: FormEvent) => {
    event.preventDefault();
    setError(null);

    const trimmed = content.trim();
    const pollValues =
      pollEnabled && !activePageId
        ? pollOptions.map((value) => value.trim()).filter(Boolean)
        : [];
    if (!trimmed && files.length === 0 && pollValues.length === 0 && !quotedPost) {
      setError(t('composer.error.empty'));
      return;
    }
    if (pollEnabled) {
      if (files.length > 0 || quotedPost) {
        setError(t('composer.error.poll'));
        return;
      }
      if (pollValues.length < 2) {
        setError(t('composer.error.pollOptions'));
        return;
      }
    }
    if (linkUrl.trim() && !/^https?:\/\/\S+$/i.test(linkUrl.trim())) {
      setError(t('composer.error.link'));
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
        visibility: activeCommunityId ? 'community' : visibility,
        communityId: activeCommunityId,
        pageId: activePageId,
        media,
        pollOptions: pollEnabled ? pollValues : null,
        quotedPostId: quotedPost?.id ?? null,
        location: location.trim() || null,
        linkUrl: linkUrl.trim() || null,
        linkTitle: linkTitle.trim() || null,
        linkDescription: linkDescription.trim() || null,
        linkImage: null,
        isAnonymous: Boolean(activeCommunityId) && anonymous,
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
        <Avatar name={identityName || displayName} url={identityAvatar} size="sm" />
        <div className="min-w-0 flex-1 space-y-3">
          {canChooseIdentity && (
            <label className="flex flex-wrap items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
              <span className="flex items-center gap-1.5 font-medium">
                <Icon3D name="profile" className="size-5" decorative />
                {t('composer.publishAs')}
              </span>
              <select
                value={identity}
                onChange={(event) => {
                  setIdentity(event.target.value);
                  setAnonymous(false);
                  setError(null);
                }}
                aria-label={t('composer.publishAs')}
                className="rounded-lg border border-slate-200 bg-white/80 px-2 py-1.5 text-xs text-slate-700 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200"
              >
                <option value="profile">
                  {t('composer.identity.personal')} · {displayName}
                </option>
                {myPages.map((page) => (
                  <option key={page.id} value={`page:${page.id}`}>
                    {t('composer.identity.page')} · {page.name}
                  </option>
                ))}
                {myGroups.map((group) => (
                  <option key={group.id} value={`group:${group.id}`}>
                    {t('composer.identity.group')} · {group.name}
                  </option>
                ))}
              </select>
            </label>
          )}
          <label htmlFor="composer-content" className="sr-only">
            {t('composer.placeholder')}
          </label>
          <textarea
            id="composer-content"
            value={content}
            onChange={(event) => setContent(event.target.value)}
            rows={3}
            maxLength={2000}
            placeholder={
              activeCommunityId ? t('composer.placeholder.community') : t('composer.placeholder')
            }
            className="w-full resize-y rounded-xl border border-slate-200 bg-white/70 px-3 py-2 text-sm focus:ring-2 focus:ring-electric-blue-500 focus:outline-none dark:border-slate-700 dark:bg-slate-900/60"
          />

          {quotedPost && (
            <div className="rounded-xl border border-slate-200 p-3 text-sm dark:border-slate-700">
              <div className="mb-1 flex items-center justify-between text-xs text-slate-500">
                <span>
                  {t('composer.quoting')} {quotedPost.author.display_name} ·{' '}
                  {formatRelativeTime(quotedPost.created_at)}
                </span>
                {onCancelQuote && (
                  <button type="button" onClick={onCancelQuote} className="hover:underline">
                    {t('composer.remove')}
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
                      aria-label={t('composer.removeFileAria', { name: file.name })}
                      className="absolute top-1 end-1 rounded-md bg-slate-950/70 px-1.5 py-0.5 text-xs text-white"
                    >
                      <Icon3D name="close" className="size-4" decorative />
                    </button>
                  </li>
                ))}
              </ul>
              <input
                value={altText}
                onChange={(event) => setAltText(event.target.value)}
                maxLength={300}
                placeholder={t('composer.alt')}
                aria-label={t('composer.mediaAltLabel')}
                className={inputClass}
              />
            </div>
          )}

          {pollEnabled && (
            <div className="space-y-2 rounded-xl border border-slate-200 p-3 dark:border-slate-700">
              <p className="text-xs font-semibold tracking-wider text-slate-500 uppercase">
                {t('composer.pollOptions')}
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
                    placeholder={t('composer.optionPlaceholder', { number: index + 1 })}
                    aria-label={t('composer.optionAria', { number: index + 1 })}
                    className={inputClass}
                  />
                  {pollOptions.length > 2 && (
                    <button
                      type="button"
                      onClick={() =>
                        setPollOptions((previous) => previous.filter((_, i) => i !== index))
                      }
                      aria-label={t('composer.removeOptionAria', { number: index + 1 })}
                      className="rounded-lg px-2 text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800"
                    >
                      <Icon3D name="close" className="size-4" decorative />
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
                  {t('composer.addOption')}
                </button>
              )}
            </div>
          )}

          <div className="grid gap-2 sm:grid-cols-2">
            <label className="text-xs text-slate-500 dark:text-slate-400">
              <span className="mb-1 block">{t('composer.location')}</span>
              <input
                value={location}
                onChange={(event) => setLocation(event.target.value)}
                maxLength={100}
                placeholder={t('composer.locationPlaceholder')}
                className={inputClass}
              />
            </label>
            <label className="text-xs text-slate-500 dark:text-slate-400">
              <span className="mb-1 block">{t('composer.link')}</span>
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
                  placeholder={t('composer.linkTitle')}
                  aria-label={t('composer.linkTitle')}
                  className={inputClass}
                />
                <input
                  value={linkDescription}
                  onChange={(event) => setLinkDescription(event.target.value)}
                  maxLength={500}
                  placeholder={t('composer.linkDescription')}
                  aria-label={t('composer.linkDescription')}
                  className={inputClass}
                />
              </>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <label className={btnSecondary}>
              <span className="flex items-center gap-1.5">
                <Icon3D name="media" className="size-5" decorative />
                {t('composer.addMedia')}
              </span>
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
              disabled={Boolean(quotedPost) || Boolean(activePageId)}
              aria-pressed={pollEnabled}
              className={btnSecondary}
            >
              <Icon3D name="poll" className="size-5" decorative />
              {pollEnabled ? t('composer.removePoll') : t('composer.addPoll')}
            </button>
            {!activeCommunityId && !activePageId && (
              <label className="ms-auto flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
                <span>{t('composer.audience')}</span>
                <select
                  value={visibility}
                  onChange={(event) => setVisibility(event.target.value as PostVisibility)}
                  aria-label={t('composer.audienceAria')}
                  className="rounded-lg border border-slate-200 bg-white/80 px-2 py-1.5 text-xs dark:border-slate-700 dark:bg-slate-900"
                >
                  <option value="public">{t('composer.public')}</option>
                  <option value="followers">{t('composer.followers')}</option>
                  <option value="private">{t('composer.private')}</option>
                </select>
              </label>
            )}
            {activeCommunityId && (
              <label className="flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
                <input
                  type="checkbox"
                  checked={anonymous}
                  onChange={(event) => setAnonymous(event.target.checked)}
                />
                {t('composer.anonymous')}
              </label>
            )}
            <span className="text-xs text-slate-400">{content.length}/2000</span>
            <button type="submit" disabled={busy} className={btnPrimary}>
              {busy ? t('composer.publishing') : t('composer.publish')}
            </button>
          </div>
        </div>
      </div>
    </form>
  );
}
