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
  applyToJob,
  createJob,
  deleteJob,
  EMPLOYMENT_TYPES,
  fetchJob,
  fetchJobs,
  JOB_CATEGORIES,
  listJobApplications,
  updateJob,
  updateJobApplicationStatus,
  withdrawJobApplication,
  type JobApplication,
  type JobListing,
  type JobStatus,
} from '@/features/jobs/api';
import { getOrCreateDirectConversation } from '@/features/messages/api';
import { reportContent, REPORT_REASONS } from '@/features/moderation/api';
import { copyShareLink } from '@/features/relationships/share';
import { errorMessage, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface JobsPageProps {
  readonly currentUserId: string;
  readonly jobId?: string | null;
}

const APP_STATUSES = [
  'submitted',
  'reviewed',
  'shortlisted',
  'rejected',
  'hired',
  'withdrawn',
] as const;

export function JobsPage({ currentUserId, jobId }: JobsPageProps) {
  const [jobs, setJobs] = useState<readonly JobListing[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [category, setCategory] = useState('');
  const [country, setCountry] = useState('');
  const [employmentType, setEmploymentType] = useState('');
  const [status, setStatus] = useState('');
  const [createOpen, setCreateOpen] = useState(false);
  const [detail, setDetail] = useState<JobListing | null>(null);
  const [applications, setApplications] = useState<readonly JobApplication[]>([]);
  const [busy, setBusy] = useState(false);
  const [applyOpen, setApplyOpen] = useState(false);
  const [coverLetter, setCoverLetter] = useState('');
  const [resumeUrl, setResumeUrl] = useState('');
  const [reportOpen, setReportOpen] = useState(false);
  const [reportReason, setReportReason] = useState('scam');
  const [reportDetails, setReportDetails] = useState('');
  const [editStatus, setEditStatus] = useState<JobStatus>('open');
  const [editOpen, setEditOpen] = useState(false);
  const [editTitle, setEditTitle] = useState('');
  const [editCompany, setEditCompany] = useState('');
  const [editDescription, setEditDescription] = useState('');
  const [editCategory, setEditCategory] = useState<string>(JOB_CATEGORIES[0]);
  const [editSalaryMin, setEditSalaryMin] = useState('');
  const [editSalaryMax, setEditSalaryMax] = useState('');
  const [editCountry, setEditCountry] = useState('');
  const [editCity, setEditCity] = useState('');

  // Create form state
  const [title, setTitle] = useState('');
  const [companyName, setCompanyName] = useState('');
  const [description, setDescription] = useState('');
  const [createCategory, setCreateCategory] = useState<string>(JOB_CATEGORIES[0]);
  const [createCountry, setCreateCountry] = useState('');
  const [city, setCity] = useState('');
  const [createType, setCreateType] = useState('full_time');
  const [salaryMin, setSalaryMin] = useState('');
  const [salaryMax, setSalaryMax] = useState('');
  const [currency, setCurrency] = useState('USD');
  const [requirements, setRequirements] = useState('');
  const [contactEmail, setContactEmail] = useState('');
  const [contactPhone, setContactPhone] = useState('');
  const [applyUrl, setApplyUrl] = useState('');
  const [instructions, setInstructions] = useState('');
  const [allowChattyApply, setAllowChattyApply] = useState(true);
  const [expiresAt, setExpiresAt] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const rows = await fetchJobs({ query, category, country, employmentType, status, limit: 60 });
      setJobs(rows);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [query, category, country, employmentType, status]);

  useAsyncEffect(() => load(), [load]);

  const openDetail = useCallback(
    async (id: string) => {
      try {
        const row = await fetchJob(id);
        if (!row) {
          setError('Job not found or no longer available.');
          return;
        }
        setDetail(row);
        setEditStatus(row.status);
        setApplications([]);
        if (row.employer_id === currentUserId) {
          setApplications(await listJobApplications(id));
        }
      } catch (cause: unknown) {
        setError(errorMessage(cause));
      }
    },
    [currentUserId],
  );

  useAsyncEffect(async () => {
    if (jobId) {
      await openDetail(jobId);
    }
  }, [jobId, openDetail]);

  const handleCreate = async (event: FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const id = await createJob({
        title,
        companyName,
        description,
        category: createCategory,
        country: createCountry,
        city,
        employmentType: createType,
        salaryMin,
        salaryMax,
        currency,
        requirements,
        contactEmail,
        contactPhone,
        applyUrl,
        applicationInstructions: instructions,
        allowChattyApply,
        expiresAt: expiresAt || null,
      });
      setCreateOpen(false);
      setTitle('');
      setCompanyName('');
      setDescription('');
      setCreateCountry('');
      setCity('');
      setSalaryMin('');
      setSalaryMax('');
      setRequirements('');
      setContactEmail('');
      setContactPhone('');
      setApplyUrl('');
      setInstructions('');
      setExpiresAt('');
      setNotice('Job posted.');
      await load();
      await openDetail(id);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const openEdit = (row: JobListing) => {
    setEditTitle(row.title);
    setEditCompany(row.company_name);
    setEditDescription(row.description);
    setEditCategory(row.category || JOB_CATEGORIES[0]);
    setEditSalaryMin(row.salary_min != null ? String(row.salary_min) : '');
    setEditSalaryMax(row.salary_max != null ? String(row.salary_max) : '');
    setEditCountry(row.country ?? '');
    setEditCity(row.city ?? '');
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
      await updateJob(detail.id, {
        title: editTitle.trim(),
        company_name: editCompany.trim(),
        description: editDescription.trim(),
        category: editCategory,
        salary_min: editSalaryMin ? Number(editSalaryMin) : null,
        salary_max: editSalaryMax ? Number(editSalaryMax) : null,
        country: editCountry.trim() || null,
        city: editCity.trim() || null,
      });
      setEditOpen(false);
      setNotice('Job updated.');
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
      await updateJob(detail.id, { status: editStatus });
      setDetail({ ...detail, status: editStatus });
      setNotice('Job status updated.');
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async () => {
    if (!detail || !window.confirm('Delete this job permanently?')) {
      return;
    }
    setBusy(true);
    try {
      await deleteJob(detail.id);
      setDetail(null);
      setNotice('Job deleted.');
      await load();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const submitApplication = async (event: FormEvent) => {
    event.preventDefault();
    if (!detail) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await applyToJob(detail.id, coverLetter, resumeUrl);
      setApplyOpen(false);
      setCoverLetter('');
      setResumeUrl('');
      setNotice('Application submitted.');
      await load();
      await openDetail(detail.id);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleWithdraw = async (applicationId: string) => {
    if (!detail) {
      return;
    }
    setBusy(true);
    try {
      await withdrawJobApplication(applicationId);
      setNotice('Application withdrawn.');
      await openDetail(detail.id);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleApplicationStatus = async (applicationId: string, next: string) => {
    if (!detail) {
      return;
    }
    setBusy(true);
    try {
      await updateJobApplicationStatus(
        applicationId,
        next as 'reviewed' | 'shortlisted' | 'rejected' | 'hired',
      );
      setNotice('Application status updated.');
      await openDetail(detail.id);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const handleMessageEmployer = async () => {
    if (!detail) {
      return;
    }
    try {
      const conversationId = await getOrCreateDirectConversation(detail.employer_id);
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
      await reportContent('job', detail.id, reportReason as never, reportDetails || null);
      setReportOpen(false);
      setReportDetails('');
      setNotice('Report submitted.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const formatSalary = (row: JobListing) => {
    if (row.salary_min == null && row.salary_max == null) {
      return 'Salary not specified';
    }
    const cur = row.currency || 'USD';
    const min = row.salary_min != null ? Number(row.salary_min).toLocaleString() : '?';
    const max = row.salary_max != null ? Number(row.salary_max).toLocaleString() : '?';
    return `${cur} ${min} – ${max}`;
  };

  return (
    <div className="mx-auto max-w-5xl space-y-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Jobs</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Find work or hire talent in your community.
          </p>
        </div>
        <button type="button" onClick={() => setCreateOpen(true)} className={btnPrimary}>
          Post a job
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
          placeholder="Search jobs, companies"
          className={`${inputClass} lg:col-span-2`}
        />
        <select
          value={category}
          onChange={(event) => setCategory(event.target.value)}
          className={inputClass}
        >
          <option value="">All categories</option>
          {JOB_CATEGORIES.map((item) => (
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
          value={employmentType}
          onChange={(event) => setEmploymentType(event.target.value)}
          className={inputClass}
        >
          <option value="">Any type</option>
          {EMPLOYMENT_TYPES.map((item) => (
            <option key={item.value} value={item.value}>
              {item.label}
            </option>
          ))}
        </select>
        <select
          value={status}
          onChange={(event) => setStatus(event.target.value)}
          className={inputClass}
        >
          <option value="">Any status</option>
          <option value="open">Open</option>
          <option value="closed">Closed</option>
          <option value="filled">Filled</option>
          <option value="expired">Expired</option>
        </select>
        <button type="submit" className={`${btnPrimary} lg:col-span-6`}>
          Search
        </button>
      </form>

      {loading ? (
        <p role="status" className="text-sm text-slate-500">
          Loading jobs…
        </p>
      ) : jobs.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-slate-300 p-8 text-center text-sm text-slate-500 dark:border-slate-700">
          No jobs found. Try adjusting the filters or post the first job!
        </div>
      ) : (
        <ul className="grid gap-4 sm:grid-cols-2">
          {jobs.map((job) => (
            <li key={job.id}>
              <button
                type="button"
                onClick={() => void openDetail(job.id)}
                className="flex h-full w-full flex-col gap-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 text-left transition hover:shadow-md dark:border-slate-800/80 dark:bg-slate-900/60"
              >
                <div className="flex items-start justify-between gap-2">
                  <div>
                    <p className="font-semibold">{job.title}</p>
                    <p className="text-sm text-slate-500">{job.company_name}</p>
                  </div>
                  <span className="rounded-full bg-slate-500/10 px-2 py-0.5 text-xs capitalize">
                    {job.status.replace('_', ' ')}
                  </span>
                </div>
                <p className="text-xs text-slate-500">
                  {job.category} · {job.employment_type.replace('_', ' ')}
                  {job.country ? ` · ${job.country}` : ''}
                  {job.city ? `, ${job.city}` : ''}
                </p>
                <p className="text-sm font-medium">{formatSalary(job)}</p>
                <p className="text-xs text-slate-400">
                  {job.employer_display_name} · {formatRelativeTime(job.created_at)}
                </p>
                {job.my_application_status && (
                  <p className="text-xs text-electric-blue-600 dark:text-ice-cyan-400">
                    Your application: {job.my_application_status}
                  </p>
                )}
              </button>
            </li>
          ))}
        </ul>
      )}

      <Modal open={createOpen} title="Post a job" onClose={() => setCreateOpen(false)}>
        <form onSubmit={handleCreate} className="space-y-3">
          <label className="block">
            <span className={labelClass}>Job title</span>
            <input
              value={title}
              onChange={(event) => setTitle(event.target.value)}
              maxLength={150}
              required
              className={inputClass}
            />
          </label>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className={labelClass}>Company name</span>
              <input
                value={companyName}
                onChange={(event) => setCompanyName(event.target.value)}
                maxLength={150}
                required
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Category</span>
              <select
                value={createCategory}
                onChange={(event) => setCreateCategory(event.target.value)}
                className={inputClass}
              >
                {JOB_CATEGORIES.map((item) => (
                  <option key={item} value={item}>
                    {item}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <label className="block">
            <span className={labelClass}>Description</span>
            <textarea
              value={description}
              onChange={(event) => setDescription(event.target.value)}
              rows={4}
              required
              className={inputClass}
            />
          </label>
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
              <span className={labelClass}>City</span>
              <input
                value={city}
                onChange={(event) => setCity(event.target.value)}
                className={inputClass}
              />
            </label>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className={labelClass}>Employment type</span>
              <select
                value={createType}
                onChange={(event) => setCreateType(event.target.value)}
                className={inputClass}
              >
                {EMPLOYMENT_TYPES.map((item) => (
                  <option key={item.value} value={item.value}>
                    {item.label}
                  </option>
                ))}
              </select>
            </label>
            <label className="block">
              <span className={labelClass}>Expires at (optional)</span>
              <input
                type="date"
                value={expiresAt}
                onChange={(event) => setExpiresAt(event.target.value)}
                className={inputClass}
              />
            </label>
          </div>
          <div className="grid gap-3 sm:grid-cols-3">
            <label className="block">
              <span className={labelClass}>Salary min</span>
              <input
                type="number"
                min="0"
                step="0.01"
                value={salaryMin}
                onChange={(event) => setSalaryMin(event.target.value)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Salary max</span>
              <input
                type="number"
                min="0"
                step="0.01"
                value={salaryMax}
                onChange={(event) => setSalaryMax(event.target.value)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Currency</span>
              <input
                value={currency}
                onChange={(event) => setCurrency(event.target.value.toUpperCase())}
                maxLength={3}
                className={inputClass}
              />
            </label>
          </div>
          <label className="block">
            <span className={labelClass}>Requirements (optional)</span>
            <textarea
              value={requirements}
              onChange={(event) => setRequirements(event.target.value)}
              rows={3}
              className={inputClass}
            />
          </label>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className={labelClass}>Contact email (optional)</span>
              <input
                type="email"
                value={contactEmail}
                onChange={(event) => setContactEmail(event.target.value)}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Contact phone (optional)</span>
              <input
                value={contactPhone}
                onChange={(event) => setContactPhone(event.target.value)}
                className={inputClass}
              />
            </label>
          </div>
          <label className="block">
            <span className={labelClass}>External apply URL (optional)</span>
            <input
              type="url"
              value={applyUrl}
              onChange={(event) => setApplyUrl(event.target.value)}
              className={inputClass}
            />
          </label>
          <label className="block">
            <span className={labelClass}>Application instructions (optional)</span>
            <textarea
              value={instructions}
              onChange={(event) => setInstructions(event.target.value)}
              rows={2}
              className={inputClass}
            />
          </label>
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={allowChattyApply}
              onChange={(event) => setAllowChattyApply(event.target.checked)}
            />
            Accept applications through Chatty
          </label>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setCreateOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy} className={btnPrimary}>
              {busy ? 'Posting…' : 'Publish job'}
            </button>
          </div>
        </form>
      </Modal>

      {detail && (
        <Modal open title={detail.title} onClose={() => setDetail(null)}>
          <div className="space-y-3">
            <div>
              <p className="text-lg font-semibold">{detail.company_name}</p>
              <p className="text-sm text-slate-500">
                {detail.category} · {detail.employment_type.replace('_', ' ')}
                {detail.country ? ` · ${detail.country}` : ''}
                {detail.city ? `, ${detail.city}` : ''}
              </p>
              <p className="mt-1 text-sm font-medium">{formatSalary(detail)}</p>
            </div>
            <p className="text-sm whitespace-pre-wrap">{detail.description}</p>
            {detail.requirements && (
              <div>
                <p className={labelClass}>Requirements</p>
                <p className="text-sm whitespace-pre-wrap">{detail.requirements}</p>
              </div>
            )}
            {detail.application_instructions && (
              <div>
                <p className={labelClass}>Application instructions</p>
                <p className="text-sm whitespace-pre-wrap">{detail.application_instructions}</p>
              </div>
            )}
            <div className="space-y-1 rounded-xl bg-slate-100 p-3 text-sm dark:bg-slate-800">
              <p>
                Status: <span className="capitalize">{detail.status.replace('_', ' ')}</span>
              </p>
              {detail.expires_at && (
                <p>Expires: {new Date(detail.expires_at).toLocaleDateString()}</p>
              )}
              {detail.contact_email && <p>Email: {detail.contact_email}</p>}
              {detail.contact_phone && <p>Phone: {detail.contact_phone}</p>}
              {detail.apply_url && (
                <p>
                  Apply link:{' '}
                  <a
                    href={detail.apply_url}
                    target="_blank"
                    rel="noopener noreferrer nofollow"
                    className="underline"
                  >
                    {detail.apply_url}
                  </a>
                </p>
              )}
            </div>
            <div className="flex items-center gap-2">
              <Avatar
                name={detail.employer_display_name}
                url={detail.employer_avatar_url}
                size="sm"
              />
              <button
                type="button"
                onClick={() => {
                  setDetail(null);
                  navigate(`u/${detail.employer_id}`);
                }}
                className="text-sm font-semibold hover:underline"
              >
                {detail.employer_display_name}
                {detail.employer_verified && <span className="ml-1 text-sky-500">✓</span>}
              </button>
            </div>

            {detail.employer_id !== currentUserId && (
              <div className="space-y-2">
                {detail.my_application_id ? (
                  <div className="flex flex-wrap items-center gap-2 rounded-xl border border-slate-200 p-3 text-sm dark:border-slate-700">
                    <span>
                      Application status:{' '}
                      <strong className="capitalize">{detail.my_application_status}</strong>
                    </span>
                    {detail.my_application_status !== 'withdrawn' && (
                      <button
                        type="button"
                        disabled={busy}
                        onClick={() => void handleWithdraw(detail.my_application_id as string)}
                        className={`${btnSecondary} ml-auto`}
                      >
                        Withdraw
                      </button>
                    )}
                  </div>
                ) : (
                  detail.allow_chatty_apply &&
                  detail.status === 'open' && (
                    <button type="button" onClick={() => setApplyOpen(true)} className={btnPrimary}>
                      Apply on Chatty
                    </button>
                  )
                )}
                {detail.apply_url && (
                  <a
                    href={detail.apply_url}
                    target="_blank"
                    rel="noopener noreferrer nofollow"
                    className={btnSecondary}
                  >
                    Apply externally
                  </a>
                )}
              </div>
            )}

            {detail.employer_id === currentUserId && (
              <div className="space-y-3 rounded-xl border border-slate-200 p-3 dark:border-slate-700">
                <div className="flex flex-wrap items-center gap-2">
                  <button type="button" onClick={() => openEdit(detail)} className={btnSecondary}>
                    Edit job
                  </button>
                  <select
                    value={editStatus}
                    onChange={(event) => setEditStatus(event.target.value as JobStatus)}
                    className="rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900"
                  >
                    <option value="open">Open</option>
                    <option value="closed">Closed</option>
                    <option value="filled">Filled</option>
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
                    Delete job
                  </button>
                </div>
                <div>
                  <p className={labelClass}>Applications ({applications.length})</p>
                  {applications.length === 0 ? (
                    <p className="text-sm text-slate-500">No applications yet.</p>
                  ) : (
                    <ul className="space-y-2">
                      {applications.map((application) => (
                        <li
                          key={application.id}
                          className="rounded-xl border border-slate-200 p-3 text-sm dark:border-slate-700"
                        >
                          <div className="flex flex-wrap items-center gap-2">
                            <Avatar
                              name={application.display_name}
                              url={application.avatar_url}
                              size="sm"
                            />
                            <span className="font-semibold">{application.display_name}</span>
                            <span className="text-xs text-slate-400">
                              {formatRelativeTime(application.created_at)}
                            </span>
                            <span className="ml-auto rounded-full bg-slate-500/10 px-2 py-0.5 text-xs capitalize">
                              {application.status}
                            </span>
                          </div>
                          {application.cover_letter && (
                            <p className="mt-2 whitespace-pre-wrap">{application.cover_letter}</p>
                          )}
                          {application.resume_url && (
                            <a
                              href={application.resume_url}
                              target="_blank"
                              rel="noopener noreferrer nofollow"
                              className="mt-1 inline-block text-xs underline"
                            >
                              View resume
                            </a>
                          )}
                          {application.status !== 'withdrawn' && (
                            <div className="mt-2 flex flex-wrap gap-1.5">
                              {(['reviewed', 'shortlisted', 'rejected', 'hired'] as const).map(
                                (next) => (
                                  <button
                                    key={next}
                                    type="button"
                                    disabled={busy || application.status === next}
                                    onClick={() =>
                                      void handleApplicationStatus(application.id, next)
                                    }
                                    className="rounded-lg border border-slate-300 px-2 py-1 text-xs capitalize disabled:opacity-40 dark:border-slate-700"
                                  >
                                    {next}
                                  </button>
                                ),
                              )}
                            </div>
                          )}
                        </li>
                      ))}
                    </ul>
                  )}
                </div>
              </div>
            )}

            <div className="flex flex-wrap gap-2">
              {detail.employer_id !== currentUserId && (
                <button
                  type="button"
                  onClick={() => void handleMessageEmployer()}
                  className={btnSecondary}
                >
                  Message employer
                </button>
              )}
              <button
                type="button"
                onClick={() =>
                  void copyShareLink({ kind: 'job', id: detail.id }).then((url) =>
                    setNotice(`Link copied: ${url}`),
                  )
                }
                className={btnSecondary}
              >
                Share link
              </button>
              <ShareToChatButton
                currentUserId={currentUserId}
                sharedType="job"
                sharedId={detail.id}
              />
              {detail.employer_id !== currentUserId && (
                <button type="button" onClick={() => setReportOpen(true)} className={btnSecondary}>
                  Report
                </button>
              )}
            </div>
            {detail.my_application_status && (
              <p className="text-xs text-slate-400">
                Application statuses: {APP_STATUSES.join(', ')}
              </p>
            )}
          </div>
        </Modal>
      )}

      {applyOpen && detail && (
        <Modal open title={`Apply to ${detail.title}`} onClose={() => setApplyOpen(false)}>
          <form onSubmit={submitApplication} className="space-y-3">
            <label className="block">
              <span className={labelClass}>Cover letter (optional)</span>
              <textarea
                value={coverLetter}
                onChange={(event) => setCoverLetter(event.target.value)}
                rows={5}
                maxLength={5000}
                className={inputClass}
              />
            </label>
            <label className="block">
              <span className={labelClass}>Resume URL (optional)</span>
              <input
                type="url"
                value={resumeUrl}
                onChange={(event) => setResumeUrl(event.target.value)}
                placeholder="https://…"
                className={inputClass}
              />
            </label>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={() => setApplyOpen(false)} className={btnSecondary}>
                Cancel
              </button>
              <button type="submit" disabled={busy} className={btnPrimary}>
                {busy ? 'Submitting…' : 'Submit application'}
              </button>
            </div>
          </form>
        </Modal>
      )}

      {editOpen && detail && (
        <Modal open title="Edit job" onClose={() => setEditOpen(false)}>
          <form onSubmit={handleEditSubmit} className="space-y-3">
            <label className="block">
              <span className={labelClass}>Job title</span>
              <input
                value={editTitle}
                onChange={(e) => setEditTitle(e.target.value)}
                maxLength={150}
                required
                className={inputClass}
              />
            </label>
            <div className="grid gap-3 sm:grid-cols-2">
              <label className="block">
                <span className={labelClass}>Company name</span>
                <input
                  value={editCompany}
                  onChange={(e) => setEditCompany(e.target.value)}
                  maxLength={150}
                  required
                  className={inputClass}
                />
              </label>
              <label className="block">
                <span className={labelClass}>Category</span>
                <select
                  value={editCategory}
                  onChange={(e) => setEditCategory(e.target.value)}
                  className={inputClass}
                >
                  {JOB_CATEGORIES.map((item) => (
                    <option key={item} value={item}>
                      {item}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            <label className="block">
              <span className={labelClass}>Description</span>
              <textarea
                value={editDescription}
                onChange={(e) => setEditDescription(e.target.value)}
                rows={4}
                required
                className={inputClass}
              />
            </label>
            <div className="grid gap-3 sm:grid-cols-4">
              <label className="block">
                <span className={labelClass}>Salary min</span>
                <input
                  type="number"
                  min="0"
                  step="0.01"
                  value={editSalaryMin}
                  onChange={(e) => setEditSalaryMin(e.target.value)}
                  className={inputClass}
                />
              </label>
              <label className="block">
                <span className={labelClass}>Salary max</span>
                <input
                  type="number"
                  min="0"
                  step="0.01"
                  value={editSalaryMax}
                  onChange={(e) => setEditSalaryMax(e.target.value)}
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
              <label className="block">
                <span className={labelClass}>City</span>
                <input
                  value={editCity}
                  onChange={(e) => setEditCity(e.target.value)}
                  className={inputClass}
                />
              </label>
            </div>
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
        <Modal open title="Report job" onClose={() => setReportOpen(false)}>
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
