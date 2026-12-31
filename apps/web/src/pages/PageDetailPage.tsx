import { useCallback, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { OwnerBadge, VerifiedMark } from '@/components/ui/Brand';
import {
  alertClass,
  btnDanger,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import { fetchPagePosts } from '@/features/content/api';
import { PostCard } from '@/features/content/components/PostCard';
import { PostComposer } from '@/features/content/components/PostComposer';
import type { Post } from '@/features/content/types';
import {
  deletePage,
  fetchPageById,
  fetchPageMembers,
  followPage,
  removePageMember,
  setPageMemberRole,
  unfollowPage,
  updatePage,
  uploadPageImage,
  type PageMember,
  type PageRecord,
  type PageRole,
} from '@/features/pages/api';
import { fetchMyProfile, type ExtendedProfile } from '@/features/profile/api';
import {
  fetchMyVerificationRequests,
  submitVerificationRequest,
  type VerificationRequest,
} from '@/features/profile/api';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface PageDetailPageProps {
  readonly currentUserId: string;
  readonly pageId: string;
}

const ASSIGNABLE_ROLES: readonly PageRole[] = ['admin', 'moderator', 'follower'];

export function PageDetailPage({ currentUserId, pageId }: PageDetailPageProps) {
  const [page, setPage] = useState<PageRecord | null>(null);
  const [members, setMembers] = useState<readonly PageMember[]>([]);
  const [posts, setPosts] = useState<readonly Post[]>([]);
  const [me, setMe] = useState<ExtendedProfile | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState(false);
  const [pageVerificationRequests, setPageVerificationRequests] = useState<
    readonly VerificationRequest[]
  >([]);
  const [pageProofText, setPageProofText] = useState('');
  const [pageVerificationNotice, setPageVerificationNotice] = useState<string | null>(null);
  const [name, setName] = useState('');
  const [username, setUsername] = useState('');
  const [description, setDescription] = useState('');
  const [category, setCategory] = useState('');
  const [website, setWebsite] = useState('');
  const [contactInfo, setContactInfo] = useState('');
  const [isPrivate, setIsPrivate] = useState(false);

  const load = useCallback(async () => {
    try {
      const [nextPage, nextMembers, nextPosts] = await Promise.all([
        fetchPageById(pageId),
        fetchPageMembers(pageId).catch(() => [] as PageMember[]),
        fetchPagePosts(pageId, currentUserId, 20).catch(() => [] as Post[]),
      ]);
      setPage(nextPage);
      setMembers(nextMembers);
      setPosts(nextPosts);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId, pageId]);

  useAsyncEffect(() => load(), [load]);

  useAsyncEffect(async () => {
    const profile = await fetchMyProfile().catch(() => null);
    if (profile) {
      setMe(profile);
    }
  }, [currentUserId]);

  useAsyncEffect(async () => {
    if (!page || page.owner_id !== currentUserId) {
      return;
    }
    try {
      setPageVerificationRequests(await fetchMyVerificationRequests(currentUserId, 'page', pageId));
    } catch {
      setPageVerificationRequests([]);
    }
  }, [currentUserId, pageId, page?.owner_id]);

  const requestPageVerification = async (event: FormEvent) => {
    event.preventDefault();
    const proof = pageProofText.trim();
    if (!proof) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await submitVerificationRequest(currentUserId, proof, { type: 'page', id: pageId });
      setPageProofText('');
      setPageVerificationNotice('Page verification request submitted.');
      setPageVerificationRequests(await fetchMyVerificationRequests(currentUserId, 'page', pageId));
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const act = async (action: () => Promise<unknown>, message?: string) => {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await action();
      if (message) {
        setNotice(message);
      }
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  if (loading) {
    return (
      <p role="status" className="text-sm text-slate-500">
        Loading page…
      </p>
    );
  }

  if (!page) {
    return (
      <div className="mx-auto max-w-2xl space-y-4">
        <button type="button" onClick={() => navigate('pages')} className={btnSecondary}>
          ← All pages
        </button>
        <div role="alert" className={alertClass}>
          {error ?? 'This page is unavailable or private.'}
        </div>
      </div>
    );
  }

  const myMembership = members.find((member) => member.user_id === currentUserId) ?? null;
  const canManage =
    page.owner_id === currentUserId ||
    myMembership?.role === 'owner' ||
    myMembership?.role === 'admin';
  const isFollowing = Boolean(myMembership) && myMembership?.role === 'follower';

  const startEdit = () => {
    setName(page.name);
    setUsername(page.username);
    setDescription(page.description ?? '');
    setCategory(page.category ?? '');
    setWebsite(page.website ?? '');
    setContactInfo(page.contact_info ?? '');
    setIsPrivate(page.is_private);
    setEditing(true);
  };

  const saveEdit = async (event: FormEvent) => {
    event.preventDefault();
    await act(
      () =>
        updatePage(page.id, {
          name: name.trim(),
          username: username.trim().toLowerCase(),
          description: description.trim() || null,
          category: category.trim() || null,
          website: website.trim() || null,
          contact_info: contactInfo.trim() || null,
          is_private: isPrivate,
        }),
      'Page updated.',
    );
    setEditing(false);
  };

  const uploadImage = async (kind: 'avatar' | 'cover', file: File | null) => {
    if (!file) {
      return;
    }
    await act(
      () => uploadPageImage(kind, page.id, currentUserId, file),
      kind === 'avatar' ? 'Page profile picture updated.' : 'Page cover picture updated.',
    );
  };

  return (
    <div className="mx-auto max-w-3xl space-y-5">
      <button type="button" onClick={() => navigate('pages')} className={btnSecondary}>
        ← All pages
      </button>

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

      <section className="overflow-hidden rounded-2xl border border-slate-200/80 bg-white/80 dark:border-slate-800/80 dark:bg-slate-900/60">
        {page.cover_url ? (
          <img src={page.cover_url} alt="" className="h-32 w-full object-cover sm:h-44" />
        ) : (
          <div className="h-24 w-full bg-gradient-to-r from-electric-blue-500/60 via-ice-cyan-500/60 to-violet-500/60 sm:h-32" />
        )}
        <div className="space-y-3 p-4">
          <div className="flex min-w-0 flex-wrap items-start gap-3">
            <div className="-mt-10 rounded-full border-4 border-white dark:border-slate-900">
              <Avatar name={page.name} url={page.avatar_url} size="lg" />
            </div>
            <div className="min-w-0 flex-1">
              <h1 className="flex min-w-0 flex-wrap items-center gap-x-1.5 gap-y-1 text-xl font-semibold tracking-tight">
                <span className="min-w-0 break-words">{page.name}</span>
                {page.is_owner_page ? (
                  <OwnerBadge label="Chatty platform page" />
                ) : (
                  page.verified && <VerifiedMark label="Verified page" />
                )}
              </h1>
              <p className="text-xs break-words text-slate-500 dark:text-slate-400">
                @{page.username}
                {page.category ? ` · ${page.category}` : ''} ·{' '}
                {page.is_private ? 'Private' : 'Public'} · {page.followers_count} followers
              </p>
              {page.description && (
                <p className="mt-2 text-sm break-words whitespace-pre-wrap text-slate-700 dark:text-slate-200">
                  {page.description}
                </p>
              )}
              {(page.website || page.contact_info) && (
                <p className="mt-1 flex flex-wrap gap-3 text-xs">
                  {page.website && (
                    <a
                      href={page.website}
                      target="_blank"
                      rel="noopener noreferrer nofollow"
                      className="break-all text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
                    >
                      {page.website}
                    </a>
                  )}
                  {page.contact_info && (
                    <span className="break-words text-slate-500 dark:text-slate-400">
                      {page.contact_info}
                    </span>
                  )}
                </p>
              )}
            </div>
          </div>
          <div className="flex flex-wrap gap-2">
            {!myMembership && (
              <button
                type="button"
                disabled={busy}
                onClick={() => void act(() => followPage(page.id), 'You follow this page.')}
                className={btnPrimary}
              >
                Follow page
              </button>
            )}
            {isFollowing && (
              <button
                type="button"
                disabled={busy}
                onClick={() => void act(() => unfollowPage(page.id), 'You unfollowed this page.')}
                className={btnSecondary}
              >
                Unfollow
              </button>
            )}
            {canManage && (
              <button type="button" onClick={startEdit} className={btnSecondary}>
                Manage page
              </button>
            )}
            {page.owner_id === currentUserId && (
              <button
                type="button"
                disabled={busy}
                onClick={() => {
                  if (window.confirm('Delete this page permanently?')) {
                    void act(async () => {
                      await deletePage(page.id);
                      navigate('pages');
                    }, 'Page deleted.');
                  }
                }}
                className={`${btnDanger} ml-auto`}
              >
                Delete page
              </button>
            )}
          </div>
        </div>
      </section>

      {canManage && editing && (
        <form
          onSubmit={(event) => void saveEdit(event)}
          className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60"
        >
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className={labelClass}>Profile picture</span>
              <input
                type="file"
                accept="image/jpeg,image/png,image/webp,image/gif"
                disabled={busy}
                onChange={(event) => void uploadImage('avatar', event.target.files?.[0] ?? null)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Cover picture</span>
              <input
                type="file"
                accept="image/jpeg,image/png,image/webp,image/gif"
                disabled={busy}
                onChange={(event) => void uploadImage('cover', event.target.files?.[0] ?? null)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Page name</span>
              <input
                value={name}
                onChange={(event) => setName(event.target.value)}
                maxLength={100}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Username</span>
              <input
                value={username}
                onChange={(event) => setUsername(event.target.value)}
                maxLength={40}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Category</span>
              <input
                value={category}
                onChange={(event) => setCategory(event.target.value)}
                maxLength={60}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Website</span>
              <input
                value={website}
                onChange={(event) => setWebsite(event.target.value)}
                type="url"
                className={inputClass}
              />
            </label>
            <label className="block sm:col-span-2">
              <span className={labelClass}>Description</span>
              <textarea
                value={description}
                onChange={(event) => setDescription(event.target.value)}
                rows={3}
                maxLength={1000}
                className={inputClass}
              />
            </label>
            <label className="block sm:col-span-2">
              <span className={labelClass}>Contact info</span>
              <input
                value={contactInfo}
                onChange={(event) => setContactInfo(event.target.value)}
                maxLength={200}
                className={inputClass}
              />
            </label>
          </div>
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={isPrivate}
              onChange={(event) => setIsPrivate(event.target.checked)}
            />
            Private page
          </label>
          <div className="flex gap-2">
            <button type="submit" disabled={busy} className={btnPrimary}>
              Save page
            </button>
            <button type="button" onClick={() => setEditing(false)} className={btnSecondary}>
              Cancel
            </button>
          </div>
        </form>
      )}

      {canManage && me && (
        <PostComposer
          currentUserId={currentUserId}
          displayName={page.name}
          avatarUrl={page.avatar_url}
          communityId={null}
          pageId={page.id}
          quotedPost={null}
          onCreated={load}
        />
      )}

      <section aria-labelledby="page-posts-heading" className="space-y-3">
        <h2 id="page-posts-heading" className="text-lg font-semibold">
          Page posts
        </h2>
        {posts.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            {canManage
              ? 'No posts yet. Publish the first update as this page.'
              : 'No posts from this page yet.'}
          </p>
        ) : (
          <div className="space-y-4">
            {posts.map((post) => (
              <PostCard
                key={post.id}
                post={post}
                currentUserId={currentUserId}
                onChanged={load}
                canManage={canManage}
              />
            ))}
          </div>
        )}
      </section>

      {page.owner_id === currentUserId && !page.verified && !page.is_owner_page && (
        <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
          <h2 className="text-sm font-semibold tracking-wide uppercase">Page verification</h2>
          {pageVerificationRequests.some((request) => request.status === 'pending') ? (
            <p className="text-sm text-slate-600 dark:text-slate-300">
              Your page verification application is pending review.
            </p>
          ) : (
            <form onSubmit={(event) => void requestPageVerification(event)} className="space-y-2">
              <p className="text-sm text-slate-600 dark:text-slate-300">
                Request a blue verification mark for this Page. Add links that prove the Page's
                identity.
              </p>
              <textarea
                value={pageProofText}
                onChange={(event) => setPageProofText(event.target.value)}
                rows={2}
                maxLength={1000}
                placeholder="https://..."
                aria-label="Page verification proof"
                className={inputClass}
              />
              <button type="submit" disabled={busy} className={btnPrimary}>
                Request page verification
              </button>
            </form>
          )}
          {pageVerificationNotice && (
            <p role="status" className="text-sm text-emerald-600 dark:text-emerald-400">
              {pageVerificationNotice}
            </p>
          )}
          {pageVerificationRequests.map((request) => (
            <p key={request.id} className="text-xs text-slate-500">
              {request.status}
              {request.rejection_reason ? ` · ${request.rejection_reason}` : ''}
            </p>
          ))}
        </section>
      )}

      <section aria-labelledby="page-members-heading" className="space-y-2">
        <h2 id="page-members-heading" className="text-sm font-semibold tracking-wide uppercase">
          Members and roles
        </h2>
        {members.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">No members yet.</p>
        ) : (
          <ul className="space-y-2">
            {members.map((member) => (
              <li
                key={member.user_id}
                className="flex flex-wrap items-center gap-2 rounded-xl border border-slate-200/70 bg-white/70 p-3 text-sm dark:border-slate-800/70 dark:bg-slate-900/50"
              >
                <Avatar
                  name={member.display_name ?? member.username ?? '?'}
                  url={member.avatar_url}
                  size="xs"
                />
                <span className="min-w-0 truncate font-medium">
                  {member.display_name ?? member.username ?? member.user_id}
                </span>
                <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-medium uppercase dark:bg-slate-800">
                  {member.role}
                </span>
                {canManage && member.role !== 'owner' && member.user_id !== currentUserId && (
                  <span className="ml-auto flex flex-wrap gap-1.5">
                    <select
                      aria-label={`Role for ${member.display_name ?? member.username ?? member.user_id}`}
                      value={member.role}
                      onChange={(event) =>
                        void act(
                          () =>
                            setPageMemberRole(
                              page.id,
                              member.user_id,
                              event.target.value as PageRole,
                            ),
                          'Member role updated.',
                        )
                      }
                      className="rounded-md border border-slate-300 px-2 py-1 text-xs dark:border-slate-700 dark:bg-slate-900"
                    >
                      {ASSIGNABLE_ROLES.map((role) => (
                        <option key={role} value={role}>
                          {role}
                        </option>
                      ))}
                    </select>
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        void act(() => removePageMember(page.id, member.user_id), 'Member removed.')
                      }
                      className="rounded-md border border-red-500/30 px-2 py-1 text-xs text-red-500 hover:bg-red-500/10"
                    >
                      Remove
                    </button>
                  </span>
                )}
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
