import { useCallback, useEffect, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { alertClass, btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import { searchCommunities, type CommunitySummary } from '@/features/communities/api';
import { fetchTrendingHashtags, searchPosts } from '@/features/content/api';
import { PostCard } from '@/features/content/components/PostCard';
import type { Post, TrendingTag } from '@/features/content/types';
import {
  acceptFollowRequest,
  followUser,
  rejectFollowRequest,
  searchUsers,
  unfollowUser,
} from '@/features/social/api';
import type { SearchUser } from '@/features/social/types';
import {
  fetchContentPreferences,
  fetchRecommendedAccounts,
  fetchRecommendedGroups,
  fetchRecommendedPages,
  fetchRecommendedPosts,
  type RecommendedAccount,
  type RecommendedGroup,
  type RecommendedPage,
  type RecommendedPost,
} from '@/features/recommendations/api';
import { RecommendationRail } from '@/features/recommendations/components/RecommendationRail';
import { errorMessage } from '@/lib/format';
import { navigate, type HashLocation } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface ExplorePageProps {
  readonly currentUserId: string;
  readonly location: HashLocation;
}

type Tab = 'posts' | 'people' | 'communities';

export function ExplorePage({ currentUserId, location }: ExplorePageProps) {
  const initialQuery = location.query.get('q') ?? '';
  const initialHashtag = location.query.get('tag');
  const [tab, setTab] = useState<Tab>(initialHashtag ? 'posts' : 'posts');
  const [query, setQuery] = useState(initialQuery || (initialHashtag ? `#${initialHashtag}` : ''));
  const [submitted, setSubmitted] = useState(initialQuery);
  const [hashtag, setHashtag] = useState<string | null>(initialHashtag);
  const [posts, setPosts] = useState<readonly Post[]>([]);
  const [people, setPeople] = useState<readonly SearchUser[]>([]);
  const [communities, setCommunities] = useState<readonly CommunitySummary[]>([]);
  const [trending, setTrending] = useState<readonly TrendingTag[]>([]);
  const [loading, setLoading] = useState(false);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [hasMore, setHasMore] = useState(false);
  const [page, setPage] = useState(0);
  const [recPosts, setRecPosts] = useState<readonly RecommendedPost[]>([]);
  const [recPages, setRecPages] = useState<readonly RecommendedPage[]>([]);
  const [recGroups, setRecGroups] = useState<readonly RecommendedGroup[]>([]);
  const [recAccounts, setRecAccounts] = useState<readonly RecommendedAccount[]>([]);
  const [showReasons, setShowReasons] = useState(true);
  const [recLoading, setRecLoading] = useState(true);

  useEffect(() => {
    fetchTrendingHashtags(10)
      .then(setTrending)
      .catch(() => undefined);
  }, []);

  const loadRecommendations = useCallback(async () => {
    setRecLoading(true);
    try {
      const [posts, pages, groups, accounts, prefs] = await Promise.all([
        fetchRecommendedPosts(currentUserId, 'explore', 10, 0).catch(() => [] as RecommendedPost[]),
        fetchRecommendedPages(4).catch(() => [] as RecommendedPage[]),
        fetchRecommendedGroups(4).catch(() => [] as RecommendedGroup[]),
        fetchRecommendedAccounts(4).catch(() => [] as RecommendedAccount[]),
        fetchContentPreferences(currentUserId).catch(() => null),
      ]);
      setRecPosts(posts);
      setRecPages(pages);
      setRecGroups(groups);
      setRecAccounts(accounts);
      setShowReasons(prefs?.show_explanations !== false);
    } finally {
      setRecLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(() => loadRecommendations(), [loadRecommendations, currentUserId]);

  const runSearch = useCallback(
    async (term: string, tag: string | null, activeTab: Tab, pageIndex: number) => {
      const trimmed = term.trim();
      if (activeTab === 'people' && !trimmed) {
        setPeople([]);
        return;
      }
      if (activeTab === 'communities' && !trimmed) {
        setCommunities([]);
        return;
      }
      if (activeTab === 'posts' && !trimmed && !tag) {
        setPosts([]);
        return;
      }
      setLoading(pageIndex === 0);
      setError(null);
      try {
        if (activeTab === 'posts') {
          const rows = await searchPosts(currentUserId, trimmed, tag, 20);
          setPosts((previous) => (pageIndex === 0 ? rows : [...previous, ...rows]));
          setHasMore(rows.length === 20);
          setPage(pageIndex);
        } else if (activeTab === 'people') {
          const rows = await searchUsers(trimmed, { limit: 30 });
          setPeople(rows);
        } else {
          const rows = await searchCommunities(trimmed, 30);
          setCommunities(rows);
        }
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      } finally {
        setLoading(false);
      }
    },
    [currentUserId],
  );

  useAsyncEffect(() => runSearch(submitted, hashtag, tab, 0), [runSearch, submitted, hashtag, tab]);

  const handleSearch = (event: FormEvent) => {
    event.preventDefault();
    const trimmed = query.trim();
    if (trimmed.startsWith('#') && trimmed.length > 1 && tab === 'posts') {
      setHashtag(trimmed.slice(1).toLowerCase());
      setSubmitted('');
    } else {
      setHashtag(null);
      setSubmitted(trimmed);
    }
  };

  const applyTag = (tag: string) => {
    setTab('posts');
    setQuery(`#${tag}`);
    setHashtag(tag);
    setSubmitted('');
  };

  const clearFilters = () => {
    setQuery('');
    setSubmitted('');
    setHashtag(null);
  };

  const handleFollow = async (person: SearchUser) => {
    setBusyId(person.id);
    setError(null);
    try {
      if (person.relationship_status === 'accepted') {
        await unfollowUser(person.id);
        setPeople((previous) =>
          previous.map((item) =>
            item.id === person.id
              ? {
                  ...item,
                  relationship_status: 'none',
                  followers_count: Math.max(0, item.followers_count - 1),
                }
              : item,
          ),
        );
      } else if (person.relationship_status === 'pending') {
        await rejectFollowRequest(person.id);
        setPeople((previous) =>
          previous.map((item) =>
            item.id === person.id ? { ...item, relationship_status: 'none' } : item,
          ),
        );
      } else {
        const status = await followUser(person.id);
        setPeople((previous) =>
          previous.map((item) =>
            item.id === person.id
              ? { ...item, relationship_status: status, followers_count: item.followers_count + 1 }
              : item,
          ),
        );
      }
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusyId(null);
    }
  };

  const actOnIncoming = async (person: SearchUser, accept: boolean) => {
    setBusyId(person.id);
    setError(null);
    try {
      if (accept) {
        await acceptFollowRequest(person.id);
      } else {
        await rejectFollowRequest(person.id);
      }
      setPeople((previous) =>
        previous.map((item) =>
          item.id === person.id
            ? {
                ...item,
                relationship_status: accept ? 'accepted' : 'none',
                followers_count: accept ? item.followers_count + 1 : item.followers_count,
              }
            : item,
        ),
      );
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusyId(null);
    }
  };

  const tabs: readonly { readonly id: Tab; readonly label: string }[] = [
    { id: 'posts', label: 'Posts' },
    { id: 'people', label: 'People' },
    { id: 'communities', label: 'Communities' },
  ];

  return (
    <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_260px]">
      <div className="min-w-0 space-y-5">
        <header className="space-y-1">
          <h1 className="text-2xl font-semibold tracking-tight">Explore</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Search public posts, people, and communities. Only content you are allowed to see is
            returned.
          </p>
        </header>

        <form onSubmit={handleSearch} role="search" className="flex gap-2">
          <label htmlFor="explore-search" className="sr-only">
            Search Chatty
          </label>
          <input
            id="explore-search"
            type="search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="Search posts, #hashtags, people, communities"
            className={inputClass}
          />
          <button type="submit" className={btnPrimary}>
            Search
          </button>
        </form>

        <div
          role="tablist"
          aria-label="Explore categories"
          className="flex gap-1 border-b border-slate-200 dark:border-slate-800"
        >
          {tabs.map((item) => (
            <button
              key={item.id}
              type="button"
              role="tab"
              aria-selected={tab === item.id}
              onClick={() => {
                setTab(item.id);
                if (item.id === 'posts') {
                  setHashtag(null);
                }
              }}
              className={
                tab === item.id
                  ? 'border-b-2 border-electric-blue-500 px-4 py-2 text-sm font-semibold text-electric-blue-600 dark:text-ice-cyan-400'
                  : 'border-b-2 border-transparent px-4 py-2 text-sm text-slate-500 hover:text-slate-800 dark:text-slate-400 dark:hover:text-slate-200'
              }
            >
              {item.label}
            </button>
          ))}
        </div>

        {hashtag && (
          <div className="flex items-center gap-2 text-sm">
            <span className="text-electric-blue-700 dark:text-ice-cyan-300 rounded-full bg-electric-blue-500/10 px-3 py-1 font-medium">
              #{hashtag}
            </span>
            <button
              type="button"
              onClick={clearFilters}
              className="text-xs text-slate-500 hover:underline"
            >
              Clear
            </button>
          </div>
        )}

        {error && (
          <div role="alert" className={alertClass}>
            {error}
          </div>
        )}

        {tab === 'posts' && (
          <div className="space-y-4">
            {!submitted && !hashtag ? (
              <div className="space-y-4">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <h2 className="text-base font-semibold">Recommended for you</h2>
                  <button
                    type="button"
                    onClick={() => navigate('content-preferences')}
                    className="text-xs text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
                  >
                    Adjust recommendations
                  </button>
                </div>
                <p className="text-sm text-slate-500 dark:text-slate-400">
                  Ideas and accounts beyond your network, ranked by your interests and activity.
                  Search below to find specific posts, people or groups.
                </p>
                {recLoading ? (
                  <p role="status" className="text-sm text-slate-500">
                    Loading recommendations…
                  </p>
                ) : recPosts.length === 0 ? (
                  <p className="text-sm text-slate-500 dark:text-slate-400">
                    No recommendations yet. Try choosing interests in Content Preferences or
                    searching for topics.
                  </p>
                ) : (
                  recPosts.map((post) => (
                    <PostCard
                      key={post.id}
                      post={post}
                      currentUserId={currentUserId}
                      reason={showReasons ? post.recommendation_reason : null}
                      onChanged={() => void loadRecommendations()}
                    />
                  ))
                )}
              </div>
            ) : loading && posts.length === 0 ? (
              <p role="status" className="text-sm text-slate-500">
                Searching posts…
              </p>
            ) : posts.length === 0 && !loading ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">
                No posts matched your search.
              </p>
            ) : (
              <>
                {posts.map((post) => (
                  <PostCard
                    key={post.id}
                    post={post}
                    currentUserId={currentUserId}
                    onChanged={() => runSearch(submitted, hashtag, 'posts', 0)}
                  />
                ))}
                {hasMore && (
                  <div className="text-center">
                    <button
                      type="button"
                      disabled={loading}
                      onClick={() => void runSearch(submitted, hashtag, 'posts', page + 1)}
                      className={btnSecondary}
                    >
                      {loading ? 'Loading…' : 'Load more'}
                    </button>
                  </div>
                )}
              </>
            )}
          </div>
        )}

        {tab === 'people' && (
          <div className="space-y-2">
            {loading ? (
              <p role="status" className="text-sm text-slate-500">
                Searching people…
              </p>
            ) : !submitted ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">
                Type a username or display name.
              </p>
            ) : people.length === 0 ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">No people found.</p>
            ) : (
              <ul className="space-y-2">
                {people.map((person) => {
                  const actionLabel =
                    person.relationship_status === 'accepted'
                      ? 'Unfollow'
                      : person.relationship_status === 'pending'
                        ? 'Cancel request'
                        : 'Follow';
                  return (
                    <li
                      key={person.id}
                      className="flex items-center justify-between gap-3 rounded-xl border border-slate-200/70 bg-white/70 p-3 dark:border-slate-800/70 dark:bg-slate-900/50"
                    >
                      <button
                        type="button"
                        onClick={() => navigate(`u/${person.id}`)}
                        className="flex min-w-0 flex-1 items-center gap-3 text-left"
                      >
                        <Avatar name={person.display_name} url={person.avatar_url} size="sm" />
                        <span className="min-w-0">
                          <span className="block truncate text-sm font-semibold">
                            {person.display_name}
                          </span>
                          <span className="block truncate text-xs text-slate-500 dark:text-slate-400">
                            @{person.username} · {person.followers_count} followers
                            {person.is_private ? ' · Private' : ''}
                          </span>
                        </span>
                      </button>
                      <div className="flex shrink-0 gap-2">
                        {person.relationship_status === 'pending' && (
                          <>
                            <button
                              type="button"
                              disabled={busyId === person.id}
                              onClick={() => void actOnIncoming(person, true)}
                              className={btnPrimary}
                            >
                              Accept
                            </button>
                            <button
                              type="button"
                              disabled={busyId === person.id}
                              onClick={() => void actOnIncoming(person, false)}
                              className={btnSecondary}
                            >
                              Decline
                            </button>
                          </>
                        )}
                        {person.relationship_status !== 'pending' && (
                          <button
                            type="button"
                            disabled={busyId === person.id}
                            onClick={() => void handleFollow(person)}
                            className={
                              person.relationship_status === 'accepted' ? btnSecondary : btnPrimary
                            }
                          >
                            {actionLabel}
                          </button>
                        )}
                      </div>
                    </li>
                  );
                })}
              </ul>
            )}
          </div>
        )}

        {tab === 'communities' && (
          <div className="space-y-2">
            {loading ? (
              <p role="status" className="text-sm text-slate-500">
                Searching communities…
              </p>
            ) : !submitted ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">
                Search by community name or topic.
              </p>
            ) : communities.length === 0 ? (
              <p className="text-sm text-slate-500 dark:text-slate-400">No communities found.</p>
            ) : (
              <ul className="space-y-2">
                {communities.map((community) => (
                  <li
                    key={community.id}
                    className="rounded-xl border border-slate-200/70 bg-white/70 p-3 dark:border-slate-800/70 dark:bg-slate-900/50"
                  >
                    <button
                      type="button"
                      onClick={() => navigate(`c/${community.id}`)}
                      className="flex w-full items-start gap-3 text-left"
                    >
                      <Avatar name={community.name} url={community.avatar_url} size="sm" />
                      <span className="min-w-0">
                        <span className="block truncate text-sm font-semibold">
                          {community.name}
                        </span>
                        <span className="block text-xs text-slate-500 dark:text-slate-400">
                          {community.is_private ? 'Private' : 'Public'} · {community.members_count}{' '}
                          members
                        </span>
                        {community.description && (
                          <span className="mt-1 line-clamp-2 block text-xs text-slate-600 dark:text-slate-300">
                            {community.description}
                          </span>
                        )}
                      </span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>
        )}
      </div>

      <aside className="space-y-4">
        <RecommendationRail
          pages={recPages}
          groups={recGroups}
          accounts={recAccounts}
          showReasons={showReasons}
        />
        <section className="rounded-2xl border border-slate-200/80 bg-white/70 p-4 dark:border-slate-800/80 dark:bg-slate-900/50">
          <h2 className="text-sm font-semibold tracking-wide uppercase">Trending now</h2>
          <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
            Live count of public posts per hashtag over the last 7 days.
          </p>
          {trending.length === 0 ? (
            <p className="mt-2 text-sm text-slate-500 dark:text-slate-400">
              No trending hashtags yet.
            </p>
          ) : (
            <ol className="mt-3 space-y-1">
              {trending.map((item) => (
                <li key={item.tag}>
                  <button
                    type="button"
                    onClick={() => applyTag(item.tag)}
                    className="flex w-full items-center justify-between rounded-lg px-2 py-1.5 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800"
                  >
                    <span className="font-medium">#{item.tag}</span>
                    <span className="text-xs text-slate-500">{item.post_count}</span>
                  </button>
                </li>
              ))}
            </ol>
          )}
        </section>
      </aside>
    </div>
  );
}
