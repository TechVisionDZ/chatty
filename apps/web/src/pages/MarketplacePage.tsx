import { useCallback, useState, type FormEvent } from 'react';

import { ShareToChatButton } from '@/components/ShareToChatButton';
import { Avatar } from '@/components/ui/Avatar';
import { Modal } from '@/components/ui/Modal';
import {
  alertClass,
  btnDanger,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import {
  addListingMedia,
  createMarketplaceListing,
  deleteListingMedia,
  deleteMarketplaceListing,
  fetchListingMedia,
  fetchMarketplaceListing,
  fetchMarketplaceListings,
  MARKETPLACE_CATEGORIES,
  MARKETPLACE_STATUSES,
  recordListingView,
  updateMarketplaceListing,
  uploadMarketplaceFile,
  type MarketplaceListing,
  type MarketplaceMedia,
  type MarketplaceMediaInput,
  type MarketplaceStatus,
} from '@/features/marketplace/api';
import { getOrCreateDirectConversation } from '@/features/messages/api';
import { reportContent, REPORT_REASONS } from '@/features/moderation/api';
import { copyShareLink } from '@/features/relationships/share';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface MarketplacePageProps {
  readonly currentUserId: string;
  readonly listingId?: string | null;
}

export function MarketplacePage({ currentUserId, listingId }: MarketplacePageProps) {
  const [listings, setListings] = useState<readonly MarketplaceListing[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [category, setCategory] = useState('');
  const [country, setCountry] = useState('');
  const [status, setStatus] = useState<MarketplaceStatus | ''>('');
  const [onlyMine, setOnlyMine] = useState(false);
  const [createOpen, setCreateOpen] = useState(false);
  const [detail, setDetail] = useState<MarketplaceListing | null>(null);
  const [media, setMedia] = useState<readonly MarketplaceMedia[]>([]);
  const [busy, setBusy] = useState(false);
  const [reportOpen, setReportOpen] = useState(false);
  const [reportReason, setReportReason] = useState('scam');
  const [reportDetails, setReportDetails] = useState('');
  const [editStatus, setEditStatus] = useState<MarketplaceStatus>('available');
  const [addMediaInput, setAddMediaInput] = useState<MarketplaceMediaInput | null>(null);
  const [editOpen, setEditOpen] = useState(false);
  const [editTitle, setEditTitle] = useState('');
  const [editDescription, setEditDescription] = useState('');
  const [editCategory, setEditCategory] = useState<string>(MARKETPLACE_CATEGORIES[0]);
  const [editPrice, setEditPrice] = useState('');
  const [editCountry, setEditCountry] = useState('');
  const [editAddress, setEditAddress] = useState('');

  // Create form state
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [createCategory, setCreateCategory] = useState<string>(MARKETPLACE_CATEGORIES[0]);
  const [price, setPrice] = useState('');
  const [currency, setCurrency] = useState('USD');
  const [createCountry, setCreateCountry] = useState('');
  const [address, setAddress] = useState('');
  const [phone, setPhone] = useState('');
  const [email, setEmail] = useState('');
  const [phoneVisible, setPhoneVisible] = useState(false);
  const [emailVisible, setEmailVisible] = useState(false);
  const [files, setFiles] = useState<readonly File[]>([]);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const rows = await fetchMarketplaceListings({
        query,
        category,
        country,
        status,
        limit: 60,
      });
      setListings(rows);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [query, category, country, status]);

  useAsyncEffect(() => load(), [load]);

  const openDetail = useCallback(
    async (id: string) => {
      try {
        const row = await fetchMarketplaceListing(id);
        if (!row) {
          setError('Listing not found or no longer available.');
          return;
        }
        setDetail(row);
        setEditStatus(row.status);
        const mediaRows = await fetchListingMedia(id);
        setMedia(mediaRows);
        if (row.seller_id !== currentUserId) {
          const views = await recordListingView(id);
          setDetail((prev) => (prev ? { ...prev, views_count: views } : prev));
        }
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      }
    },
    [currentUserId],
  );

  useAsyncEffect(async () => {
    if (listingId) {
      await openDetail(listingId);
    }
  }, [listingId, openDetail]);

  const handleCreate = async (event: FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const uploaded: MarketplaceMediaInput[] = [];
      for (const file of files.slice(0, 10)) {
        uploaded.push(await uploadMarketplaceFile(currentUserId, file));
      }
      const id = await createMarketplaceListing({
        title,
        description,
        category: createCategory,
        price: Number(price),
        currency,
        country: createCountry,
        address,
        phone,
        email,
        contactPhoneVisible: phoneVisible,
        contactEmailVisible: emailVisible,
        media: uploaded,
      });
      setCreateOpen(false);
      setTitle('');
      setDescription('');
      setPrice('');
      setCreateCountry('');
      setAddress('');
      setPhone('');
      setEmail('');
      setPhoneVisible(false);
      setEmailVisible(false);
      setFiles([]);
      setNotice('Listing published. Marketplace is 100% free — no fees or commissions.');
      await load();
      await openDetail(id);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleSelectFiles = (next: FileList | null) => {
    if (!next) {
      return;
    }
    setFiles(Array.from(next).slice(0, 10));
  };

  const handleUploadExtra = async () => {
    if (!detail || !addMediaInput) {
      return;
    }
    setBusy(true);
    try {
      await addListingMedia(detail.id, addMediaInput, media.length);
      setMedia(await fetchListingMedia(detail.id));
      setAddMediaInput(null);
      setNotice('Media added.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const openEdit = (row: MarketplaceListing) => {
    setEditTitle(row.title);
    setEditDescription(row.description);
    setEditCategory(row.category || MARKETPLACE_CATEGORIES[0]);
    setEditPrice(String(row.price));
    setEditCountry(row.country ?? '');
    setEditAddress(row.address ?? '');
    setEditOpen(true);
  };

  const handleEditSubmit = async (event: FormEvent) => {
    event.preventDefault();
    if (!detail) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await updateMarketplaceListing(detail.id, {
        title: editTitle.trim(),
        description: editDescription.trim(),
        category: editCategory,
        price: Number(editPrice),
        country: editCountry.trim() || null,
        address: editAddress.trim() || null,
      });
      setEditOpen(false);
      setNotice('Listing updated.');
      await load();
      await openDetail(detail.id);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleStatusUpdate = async () => {
    if (!detail) {
      return;
    }
    setBusy(true);
    try {
      await updateMarketplaceListing(detail.id, { status: editStatus });
      setDetail({ ...detail, status: editStatus });
      setNotice('Listing status updated.');
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async () => {
    if (!detail || !window.confirm('Delete this listing permanently?')) {
      return;
    }
    setBusy(true);
    try {
      await deleteMarketplaceListing(detail.id);
      setDetail(null);
      setNotice('Listing deleted.');
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleMessageSeller = async () => {
    if (!detail) {
      return;
    }
    try {
      const conversationId = await getOrCreateDirectConversation(detail.seller_id);
      navigate(`messages/${conversationId}`);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  const submitReport = async (event: FormEvent) => {
    event.preventDefault();
    if (!detail) {
      return;
    }
    setBusy(true);
    try {
      await reportContent(
        'marketplace_listing',
        detail.id,
        reportReason as never,
        reportDetails || null,
      );
      setReportOpen(false);
      setReportDetails('');
      setNotice('Report submitted.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const visible = onlyMine ? listings.filter((row) => row.seller_id === currentUserId) : listings;

  const formatPrice = (row: MarketplaceListing) =>
    `${row.currency} ${Number(row.price).toLocaleString(undefined, { maximumFractionDigits: 2 })}`;

  return (
    <div className="mx-auto max-w-5xl space-y-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Marketplace</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Buy and sell locally — completely free, no listing fees or commissions.
          </p>
        </div>
        <button type="button" onClick={() => setCreateOpen(true)} className={btnPrimary}>
          Post a listing
        </button>
      </div>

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

      <form
        onSubmit={(event) => {
          event.preventDefault();
          void load();
        }}
        className="grid gap-2 rounded-2xl border border-slate-200/80 bg-white/80 p-3 sm:grid-cols-2 lg:grid-cols-6 dark:border-slate-800/80 dark:bg-slate-900/60"
      >
        <input
          type="search"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder="Search listings"
          className={`${inputClass} lg:col-span-2`}
        />
        <select
          value={category}
          onChange={(event) => setCategory(event.target.value)}
          className={inputClass}
        >
          <option value="">All categories</option>
          {MARKETPLACE_CATEGORIES.map((item) => (
            <option key={item} value={item}>
              {item}
            </option>
          ))}
        </select>
        <input
          value={country}
          onChange={(event) => setCountry(event.target.value)}
          placeholder="Country"
          className={inputClass}
        />
        <select
          value={status}
          onChange={(event) => setStatus(event.target.value as MarketplaceStatus | '')}
          className={inputClass}
        >
          <option value="">Any status</option>
          {MARKETPLACE_STATUSES.map((item) => (
            <option key={item} value={item}>
              {item}
            </option>
          ))}
        </select>
        <button type="submit" className={btnPrimary}>
          Search
        </button>
        <label className="flex items-center gap-2 text-sm lg:col-span-6">
          <input
            type="checkbox"
            checked={onlyMine}
            onChange={(event) => setOnlyMine(event.target.checked)}
          />
          Show only my listings
        </label>
      </form>

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading marketplace…
        </p>
      ) : visible.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700">
          No listings found. Try adjusting the filters or post the first listing!
        </div>
      ) : (
        <ul className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {visible.map((row) => (
            <li key={row.id}>
              <button
                type="button"
                onClick={() => void openDetail(row.id)}
                className="flex h-full w-full flex-col overflow-hidden rounded-2xl border border-slate-200/80 bg-white/80 text-left transition hover:shadow-md dark:border-slate-800/80 dark:bg-slate-900/60"
              >
                {row.cover_url ? (
                  <img src={row.cover_url} alt={row.title} className="h-40 w-full object-cover" />
                ) : (
                  <div className="flex h-40 items-center justify-center bg-slate-100 text-sm text-slate-400 dark:bg-slate-800">
                    No image
                  </div>
                )}
                <div className="flex flex-1 flex-col gap-1 p-3">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-base font-semibold">{formatPrice(row)}</span>
                    <span className="rounded-full bg-slate-500/10 px-2 py-0.5 text-xs capitalize">
                      {row.status}
                    </span>
                  </div>
                  <p className="line-clamp-2 font-medium">{row.title}</p>
                  <p className="text-xs text-slate-500">
                    {row.category}
                    {row.country ? ` · ${row.country}` : ''} · 👁 {row.views_count}
                  </p>
                  <p className="mt-auto text-xs text-slate-400">
                    {row.seller_display_name} · {formatRelativeTime(row.created_at)}
                  </p>
                </div>
              </button>
            </li>
          ))}
        </ul>
      )}

      <Modal open={createOpen} title="Post a free listing" onClose={() => setCreateOpen(false)}>
        <form onSubmit={handleCreate} className="space-y-3">
          <label className="block">
            <span className={labelClass}>Title</span>
            <input
              value={title}
              onChange={(event) => setTitle(event.target.value)}
              maxLength={150}
              required
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className={labelClass}>Description</span>
            <textarea
              value={description}
              onChange={(event) => setDescription(event.target.value)}
              rows={4}
              maxLength={5000}
              required
              className={inputClass}
            />
          </label>
          <div className="grid gap-3 sm:grid-cols-3">
            <label className="block">
              <span className={labelClass}>Category</span>
              <select
                value={createCategory}
                onChange={(event) => setCreateCategory(event.target.value)}
                className={inputClass}
              >
                {MARKETPLACE_CATEGORIES.map((item) => (
                  <option key={item} value={item}>
                    {item}
                  </option>
                ))}
              </select>
            </label>
            <label className="block">
              <span className={labelClass}>Price</span>
              <input
                type="number"
                min="0"
                step="0.01"
                value={price}
                onChange={(event) => setPrice(event.target.value)}
                required
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Currency</span>
              <input
                value={currency}
                onChange={(event) => setCurrency(event.target.value.toUpperCase())}
                maxLength={3}
                required
                className={inputClass}
              />
            </label>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className={labelClass}>Country</span>
              <input
                value={createCountry}
                onChange={(event) => setCreateCountry(event.target.value)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Address / Location</span>
              <input
                value={address}
                onChange={(event) => setAddress(event.target.value)}
                className={inputClass}
              />
            </label>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className={labelClass}>Phone (optional)</span>
              <input
                value={phone}
                onChange={(event) => setPhone(event.target.value)}
                className={inputClass}
              />
              <span className="mt-1 flex items-center gap-2 text-xs">
                <input
                  type="checkbox"
                  checked={phoneVisible}
                  onChange={(event) => setPhoneVisible(event.target.checked)}
                />
                Show phone publicly
              </span>
            </label>
            <label className="block">
              <span className={labelClass}>Email (optional)</span>
              <input
                type="email"
                value={email}
                onChange={(event) => setEmail(event.target.value)}
                className={inputClass}
              />
              <span className="mt-1 flex items-center gap-2 text-xs">
                <input
                  type="checkbox"
                  checked={emailVisible}
                  onChange={(event) => setEmailVisible(event.target.checked)}
                />
                Show email publicly
              </span>
            </label>
          </div>
          <label className="block">
            <span className={labelClass}>Images / Videos (up to 10)</span>
            <input
              type="file"
              accept="image/*,video/*"
              multiple
              onChange={(event) => handleSelectFiles(event.target.files)}
              className={inputClass}
            />
            {files.length > 0 && (
              <span className="text-xs text-slate-500">{files.length} file(s) selected</span>
            )}
          </label>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setCreateOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy} className={btnPrimary}>
              {busy ? 'Publishing…' : 'Publish listing'}
            </button>
          </div>
        </form>
      </Modal>

      {detail && (
        <Modal open title={detail.title} onClose={() => setDetail(null)}>
          <div className="space-y-3">
            {media.length > 0 && (
              <div className="grid grid-cols-2 gap-2">
                {media.map((item) => (
                  <div key={item.id} className="relative overflow-hidden rounded-xl bg-black/5">
                    {item.media_type === 'video' ? (
                      <video src={item.url} controls className="h-40 w-full object-contain" />
                    ) : (
                      <img src={item.url} alt={detail.title} className="h-40 w-full object-cover" />
                    )}
                    {detail.seller_id === currentUserId && (
                      <button
                        type="button"
                        onClick={() =>
                          void deleteListingMedia(item.id).then(async () => {
                            setMedia(await fetchListingMedia(detail.id));
                          })
                        }
                        className="absolute top-1 right-1 rounded bg-black/70 px-2 py-0.5 text-xs text-white"
                      >
                        Remove
                      </button>
                    )}
                  </div>
                ))}
              </div>
            )}
            <p className="text-2xl font-semibold">{formatPrice(detail)}</p>
            <p className="text-sm font-medium capitalize">
              {detail.status} · {detail.category}
            </p>
            <p className="text-sm whitespace-pre-wrap">{detail.description}</p>
            <div className="space-y-1 rounded-xl bg-slate-100 p-3 text-sm dark:bg-slate-800">
              <p>
                {detail.country || 'Location not specified'}
                {detail.address ? ` · ${detail.address}` : ''}
              </p>
              <p>
                👁 {detail.views_count} views · Listed {formatRelativeTime(detail.created_at)}
              </p>
              {detail.phone && detail.contact_phone_visible && <p>Phone: {detail.phone}</p>}
              {detail.email && detail.contact_email_visible && <p>Email: {detail.email}</p>}
              {!detail.contact_phone_visible &&
                !detail.contact_email_visible &&
                detail.seller_id === currentUserId && (
                  <p className="text-xs text-slate-500">
                    Your contact details are hidden. Buyers can still message you on Chatty.
                  </p>
                )}
            </div>
            <div className="flex items-center gap-2">
              <Avatar name={detail.seller_display_name} url={detail.seller_avatar_url} size="sm" />
              <button
                type="button"
                onClick={() => {
                  setDetail(null);
                  navigate(`u/${detail.seller_id}`);
                }}
                className="text-sm font-semibold hover:underline"
              >
                {detail.seller_display_name}
                {detail.seller_verified && <span className="ml-1 text-sky-500">✓</span>}
              </button>
            </div>
            <div className="flex flex-wrap gap-2">
              {detail.seller_id !== currentUserId && (
                <button
                  type="button"
                  onClick={() => void handleMessageSeller()}
                  className={btnPrimary}
                >
                  Send Message
                </button>
              )}
              <button
                type="button"
                onClick={() =>
                  void copyShareLink({ kind: 'marketplace_listing', id: detail.id }).then((url) =>
                    setNotice(`Link copied: ${url}`),
                  )
                }
                className={btnSecondary}
              >
                Share link
              </button>
              <ShareToChatButton
                currentUserId={currentUserId}
                sharedType="marketplace_listing"
                sharedId={detail.id}
              />
              {detail.seller_id !== currentUserId ? (
                <button type="button" onClick={() => setReportOpen(true)} className={btnSecondary}>
                  Report
                </button>
              ) : (
                <>
                  <button type="button" onClick={() => openEdit(detail)} className={btnSecondary}>
                    Edit listing
                  </button>
                  <select
                    value={editStatus}
                    onChange={(event) => setEditStatus(event.target.value as MarketplaceStatus)}
                    className="rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900"
                  >
                    {MARKETPLACE_STATUSES.map((item) => (
                      <option key={item} value={item}>
                        {item}
                      </option>
                    ))}
                  </select>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void handleStatusUpdate()}
                    className={btnSecondary}
                  >
                    Update status
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void handleDelete()}
                    className={btnDanger}
                  >
                    Delete listing
                  </button>
                  <label className="inline-flex cursor-pointer items-center rounded-lg border border-slate-300 px-3 py-1.5 text-sm dark:border-slate-700">
                    Add media
                    <input
                      type="file"
                      accept="image/*,video/*"
                      className="hidden"
                      onChange={(event) => {
                        const file = event.target.files?.[0];
                        if (file) {
                          void uploadMarketplaceFile(currentUserId, file).then(setAddMediaInput);
                        }
                      }}
                    />
                  </label>
                  {addMediaInput && (
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => void handleUploadExtra()}
                      className={btnPrimary}
                    >
                      Confirm add
                    </button>
                  )}
                </>
              )}
            </div>
          </div>
        </Modal>
      )}

      {editOpen && detail && (
        <Modal open title="Edit listing" onClose={() => setEditOpen(false)}>
          <form onSubmit={handleEditSubmit} className="space-y-3">
            <label className="block">
              <span className={labelClass}>Title</span>
              <input
                value={editTitle}
                onChange={(e) => setEditTitle(e.target.value)}
                maxLength={150}
                required
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Description</span>
              <textarea
                value={editDescription}
                onChange={(e) => setEditDescription(e.target.value)}
                rows={4}
                maxLength={5000}
                required
                className={inputClass}
              />
            </label>
            <div className="grid gap-3 sm:grid-cols-3">
              <label className="block">
                <span className={labelClass}>Category</span>
                <select
                  value={editCategory}
                  onChange={(e) => setEditCategory(e.target.value)}
                  className={inputClass}
                >
                  {MARKETPLACE_CATEGORIES.map((item) => (
                    <option key={item} value={item}>
                      {item}
                    </option>
                  ))}
                </select>
              </label>
              <label className="block">
                <span className={labelClass}>Price</span>
                <input
                  type="number"
                  min="0"
                  step="0.01"
                  value={editPrice}
                  onChange={(e) => setEditPrice(e.target.value)}
                  required
                  className={inputClass}
                />
              </label>
              <label className="block">
                <span className={labelClass}>Country</span>
                <input
                  value={editCountry}
                  onChange={(e) => setEditCountry(e.target.value)}
                  className={inputClass}
                />
              </label>
            </div>
            <label className="block">
              <span className={labelClass}>Address / Location</span>
              <input
                value={editAddress}
                onChange={(e) => setEditAddress(e.target.value)}
                className={inputClass}
              />
            </label>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={() => setEditOpen(false)} className={btnSecondary}>
                Cancel
              </button>
              <button type="submit" disabled={busy} className={btnPrimary}>
                {busy ? 'Saving…' : 'Save changes'}
              </button>
            </div>
          </form>
        </Modal>
      )}

      {reportOpen && detail && (
        <Modal open title="Report listing" onClose={() => setReportOpen(false)}>
          <form onSubmit={submitReport} className="space-y-3">
            <label className="block">
              <span className={labelClass}>Reason</span>
              <select
                value={reportReason}
                onChange={(event) => setReportReason(event.target.value)}
                className={inputClass}
              >
                {REPORT_REASONS.map((item) => (
                  <option key={item.value} value={item.value}>
                    {item.label}
                  </option>
                ))}
              </select>
            </label>
            <label className="block">
              <span className={labelClass}>Additional details (optional)</span>
              <textarea
                value={reportDetails}
                onChange={(event) => setReportDetails(event.target.value)}
                rows={3}
                maxLength={1000}
                className={inputClass}
              />
            </label>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={() => setReportOpen(false)} className={btnSecondary}>
                Cancel
              </button>
              <button type="submit" disabled={busy} className={btnDanger}>
                Submit report
              </button>
            </div>
          </form>
        </Modal>
      )}
    </div>
  );
}
