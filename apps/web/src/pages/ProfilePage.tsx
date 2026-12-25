import { useCallback, useEffect, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import {
  alertClass,
  btnDanger,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import { fetchBookmarkedPosts, fetchFeed, fetchFollowList } from '@/features/content/api';
import { PostCard } from '@/features/content/components/PostCard';
import type { FollowListUser, Post } from '@/features/content/types';
import { getOrCreateDirectConversation } from '@/features/messages/api';
import {
  blockUser,
  fetchFollowStatus,
  fetchMyProfile,
  fetchProfileById,
  isBlockedByMe,
  isMutedByMe,
  muteUser,
  unblockUser,
  unmuteUser,
  updateMyProfile,
  uploadProfileImage,
  type ExtendedProfile,
  type ProfileFormPatch,
} from '@/features/profile/api';
import { followUser, unfollowUser } from '@/features/social/api';
import { errorMessage, formatCount } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface ProfilePageProps {
  readonly currentUserId: string;
  readonly profileId: string | null;
  readonly initialTab?: string | undefined;
}

type Tab = 'posts' | 'followers' | 'following' | 'saved';

function ProfileEditor({
  profile,
  onSaved,
  onCancel,
}: {
  readonly profile: ExtendedProfile;
  readonly onSaved: (next: ExtendedProfile) => void;
  readonly onCancel: () => void;
}) {
  const [displayName, setDisplayName] = useState(profile.display_name);
  const [bio, setBio] = useState(profile.bio ?? '');
  const [website, setWebsite] = useState(profile.website ?? '');
  const [location, setLocation] = useState(profile.location ?? '');
  const [locationVisible, setLocationVisible] = useState(profile.location_visible);
  const [isPrivate, setIsPrivate] = useState(profile.is_private);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const save = async (event: FormEvent) => {
    event.preventDefault();
    const name = displayName.trim();
    if (name.length < 2) {
      setError('Display name must be at least 2 characters.');
      return;
    }
    if (website.trim() && !/^https?:\/\/\S+$/i.test(website.trim())) {
      setError('Website must start with http:// or https://');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const patch: ProfileFormPatch = {
        display_name: name,
        bio: bio.trim() || null,
        website: website.trim() || null,
        location: location.trim() || null,
        location_visible: locationVisible,
        is_private: isPrivate,
      };
      onSaved(await updateMyProfile(profile.id, patch));
      setNotice('Profile updated.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const upload = async (kind: 'avatar' | 'cover', file: File | null) => {
    if (!file) {
      return;
    }
    if (file.size > 5 * 1024 * 1024) {
      setError('Image must be 5 MB or smaller.');
      return;
    }
    if (!/^image\/(jpeg|png|webp|gif)$/.test(file.type)) {
      setError('Use a JPEG, PNG, WebP or GIF image.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const url = await uploadProfileImage(kind, profile.id, file);
      onSaved(kind === 'avatar' ? { ...profile, avatar_url: url } : { ...profile, cover_url: url });
      setNotice(kind === 'avatar' ? 'Avatar updated.' : 'Cover updated.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  return (
    <form
      onSubmit={(event) => void save(event)}
      className="space-y-4 rounded-2xl border border-slate-200 bg-white/80 p-4 dark:border-slate-800 dark:bg-slate-900/60"
    >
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
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="block">
          <span className={labelClass}>Avatar image</span>
          <input
            type="file"
            accept="image/jpeg,image/png,image/webp,image/gif"
            disabled={busy}
            onChange={(event) => void upload('avatar', event.target.files?.[0] ?? null)}
            className={inputClass}
          />
        </label>
        <label className="block">
          <span className={labelClass}>Cover image</span>
          <input
            type="file"
            accept="image/jpeg,image/png,image/webp,image/gif"
            disabled={busy}
            onChange={(event) => void upload('cover', event.target.files?.[0] ?? null)}
            className={inputClass}
          />
        </label>
        <label className="block">
          <span className={labelClass}>Display name</span>
          <input
            value={displayName}
            onChange={(event) => setDisplayName(event.target.value)}
            maxLength={60}
            required
            className={inputClass}
          />
        </label>
        <label className="block">
          <span className={labelClass}>Username</span>
          <input value={`@${profile.username}`} disabled className={inputClass} />
        </label>
        <label className="block sm:col-span-2">
          <span className={labelClass}>Bio</span>
          <textarea
            value={bio}
            onChange={(event) => setBio(event.target.value)}
            rows={3}
            maxLength={280}
            className={inputClass}
          />
        </label>
        <label className="block">
          <span className={labelClass}>Website</span>
          <input
            value={website}
            onChange={(event) => setWebsite(event.target.value)}
            maxLength={200}
            placeholder="https://example.com"
            className={inputClass}
          />
        </label>
        <label className="block">
          <span className={labelClass}>Location</span>
          <input
            value={location}
            onChange={(event) => setLocation(event.target.value)}
            maxLength={100}
            className={inputClass}
          />
        </label>
      </div>
      <div className="flex flex-wrap gap-4 text-sm">
        <label className="flex items-center gap-2">
          <input
            type="checkbox"
            checked={locationVisible}
            onChange={(event) => setLocationVisible(event.target.checked)}
          />
          Show location on my profile
        </label>
        <label className="flex items-center gap-2">
          <input
            type="checkbox"
            checked={isPrivate}
            onChange={(event) => setIsPrivate(event.target.checked)}
          />
          Private account (approve followers)
        </label>
      </div>
      <div className="flex gap-2">
        <button type="submit" disabled={busy} className={btnPrimary}>
          {busy ? 'Saving…' : 'Save profile'}
        </button>
        <button type="button" onClick={onCancel} className={btnSecondary}>
          Close
        </button>
      </div>
    </form>
  );
}

export function ProfilePage({ currentUserId, profileId, initialTab }: ProfilePageProps) {
  const targetId = profileId ?? currentUserId;
  const isOwn = targetId === currentUserId;
  const [profile, setProfile] = useState<ExtendedProfile | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [tab, setTab] = useState<Tab>(
    initialTab === 'followers' || initialTab === 'following' || (initialTab === 'saved' && isOwn)
      ? initialTab
      : 'posts',
  );
  const [editing, setEditing] = useState(false);
  const [posts, setPosts] = useState<readonly Post[]>([]);
  const [list, setList] = useState<readonly FollowListUser[]>([]);
  const [tabLoading, setTabLoading] = useState(false);
  const [status, setStatus] = useState<'none' | 'pending' | 'accepted'>('none');
  const [blocked, setBlocked] = useState(false);
  const [muted, setMuted] = useState(false);
  const [busy, setBusy] = useState(false);

  const loadProfile = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const next = isOwn ? await fetchMyProfile(currentUserId) : await fetchProfileById(targetId);
      setProfile(next);
      if (!next) {
        setError('This profile is unavailable or private.');
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId, isOwn, targetId]);

  useAsyncEffect(async () => {
    setTab(
      initialTab === 'followers' || initialTab === 'following' || (initialTab === 'saved' && isOwn)
        ? initialTab
        : 'posts',
    );
    setEditing(false);
    await loadProfile();
  }, [loadProfile, initialTab, isOwn]);

  useEffect(() => {
    if (isOwn || !profile) {
      return;
    }
    let cancelled = false;
    Promise.all([
      fetchFollowStatus(currentUserId, targetId),
      isBlockedByMe(currentUserId, targetId),
      isMutedByMe(currentUserId, targetId),
    ])
      .then(([nextStatus, nextBlocked, nextMuted]) => {
        if (!cancelled) {
          setStatus(nextStatus);
          setBlocked(nextBlocked);
          setMuted(nextMuted);
        }
      })
      .catch(() => undefined);
    return () => {
      cancelled = true;
    };
  }, [currentUserId, isOwn, profile, targetId]);

  const loadTab = useCallback(async () => {
    if (!profile) {
      return;
    }
    setTabLoading(true);
    setError(null);
    try {
      if (tab === 'posts') {
        setPosts(await fetchFeed(currentUserId, { authorId: targetId, limit: 30 }));
      } else if (tab === 'saved') {
        setPosts(await fetchBookmarkedPosts(currentUserId));
      } else {
        setList(await fetchFollowList(targetId, tab, 100));
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setTabLoading(false);
    }
  }, [currentUserId, profile, tab, targetId]);

  useAsyncEffect(() => loadTab(), [loadTab]);

  const act = async (action: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try {
      await action();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  if (loading) {
    return (
      <p role="status" className="text-sm text-slate-500">
        Loading profile…
      </p>
    );
  }

  if (!profile) {
    return (
      <div role="alert" className={alertClass}>
        {error ?? 'Profile not found.'}
      </div>
    );
  }

  const locationVisible = isOwn || profile.location_visible;

  return (
    <div className="space-y-5">
      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}

      <section className="overflow-hidden rounded-2xl border border-slate-200/80 bg-white/80 dark:border-slate-800/80 dark:bg-slate-900/60">
        {profile.cover_url ? (
          <img src={profile.cover_url} alt="" className="h-36 w-full object-cover sm:h-48" />
        ) : (
          <div className="h-24 w-full bg-gradient-to-r from-electric-blue-500/70 via-ice-cyan-500/60 to-violet-500/60 sm:h-36" />
        )}
        <div className="space-y-3 p-4 sm:p-5">
          <div className="flex items-start gap-3">
            <div className="-mt-12 rounded-full border-4 border-white dark:border-slate-900">
              <Avatar name={profile.display_name} url={profile.avatar_url} size="lg" />
            </div>
            <div className="ml-auto flex flex-wrap justify-end gap-2">
              {isOwn ? (
                <button
                  type="button"
                  onClick={() => setEditing((value) => !value)}
                  className={btnSecondary}
                >
                  {editing ? 'Close editor' : 'Edit profile'}
                </button>
              ) : (
                <>
                  {status === 'none' && (
                    <button
                      type="button"
                      disabled={busy || blocked}
                      onClick={() =>
                        void act(async () => {
                          setStatus(await followUser(targetId));
                        })
                      }
                      className={btnPrimary}
                    >
                      Follow
                    </button>
                  )}
                  {status === 'pending' && (
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        void act(async () => {
                          await unfollowUser(targetId);
                          setStatus('none');
                        })
                      }
                      className={btnSecondary}
                    >
                      Cancel request
                    </button>
                  )}
                  {status === 'accepted' && (
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        void act(async () => {
                          await unfollowUser(targetId);
                          setStatus('none');
                          await loadProfile();
                        })
                      }
                      className={btnSecondary}
                    >
                      Following
                    </button>
                  )}
                  <button
                    type="button"
                    disabled={busy || blocked}
                    onClick={() =>
                      void act(async () => {
                        const conversationId = await getOrCreateDirectConversation(targetId);
                        navigate(`messages/${conversationId}`);
                      })
                    }
                    className={btnSecondary}
                  >
                    Message
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void act(async () => {
                        if (blocked) {
                          await unblockUser(targetId);
                          setBlocked(false);
                        } else if (
                          window.confirm(
                            'Block this account? They will no longer see your profile or interact with you.',
                          )
                        ) {
                          await blockUser(targetId);
                          setBlocked(true);
                          setStatus('none');
                        }
                      })
                    }
                    className={btnSecondary}
                  >
                    {blocked ? 'Unblock' : 'Block'}
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void act(async () => {
                        if (muted) {
                          await unmuteUser(targetId);
                          setMuted(false);
                        } else {
                          await muteUser(targetId);
                          setMuted(true);
                        }
                      })
                    }
                    className={btnSecondary}
                  >
                    {muted ? 'Unmute' : 'Mute'}
                  </button>
                </>
              )}
            </div>
          </div>

          <div>
            <h1 className="flex items-center gap-2 text-xl font-semibold tracking-tight">
              {profile.display_name}
              {profile.verified && (
                <span
                  title="Verified account"
                  aria-label="Verified account"
                  className="text-electric-blue-500"
                >
                  ✓
                </span>
              )}
            </h1>
            <p className="text-sm text-slate-500 dark:text-slate-400">
              @{profile.username}
              {profile.is_private ? ' · Private account' : ''}
            </p>
            {profile.bio && (
              <p className="mt-2 text-sm whitespace-pre-wrap text-slate-700 dark:text-slate-200">
                {profile.bio}
              </p>
            )}
            <div className="mt-2 flex flex-wrap gap-x-4 gap-y-1 text-sm text-slate-500 dark:text-slate-400">
              {profile.website && (
                <a
                  href={profile.website}
                  target="_blank"
                  rel="noopener noreferrer nofollow"
                  className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
                >
                  {profile.website}
                </a>
              )}
              {locationVisible && profile.location && <span>📍 {profile.location}</span>}
              {profile.last_active_at && (
                <span>Last active {new Date(profile.last_active_at).toLocaleDateString()}</span>
              )}
            </div>
            <div className="mt-3 flex gap-5 text-sm">
              <button type="button" onClick={() => setTab('followers')} className="hover:underline">
                <strong>{formatCount(profile.followers_count)}</strong> followers
              </button>
              <button type="button" onClick={() => setTab('following')} className="hover:underline">
                <strong>{formatCount(profile.following_count)}</strong> following
              </button>
            </div>
          </div>
        </div>
      </section>

      {isOwn && editing && (
        <ProfileEditor
          profile={profile}
          onSaved={(next) => setProfile(next)}
          onCancel={() => setEditing(false)}
        />
      )}

      <div
        role="tablist"
        aria-label="Profile content"
        className="flex gap-1 border-b border-slate-200 dark:border-slate-800"
      >
        {(
          [
            'posts',
            'followers',
            'following',
            ...(isOwn ? (['saved'] as const) : []),
          ] as readonly Tab[]
        ).map((item) => (
          <button
            key={item}
            type="button"
            role="tab"
            aria-selected={tab === item}
            onClick={() => setTab(item)}
            className={
              tab === item
                ? 'border-b-2 border-electric-blue-500 px-4 py-2 text-sm font-semibold text-electric-blue-600 capitalize dark:text-ice-cyan-400'
                : 'border-b-2 border-transparent px-4 py-2 text-sm text-slate-500 capitalize hover:text-slate-800 dark:text-slate-400 dark:hover:text-slate-200'
            }
          >
            {item === 'saved' ? 'Saved' : item}
          </button>
        ))}
      </div>

      {tabLoading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading {tab}…
        </p>
      ) : tab === 'posts' || tab === 'saved' ? (
        posts.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            {tab === 'saved'
              ? 'No saved posts yet. Bookmark posts to find them here.'
              : 'No visible posts yet.'}
          </p>
        ) : (
          <div className="space-y-4">
            {posts.map((post) => (
              <PostCard
                key={post.id}
                post={post}
                currentUserId={currentUserId}
                onChanged={loadTab}
              />
            ))}
          </div>
        )
      ) : list.length === 0 ? (
        <p className="text-sm text-slate-500 dark:text-slate-400">No {tab} to show.</p>
      ) : (
        <ul className="space-y-2">
          {list.map((user) => (
            <li
              key={user.id}
              className="flex items-center justify-between gap-3 rounded-xl border border-slate-200/70 bg-white/70 p-3 dark:border-slate-800/70 dark:bg-slate-900/50"
            >
              <button
                type="button"
                onClick={() => navigate(`u/${user.id}`)}
                className="flex min-w-0 flex-1 items-center gap-3 text-left"
              >
                <Avatar name={user.display_name} url={user.avatar_url} size="sm" />
                <span className="min-w-0">
                  <span className="block truncate text-sm font-semibold">{user.display_name}</span>
                  <span className="block truncate text-xs text-slate-500 dark:text-slate-400">
                    @{user.username}
                  </span>
                </span>
              </button>
              {user.is_following && <span className="text-xs text-slate-500">Following</span>}
            </li>
          ))}
        </ul>
      )}

      {isOwn && (
        <div className="flex justify-end">
          <button type="button" onClick={() => navigate('settings')} className={btnDanger}>
            Account settings
          </button>
        </div>
      )}
    </div>
  );
}
