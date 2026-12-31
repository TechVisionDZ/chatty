import { useCallback, useEffect, useState } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import {
  fetchFriendRequests,
  fetchFriends,
  fetchHiddenUsers,
  removeFriend,
  respondFriendRequest,
  sendFriendRequest,
  unhideUser,
  type FriendRequestRow,
  type FriendUser,
  type HiddenUserRow,
} from '@/features/relationships/api';
import { searchUsers } from '@/features/social/api';
import type { SearchUser } from '@/features/social/types';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

type Tab = 'friends' | 'requests' | 'hidden';

interface FriendsPageProps {
  readonly currentUserId: string;
}

export function FriendsPage({ currentUserId }: FriendsPageProps) {
  const [tab, setTab] = useState<Tab>('friends');
  const [friends, setFriends] = useState<readonly FriendUser[]>([]);
  const [requests, setRequests] = useState<readonly FriendRequestRow[]>([]);
  const [hidden, setHidden] = useState<readonly HiddenUserRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [query, setQuery] = useState('');
  const [results, setResults] = useState<readonly SearchUser[]>([]);
  const [searching, setSearching] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [nextFriends, nextRequests, nextHidden] = await Promise.all([
        fetchFriends(),
        fetchFriendRequests(),
        fetchHiddenUsers(),
      ]);
      setFriends(nextFriends);
      setRequests(nextRequests);
      setHidden(nextHidden);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, []);

  useAsyncEffect(load, [load]);

  useEffect(() => {
    const term = query.trim();
    if (!term) {
      return;
    }
    let cancelled = false;
    const timer = window.setTimeout(() => {
      if (cancelled) return;
      setSearching(true);
      searchUsers(term, { limit: 12 })
        .then((rows) => {
          if (!cancelled) {
            setResults(rows.filter((row) => row.id !== currentUserId));
          }
        })
        .catch(() => undefined)
        .finally(() => {
          if (!cancelled) {
            setSearching(false);
          }
        });
    }, 250);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [query, currentUserId]);

  const act = async (action: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await action();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const sendRequest = (user: SearchUser) =>
    act(async () => {
      await sendFriendRequest(user.id);
      setNotice(`Friend request sent to @${user.username}.`);
      setQuery('');
      setResults([]);
    });

  return (
    <div className="mx-auto max-w-3xl space-y-5">
      <div>
        <h1 className="text-2xl font-semibold tracking-tight">Friends</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Manage friend requests and accounts you have hidden.
        </p>
      </div>

      {error && (
        <div
          role="alert"
          className="rounded-xl border border-red-500/20 bg-red-500/10 p-3 text-sm text-red-600 dark:text-red-400"
        >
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

      <form
        onSubmit={(event) => {
          event.preventDefault();
          const first = results[0];
          if (first) {
            void sendRequest(first);
          }
        }}
        className="flex gap-2"
      >
        <input
          type="search"
          value={query}
          onChange={(event) => {
            const next = event.target.value;
            setQuery(next);
            if (!next.trim()) {
              setResults([]);
              setSearching(false);
            }
          }}
          placeholder="Find people by username or name"
          className={inputClass}
          aria-label="Search people to add as friends"
        />
        <button type="submit" disabled={busy || !results[0]} className={btnPrimary}>
          Add friend
        </button>
      </form>
      {searching && <p className="text-xs text-slate-500">Searching…</p>}
      {results.length > 0 && (
        <ul className="divide-y divide-slate-200 rounded-2xl border border-slate-200 bg-white/80 dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900/60">
          {results.map((user) => (
            <li key={user.id} className="flex items-center gap-2 p-2.5">
              <Avatar name={user.display_name} url={user.avatar_url} size="sm" />
              <div className="min-w-0 flex-1">
                <button
                  type="button"
                  onClick={() => navigate(`u/${user.id}`)}
                  className="block truncate text-sm font-medium hover:underline"
                >
                  {user.display_name}
                </button>
                <p className="truncate text-xs text-slate-500">@{user.username}</p>
              </div>
              <button
                type="button"
                disabled={busy}
                onClick={() => void sendRequest(user)}
                className={btnSecondary}
              >
                Add friend
              </button>
            </li>
          ))}
        </ul>
      )}

      <div className="flex gap-2" role="tablist" aria-label="Friends sections">
        {(
          [
            ['friends', `Friends (${friends.length})`],
            ['requests', `Requests (${requests.length})`],
            ['hidden', `Hidden (${hidden.length})`],
          ] as const
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={tab === key ? btnPrimary : btnSecondary}
          >
            {label}
          </button>
        ))}
      </div>

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading…
        </p>
      ) : tab === 'friends' ? (
        friends.length === 0 ? (
          <p className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700">
            No friends yet. Search for people above or visit their profile.
          </p>
        ) : (
          <ul className="divide-y divide-slate-200 rounded-2xl border border-slate-200 bg-white/80 dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900/60">
            {friends.map((user) => (
              <li key={user.id} className="flex flex-wrap items-center gap-2 p-3">
                <Avatar name={user.display_name} url={user.avatar_url} size="sm" />
                <button
                  type="button"
                  onClick={() => navigate(`u/${user.id}`)}
                  className="text-sm font-semibold hover:underline"
                >
                  {user.display_name}
                </button>
                <span className="text-xs text-slate-500">@{user.username}</span>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    void act(async () => {
                      if (window.confirm(`Remove ${user.display_name} from friends?`)) {
                        await removeFriend(user.id);
                        await load();
                      }
                    })
                  }
                  className={`${btnSecondary} ml-auto`}
                >
                  Remove friend
                </button>
              </li>
            ))}
          </ul>
        )
      ) : tab === 'requests' ? (
        requests.length === 0 ? (
          <p className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700">
            No pending friend requests.
          </p>
        ) : (
          <ul className="divide-y divide-slate-200 rounded-2xl border border-slate-200 bg-white/80 dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900/60">
            {requests.map((request) => (
              <li key={request.id} className="flex flex-wrap items-center gap-2 p-3">
                <Avatar name={request.display_name} url={request.avatar_url} size="sm" />
                <button
                  type="button"
                  onClick={() => navigate(`u/${request.requester_id}`)}
                  className="text-sm font-semibold hover:underline"
                >
                  {request.display_name}
                </button>
                <span className="text-xs text-slate-500">
                  @{request.username} · {formatRelativeTime(request.created_at)}
                </span>
                <div className="ml-auto flex gap-2">
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void act(async () => {
                        await respondFriendRequest(request.id, true);
                        await load();
                      })
                    }
                    className={btnPrimary}
                  >
                    Accept
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void act(async () => {
                        await respondFriendRequest(request.id, false);
                        await load();
                      })
                    }
                    className={btnSecondary}
                  >
                    Decline
                  </button>
                </div>
              </li>
            ))}
          </ul>
        )
      ) : hidden.length === 0 ? (
        <p className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700">
          You have not hidden any accounts.
        </p>
      ) : (
        <ul className="divide-y divide-slate-200 rounded-2xl border border-slate-200 bg-white/80 dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900/60">
          {hidden.map((user) => (
            <li key={user.id} className="flex flex-wrap items-center gap-2 p-3">
              <Avatar name={user.display_name} url={user.avatar_url} size="sm" />
              <button
                type="button"
                onClick={() => navigate(`u/${user.id}`)}
                className="text-sm font-semibold hover:underline"
              >
                {user.display_name}
              </button>
              <span className="text-xs text-slate-500">
                @{user.username} · hidden {formatRelativeTime(user.hidden_at)}
              </span>
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  void act(async () => {
                    await unhideUser(user.id);
                    await load();
                  })
                }
                className={`${btnSecondary} ml-auto`}
              >
                Unhide
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
