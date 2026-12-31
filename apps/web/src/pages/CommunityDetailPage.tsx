import { useCallback, useEffect, useState } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { Modal } from '@/components/ui/Modal';
import {
  alertClass,
  btnDanger,
  btnPrimary,
  btnSecondary,
  inputClass,
} from '@/components/ui/styles';
import {
  approveCommunityRequest,
  fetchCommunityDetail,
  inviteToCommunity,
  joinCommunity,
  leaveCommunity,
  rejectCommunityRequest,
  removeCommunityMember,
  setCommunityBan,
  setCommunityMemberRole,
  updateCommunity,
  uploadCommunityImage,
  type CommunityDetailPayload,
  type CommunityMember,
  type CommunityRole,
} from '@/features/communities/api';
import { fetchFeed } from '@/features/content/api';
import { PostCard } from '@/features/content/components/PostCard';
import { PostComposer } from '@/features/content/components/PostComposer';
import type { Post } from '@/features/content/types';
import { reportContent } from '@/features/moderation/api';
import { fetchProfileById } from '@/features/profile/api';
import { searchUsers } from '@/features/social/api';
import type { SearchUser } from '@/features/social/types';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface CommunityDetailPageProps {
  readonly currentUserId: string;
  readonly communityId: string;
}

export function CommunityDetailPage({ currentUserId, communityId }: CommunityDetailPageProps) {
  const [payload, setPayload] = useState<CommunityDetailPayload | null>(null);
  const [posts, setPosts] = useState<readonly Post[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [inviteOpen, setInviteOpen] = useState(false);
  const [inviteQuery, setInviteQuery] = useState('');
  const [inviteResults, setInviteResults] = useState<readonly SearchUser[]>([]);
  const [profile, setProfile] = useState<{
    display_name: string;
    avatar_url: string | null;
    cover_url?: string | null;
  } | null>(null);
  const [editing, setEditing] = useState(false);
  const [editName, setEditName] = useState('');
  const [editDescription, setEditDescription] = useState('');
  const [editRules, setEditRules] = useState('');
  const [editPrivate, setEditPrivate] = useState(false);

  const load = useCallback(async () => {
    try {
      const [next, nextPosts] = await Promise.all([
        fetchCommunityDetail(communityId, currentUserId),
        fetchFeed(currentUserId, { communityId, limit: 20 }).catch(() => [] as Post[]),
      ]);
      setPayload(next);
      setPosts(nextPosts);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [communityId, currentUserId]);

  useAsyncEffect(async () => {
    await load();
    const me = await fetchProfileById(currentUserId).catch(() => null);
    if (me) {
      setProfile({
        display_name: me.display_name,
        avatar_url: me.avatar_url,
        cover_url: me.cover_url,
      });
    }
  }, [load, currentUserId]);

  useEffect(() => {
    const term = inviteQuery.trim();
    let cancelled = false;
    const timer = setTimeout(
      () => {
        if (!term) {
          setInviteResults([]);
          return;
        }
        searchUsers(term, { limit: 10 })
          .then((rows) => {
            if (!cancelled) {
              setInviteResults(rows);
            }
          })
          .catch(() => undefined);
      },
      term ? 250 : 0,
    );
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [inviteQuery]);

  const act = async (action: () => Promise<unknown>, successNotice?: string) => {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await action();
      if (successNotice) {
        setNotice(successNotice);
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
        Loading community…
      </p>
    );
  }

  if (!payload || !payload.community) {
    return (
      <div className="mx-auto max-w-2xl space-y-4">
        <button type="button" onClick={() => navigate('communities')} className={btnSecondary}>
          ← All communities
        </button>
        <div role="alert" className={alertClass}>
          {error ?? 'This community is private or does not exist.'}
        </div>
      </div>
    );
  }

  const { community, members, myMembership, isModerator } = payload;
  const isActiveMember = myMembership?.status === 'active';
  const isPending = myMembership?.status === 'pending';
  const canPost = isActiveMember;
  const pendingMembers = members.filter((member) => member.status === 'pending');
  const activeMembers = members.filter((member) => member.status === 'active');
  const bannedMembers = members.filter((member) => member.status === 'banned');

  const startEdit = () => {
    if (!payload?.community) {
      return;
    }
    setEditName(payload.community.name);
    setEditDescription(payload.community.description ?? '');
    setEditRules(payload.community.rules ?? '');
    setEditPrivate(payload.community.is_private);
    setEditing(true);
  };

  const saveEdit = async () => {
    await act(
      () =>
        updateCommunity(community.id, {
          name: editName.trim(),
          description: editDescription.trim() || null,
          rules: editRules.trim() || null,
          is_private: editPrivate,
        }),
      'Group updated.',
    );
    setEditing(false);
  };

  const uploadImage = async (kind: 'avatar' | 'cover', file: File | null) => {
    if (!file) {
      return;
    }
    await act(
      () => uploadCommunityImage(kind, community.id, currentUserId, file),
      kind === 'avatar' ? 'Group picture updated.' : 'Group cover updated.',
    );
  };

  const invite = async (user: SearchUser) => {
    await act(() => inviteToCommunity(community.id, user.id), `Invited @${user.username}.`);
    setInviteOpen(false);
    setInviteQuery('');
  };

  const memberRow = (member: CommunityMember) => (
    <li
      key={member.user_id}
      className="flex flex-wrap items-center gap-2 rounded-xl border border-slate-200/70 bg-white/70 p-3 text-sm dark:border-slate-800/70 dark:bg-slate-900/50"
    >
      <Avatar
        name={member.display_name ?? member.username ?? '?'}
        url={member.avatar_url}
        size="xs"
      />
      <button
        type="button"
        onClick={() => navigate(`u/${member.user_id}`)}
        className="font-medium hover:underline"
      >
        {member.display_name ?? member.username ?? member.user_id}
      </button>
      {member.username && <span className="text-xs text-slate-500">@{member.username}</span>}
      <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-medium uppercase dark:bg-slate-800">
        {member.role}
      </span>
      {member.status !== 'active' && (
        <span className="rounded-full bg-amber-500/15 px-2 py-0.5 text-[10px] font-medium text-amber-700 uppercase dark:text-amber-300">
          {member.status}
        </span>
      )}
      {isModerator && member.role !== 'owner' && member.status === 'active' && (
        <span className="ml-auto flex flex-wrap gap-1.5">
          {(['promote', 'moderator', 'member'] as const).map((role) =>
            role === 'promote' ? (
              (myMembership?.role === 'owner' || myMembership?.role === 'admin') &&
              member.role === 'member' ? (
                <button
                  key={role}
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    void act(() =>
                      setCommunityMemberRole(
                        community.id,
                        member.user_id,
                        myMembership?.role === 'owner' ? 'admin' : 'moderator',
                      ),
                    )
                  }
                  className="rounded-md border border-slate-300 px-2 py-1 text-xs hover:bg-slate-100 dark:border-slate-700 dark:hover:bg-slate-800"
                >
                  {myMembership?.role === 'owner' ? 'Make admin' : 'Make moderator'}
                </button>
              ) : null
            ) : member.role === role ? null : (
              <button
                key={role}
                type="button"
                disabled={busy || (role === 'moderator' && myMembership?.role === 'moderator')}
                onClick={() =>
                  void act(() =>
                    setCommunityMemberRole(community.id, member.user_id, role as CommunityRole),
                  )
                }
                className="rounded-md border border-slate-300 px-2 py-1 text-xs hover:bg-slate-100 disabled:opacity-40 dark:border-slate-700 dark:hover:bg-slate-800"
              >
                Make {role}
              </button>
            ),
          )}
          <button
            type="button"
            disabled={busy}
            onClick={() => void act(() => setCommunityBan(community.id, member.user_id, true))}
            className="rounded-md border border-red-500/30 px-2 py-1 text-xs text-red-500 hover:bg-red-500/10"
          >
            Ban
          </button>
          <button
            type="button"
            disabled={busy}
            onClick={() => {
              if (window.confirm('Remove this member?')) {
                void act(() => removeCommunityMember(community.id, member.user_id));
              }
            }}
            className="rounded-md border border-red-500/30 px-2 py-1 text-xs text-red-500 hover:bg-red-500/10"
          >
            Remove
          </button>
        </span>
      )}
    </li>
  );

  return (
    <div className="mx-auto max-w-3xl space-y-5">
      <button type="button" onClick={() => navigate('communities')} className={btnSecondary}>
        ← All communities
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
        {community.cover_url ? (
          <img src={community.cover_url} alt="" className="h-32 w-full object-cover sm:h-44" />
        ) : (
          <div className="h-24 w-full bg-gradient-to-r from-violet-500/60 via-electric-blue-500/60 to-ice-cyan-500/60 sm:h-32" />
        )}
        <div className="space-y-3 p-4">
          <div className="flex flex-wrap items-start gap-3">
            <Avatar name={community.name} url={community.avatar_url} size="lg" />
            <div className="min-w-0 flex-1">
              <h1 className="text-xl font-semibold tracking-tight">{community.name}</h1>
              <p className="text-xs text-slate-500 dark:text-slate-400">
                c/{community.slug} · {community.is_private ? 'Private' : 'Public'} ·{' '}
                {community.members_count} members
              </p>
              {community.description && (
                <p className="mt-2 text-sm whitespace-pre-wrap text-slate-700 dark:text-slate-200">
                  {community.description}
                </p>
              )}
            </div>
          </div>
          <div className="flex flex-wrap gap-2">
            {!isActiveMember && !isPending && (
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  void act(async () => {
                    const result = await joinCommunity(community.id);
                    setNotice(
                      result === 'pending'
                        ? 'Join request sent. A moderator will review it.'
                        : 'You joined the community.',
                    );
                  })
                }
                className={btnPrimary}
              >
                {community.is_private ? 'Request to join' : 'Join community'}
              </button>
            )}
            {isPending && (
              <>
                <span className="rounded-lg bg-amber-500/10 px-3 py-2 text-sm text-amber-700 dark:text-amber-300">
                  Your join request is pending approval.
                </span>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    void act(() => leaveCommunity(community.id), 'Join request withdrawn.')
                  }
                  className={btnSecondary}
                >
                  Withdraw request
                </button>
              </>
            )}
            {isActiveMember && myMembership?.role !== 'owner' && (
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  void act(() => leaveCommunity(community.id), 'You left the community.')
                }
                className={btnSecondary}
              >
                Leave community
              </button>
            )}
            {isModerator && (
              <>
                <button type="button" onClick={startEdit} className={btnSecondary}>
                  Manage group
                </button>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => setInviteOpen(true)}
                  className={btnSecondary}
                >
                  Invite people
                </button>
              </>
            )}
            <button
              type="button"
              onClick={() =>
                void (async () => {
                  const details = window.prompt('Why are you reporting this community?');
                  if (details === null) {
                    return;
                  }
                  try {
                    await reportContent('community', community.id, 'other', details);
                    setNotice('Thanks — our moderation team will review this community.');
                  } catch (cause: unknown) {
                    setError(errorMessage(cause));
                  }
                })()
              }
              className="ml-auto rounded-lg px-3 py-2 text-xs text-slate-500 hover:bg-red-500/10 hover:text-red-500"
            >
              Report
            </button>
          </div>
          {community.rules && (
            <details className="rounded-xl border border-slate-200/70 p-3 text-sm dark:border-slate-800/70">
              <summary className="cursor-pointer font-medium">Community rules</summary>
              <p className="mt-2 whitespace-pre-wrap text-slate-600 dark:text-slate-300">
                {community.rules}
              </p>
            </details>
          )}
        </div>
      </section>

      {isModerator && editing && (
        <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
          <h2 className="text-base font-semibold">Manage group</h2>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className="text-xs font-semibold text-slate-500 uppercase">Group picture</span>
              <input
                type="file"
                accept="image/jpeg,image/png,image/webp,image/gif"
                disabled={busy}
                onChange={(event) => void uploadImage('avatar', event.target.files?.[0] ?? null)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className="text-xs font-semibold text-slate-500 uppercase">Group cover</span>
              <input
                type="file"
                accept="image/jpeg,image/png,image/webp,image/gif"
                disabled={busy}
                onChange={(event) => void uploadImage('cover', event.target.files?.[0] ?? null)}
                className={inputClass}
              />
            </label>
          </div>
          <label className="block">
            <span className="text-xs font-semibold text-slate-500 uppercase">Name</span>
            <input
              value={editName}
              onChange={(event) => setEditName(event.target.value)}
              maxLength={80}
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className="text-xs font-semibold text-slate-500 uppercase">Description</span>
            <textarea
              value={editDescription}
              onChange={(event) => setEditDescription(event.target.value)}
              rows={3}
              maxLength={1000}
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className="text-xs font-semibold text-slate-500 uppercase">Rules</span>
            <textarea
              value={editRules}
              onChange={(event) => setEditRules(event.target.value)}
              rows={3}
              maxLength={2000}
              className={inputClass}
            />
          </label>
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={editPrivate}
              onChange={(event) => setEditPrivate(event.target.checked)}
            />
            Private group
          </label>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              disabled={busy}
              onClick={() => void saveEdit()}
              className={btnPrimary}
            >
              Save group
            </button>
            <button type="button" onClick={() => setEditing(false)} className={btnSecondary}>
              Close
            </button>
          </div>
        </section>
      )}

      {isModerator && pendingMembers.length > 0 && (
        <section aria-labelledby="pending-heading" className="space-y-2">
          <h2 id="pending-heading" className="text-lg font-semibold">
            Pending join requests
          </h2>
          <ul className="space-y-2">
            {pendingMembers.map((member) => (
              <li
                key={member.user_id}
                className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-amber-500/30 bg-amber-500/5 p-3 text-sm"
              >
                <span>
                  <strong>{member.display_name ?? member.user_id}</strong>
                  {member.username ? ` @${member.username}` : ''}
                </span>
                <span className="flex gap-2">
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void act(
                        () => approveCommunityRequest(community.id, member.user_id),
                        'Request approved.',
                      )
                    }
                    className={btnPrimary}
                  >
                    Approve
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void act(
                        () => rejectCommunityRequest(community.id, member.user_id),
                        'Request rejected.',
                      )
                    }
                    className={btnSecondary}
                  >
                    Reject
                  </button>
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}

      {isActiveMember && canPost && profile && (
        <PostComposer
          currentUserId={currentUserId}
          displayName={profile.display_name}
          avatarUrl={profile.avatar_url}
          communityId={community.id}
          quotedPost={null}
          onCreated={load}
        />
      )}

      <section aria-labelledby="posts-heading" className="space-y-3">
        <h2 id="posts-heading" className="text-lg font-semibold">
          Community posts
        </h2>
        {posts.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            No posts in this community yet.
          </p>
        ) : (
          <div className="space-y-4">
            {posts.map((post) => (
              <PostCard key={post.id} post={post} currentUserId={currentUserId} onChanged={load} />
            ))}
          </div>
        )}
      </section>

      <section aria-labelledby="members-heading" className="space-y-2">
        <h2 id="members-heading" className="text-lg font-semibold">
          Members ({activeMembers.length})
        </h2>
        {activeMembers.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Member list is only visible to members.
          </p>
        ) : (
          <ul className="space-y-2">{activeMembers.map(memberRow)}</ul>
        )}
        {isModerator && bannedMembers.length > 0 && (
          <>
            <h3 className="pt-2 text-sm font-semibold text-slate-500 uppercase">Banned</h3>
            <ul className="space-y-2">
              {bannedMembers.map((member) => (
                <li
                  key={member.user_id}
                  className="flex items-center justify-between gap-2 rounded-xl border border-red-500/20 bg-red-500/5 p-3 text-sm"
                >
                  <span>
                    {member.display_name ?? member.user_id}{' '}
                    {member.username ? `@${member.username}` : ''}
                  </span>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void act(
                        () => setCommunityBan(community.id, member.user_id, false),
                        'Ban lifted.',
                      )
                    }
                    className={btnDanger}
                  >
                    Unban
                  </button>
                </li>
              ))}
            </ul>
          </>
        )}
        {myMembership?.status === 'invited' && (
          <p className="text-sm text-amber-700">You have a pending invitation to this community.</p>
        )}
        {!myMembership && community.is_private && (
          <p className="text-sm text-slate-500">
            Only members can see who belongs to a private community.
          </p>
        )}
      </section>

      <Modal open={inviteOpen} title="Invite to community" onClose={() => setInviteOpen(false)}>
        <div className="space-y-3">
          <label className="block">
            <span className="text-xs font-semibold tracking-wider text-slate-500 uppercase">
              Search people
            </span>
            <input
              type="search"
              value={inviteQuery}
              onChange={(event) => setInviteQuery(event.target.value)}
              placeholder="Username or display name"
              className={inputClass}
            />
          </label>
          <ul className="max-h-56 space-y-1 overflow-y-auto">
            {inviteResults.map((user) => (
              <li key={user.id}>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => void invite(user)}
                  className="flex w-full items-center gap-2 rounded-lg px-2 py-1.5 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800"
                >
                  <Avatar name={user.display_name} url={user.avatar_url} size="xs" />
                  <span className="truncate">
                    {user.display_name} <span className="text-slate-500">@{user.username}</span>
                  </span>
                  <span className="ml-auto text-xs text-electric-blue-600">Invite</span>
                </button>
              </li>
            ))}
          </ul>
          {inviteQuery.trim() && inviteResults.length === 0 && (
            <p className="text-xs text-slate-500">No matching people.</p>
          )}
          <p className="text-xs text-slate-400">
            Invitations expire after 14 days; invitees respond from their Communities page.
          </p>
        </div>
      </Modal>
    </div>
  );
}
