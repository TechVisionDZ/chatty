import { UserProfileCard } from '@/features/profile';

import { useSocialGraph } from '../hooks/useSocialGraph';
import type { RelationshipStatus } from '../types';

function statusActionLabel(status: RelationshipStatus): string {
  switch (status) {
    case 'accepted':
      return 'Unfollow';
    case 'pending':
      return 'Cancel request';
    default:
      return 'Follow';
  }
}

interface PersonRowProps {
  readonly userId: string;
  readonly username: string;
  readonly displayName: string;
  readonly avatarUrl: string | null;
  readonly meta: string;
  readonly status: RelationshipStatus;
  readonly busy: boolean;
  readonly onFollow: (userId: string) => Promise<void>;
  readonly onUnfollow: (userId: string) => Promise<void>;
}

function PersonRow({
  userId,
  username,
  displayName,
  avatarUrl,
  meta,
  status,
  busy,
  onFollow,
  onUnfollow,
}: PersonRowProps) {
  const label = statusActionLabel(status);

  return (
    <li className="flex items-center justify-between gap-4 rounded-xl border border-slate-200/70 bg-white/70 p-4 dark:border-slate-800/70 dark:bg-slate-900/50">
      <div className="flex min-w-0 items-center gap-3">
        {avatarUrl ? (
          <img src={avatarUrl} alt="" className="h-10 w-10 rounded-full object-cover" />
        ) : (
          <div
            aria-hidden="true"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-gradient-to-tr from-electric-blue-500 to-ice-cyan-500 text-sm font-bold text-white"
          >
            {displayName.charAt(0).toUpperCase()}
          </div>
        )}
        <div className="min-w-0">
          <p className="truncate font-semibold text-slate-900 dark:text-white">{displayName}</p>
          <p className="truncate text-sm text-slate-500 dark:text-slate-400">
            @{username} · {meta}
          </p>
        </div>
      </div>
      <button
        type="button"
        disabled={busy}
        aria-label={`${label} @${username}`}
        onClick={() => {
          if (status === 'none') {
            void onFollow(userId);
          } else {
            void onUnfollow(userId);
          }
        }}
        className={
          status === 'none'
            ? 'glass-button shrink-0 rounded-lg px-4 py-2 text-sm disabled:opacity-50'
            : 'shrink-0 rounded-lg border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 transition-colors hover:bg-slate-100 disabled:opacity-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800'
        }
      >
        {busy ? 'Working…' : label}
      </button>
    </li>
  );
}

export function SocialHome({ currentUserId }: { readonly currentUserId: string }) {
  const graph = useSocialGraph(currentUserId);
  const hasQuery = graph.query.trim().length > 0;

  if (graph.loading && !graph.profile) {
    return (
      <p role="status" className="text-sm text-slate-500 dark:text-slate-400">
        Loading your profile…
      </p>
    );
  }

  if (!graph.profile) {
    return (
      <div
        role="alert"
        className="rounded-xl border border-red-500/20 bg-red-500/10 p-4 text-sm text-red-600 dark:text-red-400"
      >
        {graph.error ?? 'Your profile could not be loaded.'}
      </div>
    );
  }

  return (
    <div className="space-y-8">
      {graph.error && (
        <div
          role="alert"
          className="rounded-xl border border-red-500/20 bg-red-500/10 p-4 text-sm text-red-600 dark:text-red-400"
        >
          {graph.error}
        </div>
      )}

      <section aria-labelledby="profile-heading" className="space-y-3">
        <h1 id="profile-heading" className="text-2xl font-semibold tracking-tight">
          Your profile
        </h1>
        <UserProfileCard
          username={graph.profile.username}
          displayName={graph.profile.display_name}
          bio={graph.profile.bio ?? undefined}
          avatarUrl={graph.profile.avatar_url ?? undefined}
          followersCount={graph.profile.followers_count}
          followingCount={graph.profile.following_count}
          isPrivate={graph.profile.is_private}
        />
      </section>

      {graph.requests.length > 0 && (
        <section aria-labelledby="requests-heading" className="space-y-3">
          <h2 id="requests-heading" className="text-lg font-semibold tracking-tight">
            Follow requests
          </h2>
          <ul className="space-y-2">
            {graph.requests.map((request) => (
              <li
                key={request.follower_id}
                className="flex items-center justify-between gap-4 rounded-xl border border-slate-200/70 bg-white/70 p-4 dark:border-slate-800/70 dark:bg-slate-900/50"
              >
                <div className="min-w-0">
                  <p className="truncate font-semibold text-slate-900 dark:text-white">
                    {request.display_name}
                  </p>
                  <p className="truncate text-sm text-slate-500 dark:text-slate-400">
                    @{request.username}
                  </p>
                </div>
                <div className="flex shrink-0 gap-2">
                  <button
                    type="button"
                    disabled={graph.busyId === request.follower_id}
                    aria-label={`Accept request from @${request.username}`}
                    onClick={() => void graph.accept(request.follower_id)}
                    className="glass-button rounded-lg px-3 py-2 text-sm disabled:opacity-50"
                  >
                    Accept
                  </button>
                  <button
                    type="button"
                    disabled={graph.busyId === request.follower_id}
                    aria-label={`Reject request from @${request.username}`}
                    onClick={() => void graph.reject(request.follower_id)}
                    className="rounded-lg border border-slate-300 px-3 py-2 text-sm font-medium text-slate-700 transition-colors hover:bg-slate-100 disabled:opacity-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
                  >
                    Reject
                  </button>
                </div>
              </li>
            ))}
          </ul>
        </section>
      )}

      <section aria-labelledby="discover-heading" className="space-y-3">
        <h2 id="discover-heading" className="text-lg font-semibold tracking-tight">
          Discover people
        </h2>
        <div>
          <label
            htmlFor="people-search"
            className="mb-1.5 block text-xs font-semibold tracking-wider text-slate-600 uppercase dark:text-slate-400"
          >
            Search people
          </label>
          <input
            id="people-search"
            type="search"
            value={graph.query}
            onChange={(event) => graph.setQuery(event.target.value)}
            placeholder="Search by username or display name"
            className="w-full rounded-xl border border-slate-200 bg-white/70 px-4 py-3 text-sm focus:ring-2 focus:ring-electric-blue-500 focus:outline-none dark:border-slate-800 dark:bg-slate-900/60"
          />
        </div>
        {hasQuery && (
          <div aria-live="polite">
            {graph.searchLoading ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">Searching…</p>
            ) : graph.results.length === 0 ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">No people found.</p>
            ) : (
              <ul className="space-y-2">
                {graph.results.map((user) => (
                  <PersonRow
                    key={user.id}
                    userId={user.id}
                    username={user.username}
                    displayName={user.display_name}
                    avatarUrl={user.avatar_url}
                    meta={
                      user.is_private
                        ? `${user.followers_count} followers · Private`
                        : `${user.followers_count} followers`
                    }
                    status={graph.statusFor(user.id)}
                    busy={graph.busyId === user.id}
                    onFollow={graph.follow}
                    onUnfollow={graph.unfollow}
                  />
                ))}
              </ul>
            )}
          </div>
        )}
      </section>

      <section aria-labelledby="suggested-heading" className="space-y-3">
        <h2 id="suggested-heading" className="text-lg font-semibold tracking-tight">
          Suggested for you
        </h2>
        {graph.suggestions.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            No suggestions right now. Try searching for people.
          </p>
        ) : (
          <ul className="space-y-2">
            {graph.suggestions.map((user) => (
              <PersonRow
                key={user.id}
                userId={user.id}
                username={user.username}
                displayName={user.display_name}
                avatarUrl={user.avatar_url}
                meta={
                  user.mutual_count > 0
                    ? `${user.mutual_count} mutual · ${user.followers_count} followers`
                    : `${user.followers_count} followers`
                }
                status="none"
                busy={graph.busyId === user.id}
                onFollow={graph.follow}
                onUnfollow={graph.unfollow}
              />
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
