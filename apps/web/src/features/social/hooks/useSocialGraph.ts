import { useCallback, useEffect, useState } from 'react';

import {
  acceptFollowRequest,
  fetchProfile,
  followUser,
  getIncomingFollowRequests,
  getSuggestedUsers,
  rejectFollowRequest,
  searchUsers,
  unfollowUser,
} from '../api';
import type {
  FollowRequest,
  RelationshipStatus,
  SearchUser,
  SuggestedUser,
  UserProfile,
} from '../types';

function errorMessage(cause: unknown): string {
  return cause instanceof Error ? cause.message : 'Something went wrong. Please try again.';
}

export interface SocialGraph {
  readonly profile: UserProfile | null;
  readonly suggestions: readonly SuggestedUser[];
  readonly requests: readonly FollowRequest[];
  readonly results: readonly SearchUser[];
  readonly query: string;
  readonly loading: boolean;
  readonly searchLoading: boolean;
  readonly error: string | null;
  readonly busyId: string | null;
  readonly setQuery: (value: string) => void;
  readonly statusFor: (userId: string) => RelationshipStatus;
  readonly follow: (targetUserId: string) => Promise<void>;
  readonly unfollow: (targetUserId: string) => Promise<void>;
  readonly accept: (followerId: string) => Promise<void>;
  readonly reject: (followerId: string) => Promise<void>;
}

export function useSocialGraph(currentUserId: string): SocialGraph {
  const [profile, setProfile] = useState<UserProfile | null>(null);
  const [suggestions, setSuggestions] = useState<readonly SuggestedUser[]>([]);
  const [requests, setRequests] = useState<readonly FollowRequest[]>([]);
  const [results, setResults] = useState<readonly SearchUser[]>([]);
  const [statuses, setStatuses] = useState<Readonly<Record<string, RelationshipStatus>>>({});
  const [query, setQuery] = useState('');
  const [loading, setLoading] = useState(true);
  const [searchLoading, setSearchLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;

    Promise.all([fetchProfile(currentUserId), getSuggestedUsers(), getIncomingFollowRequests()])
      .then(([nextProfile, nextSuggestions, nextRequests]) => {
        if (cancelled) {
          return;
        }
        setProfile(nextProfile);
        setSuggestions(nextSuggestions);
        setRequests(nextRequests);
        setLoading(false);
      })
      .catch((cause: unknown) => {
        if (cancelled) {
          return;
        }
        setError(errorMessage(cause));
        setLoading(false);
      });

    return () => {
      cancelled = true;
    };
  }, [currentUserId]);

  useEffect(() => {
    const term = query.trim();
    if (!term) {
      return;
    }

    let cancelled = false;
    const timer = setTimeout(() => {
      setSearchLoading(true);
      searchUsers(term)
        .then((rows) => {
          if (cancelled) {
            return;
          }
          setResults(rows);
          setStatuses((previous) => {
            const next: Record<string, RelationshipStatus> = { ...previous };
            for (const row of rows) {
              next[row.id] = row.relationship_status;
            }
            return next;
          });
        })
        .catch((cause: unknown) => {
          if (!cancelled) {
            setError(errorMessage(cause));
          }
        })
        .finally(() => {
          if (!cancelled) {
            setSearchLoading(false);
          }
        });
    }, 250);

    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [query]);

  const updateQuery = useCallback((value: string) => {
    setQuery(value);
    if (!value.trim()) {
      setResults([]);
      setSearchLoading(false);
    }
  }, []);

  const refreshProfile = useCallback(async () => {
    try {
      const fresh = await fetchProfile(currentUserId);
      setProfile(fresh);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  }, [currentUserId]);

  const follow = useCallback(
    async (targetUserId: string) => {
      setBusyId(targetUserId);
      setError(null);
      try {
        const status = await followUser(targetUserId);
        setStatuses((previous) => ({ ...previous, [targetUserId]: status }));
        setSuggestions((previous) => previous.filter((user) => user.id !== targetUserId));
        await refreshProfile();
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      } finally {
        setBusyId(null);
      }
    },
    [refreshProfile],
  );

  const unfollow = useCallback(
    async (targetUserId: string) => {
      setBusyId(targetUserId);
      setError(null);
      try {
        await unfollowUser(targetUserId);
        setStatuses((previous) => ({ ...previous, [targetUserId]: 'none' }));
        await refreshProfile();
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      } finally {
        setBusyId(null);
      }
    },
    [refreshProfile],
  );

  const accept = useCallback(
    async (followerId: string) => {
      setBusyId(followerId);
      setError(null);
      try {
        await acceptFollowRequest(followerId);
        setRequests((previous) => previous.filter((request) => request.follower_id !== followerId));
        await refreshProfile();
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      } finally {
        setBusyId(null);
      }
    },
    [refreshProfile],
  );

  const reject = useCallback(async (followerId: string) => {
    setBusyId(followerId);
    setError(null);
    try {
      await rejectFollowRequest(followerId);
      setRequests((previous) => previous.filter((request) => request.follower_id !== followerId));
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusyId(null);
    }
  }, []);

  const statusFor = useCallback(
    (userId: string): RelationshipStatus => statuses[userId] ?? 'none',
    [statuses],
  );

  return {
    profile,
    suggestions,
    requests,
    results,
    query,
    loading,
    searchLoading,
    error,
    busyId,
    setQuery: updateQuery,
    statusFor,
    follow,
    unfollow,
    accept,
    reject,
  };
}
