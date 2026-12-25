import { useCallback, useEffect, useState, type FormEvent } from 'react';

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
  createCommunity,
  listMyCommunities,
  listMyInvitations,
  respondCommunityInvitation,
  searchCommunities,
  type CommunityInvitation,
  type CommunitySummary,
} from '@/features/communities/api';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';

interface CommunitiesPageProps {
  readonly currentUserId: string;
}

function slugify(value: string): string {
  return value
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 40);
}

export function CommunitiesPage({ currentUserId }: CommunitiesPageProps) {
  const [mine, setMine] = useState<readonly CommunitySummary[]>([]);
  const [directory, setDirectory] = useState<readonly CommunitySummary[]>([]);
  const [invitations, setInvitations] = useState<readonly CommunityInvitation[]>([]);
  const [query, setQuery] = useState('');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [createOpen, setCreateOpen] = useState(false);
  const [name, setName] = useState('');
  const [slug, setSlug] = useState('');
  const [description, setDescription] = useState('');
  const [slugTouched, setSlugTouched] = useState(false);
  const [isPrivate, setIsPrivate] = useState(false);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      const [nextMine, nextDirectory, nextInvitations] = await Promise.all([
        listMyCommunities(currentUserId),
        searchCommunities(query, 30),
        listMyInvitations(currentUserId),
      ]);
      setMine(nextMine);
      setDirectory(nextDirectory);
      setInvitations(nextInvitations);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId, query]);

  useEffect(() => {
    const timer = setTimeout(() => void load(), query ? 250 : 0);
    return () => clearTimeout(timer);
  }, [load, query]);

  const create = async (event: FormEvent) => {
    event.preventDefault();
    const finalSlug = slugify(slug || name);
    if (name.trim().length < 3) {
      setError('Community name must be at least 3 characters.');
      return;
    }
    if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(finalSlug)) {
      setError('Slug must contain lowercase letters and numbers separated by hyphens.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const id = await createCommunity(finalSlug, name, description, isPrivate);
      setCreateOpen(false);
      setName('');
      setSlug('');
      setSlugTouched(false);
      setDescription('');
      setIsPrivate(false);
      navigate(`c/${id}`);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const respond = async (invitation: CommunityInvitation, accept: boolean) => {
    try {
      await respondCommunityInvitation(invitation.id, accept);
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const renderCard = (community: CommunitySummary) => (
    <li key={community.id}>
      <button
        type="button"
        onClick={() => navigate(`c/${community.id}`)}
        className="flex w-full items-start gap-3 rounded-xl border border-slate-200/70 bg-white/70 p-3 text-left hover:border-electric-blue-500/50 dark:border-slate-800/70 dark:bg-slate-900/50"
      >
        <Avatar name={community.name} url={community.avatar_url} size="sm" />
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-semibold">{community.name}</span>
          <span className="block text-xs text-slate-500 dark:text-slate-400">
            {community.is_private ? '🔒 Private' : '🌍 Public'} · {community.members_count} members
          </span>
          {community.description && (
            <span className="mt-1 line-clamp-2 block text-xs text-slate-600 dark:text-slate-300">
              {community.description}
            </span>
          )}
        </span>
      </button>
    </li>
  );

  return (
    <div className="mx-auto max-w-3xl space-y-7">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Communities</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Join public communities instantly. Private communities require approval.
          </p>
        </div>
        <button type="button" onClick={() => setCreateOpen(true)} className={btnPrimary}>
          Create community
        </button>
      </header>

      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}

      {invitations.length > 0 && (
        <section aria-labelledby="invitations-heading" className="space-y-2">
          <h2 id="invitations-heading" className="text-lg font-semibold">
            Invitations
          </h2>
          <ul className="space-y-2">
            {invitations.map((invitation) => (
              <li
                key={invitation.id}
                className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-amber-500/30 bg-amber-500/5 p-3 text-sm"
              >
                <span>
                  <strong>
                    {invitation.inviter_username ? `@${invitation.inviter_username}` : 'Someone'}
                  </strong>{' '}
                  invited you to{' '}
                  <strong>{invitation.community_name ?? 'a private community'}</strong>
                </span>
                <span className="flex gap-2">
                  <button
                    type="button"
                    onClick={() => void respond(invitation, true)}
                    className={btnPrimary}
                  >
                    Accept
                  </button>
                  <button
                    type="button"
                    onClick={() => void respond(invitation, false)}
                    className={btnSecondary}
                  >
                    Decline
                  </button>
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}

      <section aria-labelledby="mine-heading" className="space-y-2">
        <h2 id="mine-heading" className="text-lg font-semibold">
          Your communities
        </h2>
        {loading ? (
          <p role="status" className="text-sm text-slate-500">
            Loading communities…
          </p>
        ) : mine.length === 0 ? (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            You have not joined any communities yet.
          </p>
        ) : (
          <ul className="grid gap-2 sm:grid-cols-2">{mine.map(renderCard)}</ul>
        )}
      </section>

      <section aria-labelledby="directory-heading" className="space-y-2">
        <h2 id="directory-heading" className="text-lg font-semibold">
          Discover communities
        </h2>
        <label htmlFor="community-search" className="sr-only">
          Search communities
        </label>
        <input
          id="community-search"
          type="search"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder="Search public communities"
          className={inputClass}
        />
        <ul className="grid gap-2 sm:grid-cols-2">{directory.map(renderCard)}</ul>
        {!loading && directory.length === 0 && (
          <p className="text-sm text-slate-500 dark:text-slate-400">
            No communities match your search.
          </p>
        )}
      </section>

      <Modal open={createOpen} title="Create community" onClose={() => setCreateOpen(false)}>
        <form onSubmit={(event) => void create(event)} className="space-y-3">
          <label className="block">
            <span className={labelClass}>Name</span>
            <input
              value={name}
              onChange={(event) => {
                setName(event.target.value);
                if (!slugTouched) {
                  setSlug(slugify(event.target.value));
                }
              }}
              maxLength={80}
              required
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className={labelClass}>Slug (used in links, lowercase)</span>
            <input
              value={slug}
              onChange={(event) => {
                setSlugTouched(true);
                setSlug(event.target.value.toLowerCase());
              }}
              maxLength={40}
              placeholder="tech-algeria"
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className={labelClass}>Description</span>
            <textarea
              value={description}
              onChange={(event) => setDescription(event.target.value)}
              rows={3}
              maxLength={1000}
              className={inputClass}
            />
          </label>
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={isPrivate}
              onChange={(event) => setIsPrivate(event.target.checked)}
            />
            Private community (members must be approved or invited)
          </label>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setCreateOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy} className={btnPrimary}>
              {busy ? 'Creating…' : 'Create'}
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
