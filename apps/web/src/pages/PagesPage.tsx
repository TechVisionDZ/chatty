import { useCallback, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { Modal } from '@/components/ui/Modal';
import {
  alertClass,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import { createPage, fetchMyPages, fetchPages, type PageRecord } from '@/features/pages/api';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface PagesPageProps {
  readonly currentUserId: string;
}

export function PagesPage({ currentUserId }: PagesPageProps) {
  const [pages, setPages] = useState<readonly PageRecord[]>([]);
  const [myPages, setMyPages] = useState<readonly PageRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [createOpen, setCreateOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [name, setName] = useState('');
  const [username, setUsername] = useState('');
  const [category, setCategory] = useState('');
  const [description, setDescription] = useState('');
  const [website, setWebsite] = useState('');
  const [contactInfo, setContactInfo] = useState('');
  const [isPrivate, setIsPrivate] = useState(false);
  const [query, setQuery] = useState('');

  const load = useCallback(async () => {
    try {
      const [all, mine] = await Promise.all([
        fetchPages(),
        fetchMyPages(currentUserId).catch(() => [] as PageRecord[]),
      ]);
      setPages(all);
      setMyPages(mine);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(() => load(), [load]);

  const handleCreate = async (event: FormEvent) => {
    event.preventDefault();
    if (!name.trim() || !username.trim()) {
      setError('Page name and username are required.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const page = await createPage({
        ownerId: currentUserId,
        name,
        username,
        description: description || null,
        category: category || null,
        contactInfo: contactInfo || null,
        website: website || null,
        isPrivate,
      });
      setCreateOpen(false);
      setName('');
      setUsername('');
      setCategory('');
      setDescription('');
      setWebsite('');
      setContactInfo('');
      setIsPrivate(false);
      await load();
      navigate(`p/${page.id}`);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const term = query.trim().toLowerCase();
  const visiblePages = term
    ? pages.filter(
        (page) =>
          page.name.toLowerCase().includes(term) ||
          page.username.toLowerCase().includes(term) ||
          (page.category ?? '').toLowerCase().includes(term),
      )
    : pages;

  const pageCard = (page: PageRecord) => (
    <li
      key={page.id}
      className="flex items-center gap-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60"
    >
      <Avatar name={page.name} url={page.avatar_url} size="md" />
      <div className="min-w-0 flex-1">
        <button
          type="button"
          onClick={() => navigate(`p/${page.id}`)}
          className="truncate font-semibold hover:underline"
        >
          {page.name}
          {page.verified && <span className="ml-1 text-electric-blue-500">✓</span>}
        </button>
        <p className="truncate text-xs text-slate-500 dark:text-slate-400">
          @{page.username}
          {page.category ? ` · ${page.category}` : ''} · {page.followers_count} followers
        </p>
      </div>
      <button type="button" onClick={() => navigate(`p/${page.id}`)} className={btnSecondary}>
        Open
      </button>
    </li>
  );

  return (
    <div className="mx-auto max-w-3xl space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Pages</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Discover, create and manage Chatty pages.
          </p>
        </div>
        <button type="button" onClick={() => setCreateOpen(true)} className={btnPrimary}>
          Create page
        </button>
      </div>

      {error && (
        <div role="alert" className={alertClass}>
          {error}
        </div>
      )}

      <label className="block">
        <span className="sr-only">Search pages</span>
        <input
          type="search"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder="Search pages by name, username or category"
          className={inputClass}
        />
      </label>

      {myPages.length > 0 && (
        <section aria-labelledby="my-pages-heading" className="space-y-3">
          <h2 id="my-pages-heading" className="text-sm font-semibold tracking-wide uppercase">
            Pages you own
          </h2>
          <ul className="space-y-3">{myPages.map(pageCard)}</ul>
        </section>
      )}

      <section aria-labelledby="all-pages-heading" className="space-y-3">
        <h2 id="all-pages-heading" className="text-sm font-semibold tracking-wide uppercase">
          Discover pages
        </h2>
        {loading ? (
          <p role="status" className="text-sm text-slate-500">
            Loading pages…
          </p>
        ) : visiblePages.length === 0 ? (
          <p className="rounded-2xl border border-dashed border-slate-300 p-6 text-center text-sm text-slate-500 dark:border-slate-700 dark:text-slate-400">
            No pages found yet. Create the first page.
          </p>
        ) : (
          <ul className="space-y-3">{visiblePages.map(pageCard)}</ul>
        )}
      </section>

      <Modal open={createOpen} title="Create page" onClose={() => setCreateOpen(false)}>
        <form onSubmit={(event) => void handleCreate(event)} className="space-y-3">
          <label className="block">
            <span className={labelClass}>Page name</span>
            <input
              value={name}
              onChange={(event) => setName(event.target.value)}
              maxLength={80}
              required
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className={labelClass}>Page username</span>
            <input
              value={username}
              onChange={(event) => setUsername(event.target.value)}
              maxLength={30}
              required
              placeholder="mypage"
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
            <span className={labelClass}>Description</span>
            <textarea
              value={description}
              onChange={(event) => setDescription(event.target.value)}
              rows={3}
              maxLength={1000}
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className={labelClass}>Website</span>
            <input
              value={website}
              onChange={(event) => setWebsite(event.target.value)}
              type="url"
              placeholder="https://example.com"
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className={labelClass}>Contact info</span>
            <input
              value={contactInfo}
              onChange={(event) => setContactInfo(event.target.value)}
              maxLength={200}
              className={inputClass}
            />
          </label>
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={isPrivate}
              onChange={(event) => setIsPrivate(event.target.checked)}
            />
            Private page
          </label>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setCreateOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy} className={btnPrimary}>
              {busy ? 'Creating…' : 'Create page'}
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
