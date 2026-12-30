import { useCallback, useEffect, useState, type FormEvent } from 'react';

import {
  alertClass,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import { fetchMyPages, type PageRecord } from '@/features/pages/api';
import {
  fetchMyVerificationRequests,
  submitVerificationRequest,
  type VerificationRequest,
} from '@/features/profile/api';
import { errorMessage } from '@/lib/format';

interface VerificationWizardProps {
  readonly currentUserId: string;
  readonly profileUsername: string;
  readonly displayName: string;
  readonly onSubmitted?: () => void;
}

const CATEGORIES = [
  { value: 'public_figure', label: 'Public Figure' },
  { value: 'content_creator', label: 'Content Creator' },
  { value: 'artist', label: 'Artist' },
  { value: 'journalist', label: 'Journalist' },
  { value: 'business_or_brand', label: 'Business or Brand' },
  { value: 'organization', label: 'Organization' },
  { value: 'other', label: 'Other' },
] as const;

const STEPS = [
  'Application type',
  'Account category',
  'Identity information',
  'Supporting evidence',
  'Application reason',
  'Review and submit',
  'Application status',
] as const;

function isValidUrl(value: string): boolean {
  try {
    const parsed = new URL(value);
    return parsed.protocol === 'http:' || parsed.protocol === 'https:';
  } catch {
    return false;
  }
}

export function VerificationWizard({
  currentUserId,
  profileUsername,
  displayName,
  onSubmitted,
}: VerificationWizardProps) {
  const [step, setStep] = useState(0);
  const [targetType, setTargetType] = useState<'profile' | 'page'>('profile');
  const [targetId, setTargetId] = useState(currentUserId);
  const [pages, setPages] = useState<readonly PageRecord[]>([]);
  const [category, setCategory] = useState('');
  const [officialName, setOfficialName] = useState(displayName);
  const [accountUsername, setAccountUsername] = useState(profileUsername);
  const [identificationInfo, setIdentificationInfo] = useState('');
  const [evidenceText, setEvidenceText] = useState('');
  const [reason, setReason] = useState('');
  const [requests, setRequests] = useState<readonly VerificationRequest[]>([]);
  const [notice, setNotice] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const loadRequests = useCallback(async () => {
    try {
      const rows = await fetchMyVerificationRequests(currentUserId, targetType, targetId);
      setRequests(rows);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  }, [currentUserId, targetType, targetId]);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void loadRequests();
  }, [loadRequests]);

  useEffect(() => {
    if (targetType === 'page') {
      fetchMyPages(currentUserId)
        .then((items) => {
          setPages(items);
          const firstPage = items[0];
          if (firstPage) {
            setTargetId(firstPage.id);
            setAccountUsername(firstPage.username);
          }
        })
        .catch(() => undefined);
    } else {
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setTargetId(currentUserId);
      setAccountUsername(profileUsername);
    }
  }, [currentUserId, profileUsername, targetType]);

  const evidenceUrls = evidenceText
    .split('\\n')
    .map((item) => item.trim())
    .filter(Boolean);

  const validationError = (): string | null => {
    if (step === 0 && !targetType) return 'Choose an application type.';
    if (step === 1 && !category) return 'Choose a category.';
    if (step === 2) {
      if (!officialName.trim()) return 'Official name is required.';
      if (!accountUsername.trim()) return 'Account username is required.';
    }
    if (step === 3 && evidenceUrls.some((url) => !isValidUrl(url))) {
      return 'All evidence links must be valid http(s) URLs.';
    }
    if (step === 4 && !reason.trim()) return 'Explain why this account qualifies.';
    return null;
  };

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    const validation = validationError();
    if (validation) {
      setError(validation);
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await submitVerificationRequest(
        currentUserId,
        {
          proofDocuments: evidenceUrls.join('\\n'),
          category,
          officialName: officialName.trim(),
          accountUsername: accountUsername.trim(),
          identificationInfo: identificationInfo.trim() || null,
          evidence: evidenceUrls.map((url) => ({ url })),
          reason: reason.trim(),
        },
        { type: targetType, id: targetId },
      );
      setNotice('Verification application submitted.');
      setStep(6);
      await loadRequests();
      onSubmitted?.();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const latest = requests[0] ?? null;

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap gap-1 text-xs">
        {STEPS.map((label, index) => (
          <span
            key={label}
            className={
              index === step
                ? 'rounded-full bg-electric-blue-500 px-2 py-1 text-white'
                : 'rounded-full border border-slate-300 px-2 py-1 text-slate-500 dark:border-slate-700'
            }
          >
            {index + 1}. {label}
          </span>
        ))}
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

      <form onSubmit={(event) => void submit(event)} className="space-y-3">
        {step === 0 && (
          <fieldset className="space-y-2">
            <legend className={labelClass}>Application type</legend>
            <label className="flex items-center gap-2">
              <input
                type="radio"
                name="targetType"
                checked={targetType === 'profile'}
                onChange={() => setTargetType('profile')}
              />
              Personal Account
            </label>
            <label className="flex items-center gap-2">
              <input
                type="radio"
                name="targetType"
                checked={targetType === 'page'}
                onChange={() => setTargetType('page')}
              />
              Page
            </label>
            {targetType === 'page' && pages.length > 0 && (
              <label className="block">
                <span className={labelClass}>Page</span>
                <select
                  value={targetId}
                  onChange={(event) => {
                    setTargetId(event.target.value);
                    const page = pages.find((item) => item.id === event.target.value);
                    if (page) setAccountUsername(page.username);
                  }}
                  className={inputClass}
                >
                  {pages.map((page) => (
                    <option key={page.id} value={page.id}>
                      {page.name} (@{page.username})
                    </option>
                  ))}
                </select>
              </label>
            )}
          </fieldset>
        )}

        {step === 1 && (
          <label className="block">
            <span className={labelClass}>Account category</span>
            <select
              value={category}
              onChange={(event) => setCategory(event.target.value)}
              className={inputClass}
            >
              <option value="">Select a category…</option>
              {CATEGORIES.map((item) => (
                <option key={item.value} value={item.value}>
                  {item.label}
                </option>
              ))}
            </select>
          </label>
        )}

        {step === 2 && (
          <div className="grid gap-3">
            <label className="block">
              <span className={labelClass}>Official or publicly recognized name</span>
              <input
                value={officialName}
                onChange={(event) => setOfficialName(event.target.value)}
                className={inputClass}
                aria-label="Official name"
              />
            </label>
            <label className="block">
              <span className={labelClass}>Account or Page username</span>
              <input
                value={accountUsername}
                onChange={(event) => setAccountUsername(event.target.value)}
                className={inputClass}
                aria-label="Account username"
              />
            </label>
            <label className="block">
              <span className={labelClass}>Relevant identification information</span>
              <textarea
                value={identificationInfo}
                onChange={(event) => setIdentificationInfo(event.target.value)}
                rows={3}
                className={inputClass}
                aria-label="Identification information"
              />
            </label>
          </div>
        )}

        {step === 3 && (
          <label className="block">
            <span className={labelClass}>Supporting evidence (one URL per line)</span>
            <textarea
              value={evidenceText}
              onChange={(event) => setEvidenceText(event.target.value)}
              rows={4}
              placeholder="https://..."
              className={inputClass}
              aria-label="Verification proof"
            />
          </label>
        )}

        {step === 4 && (
          <label className="block">
            <span className={labelClass}>Why does this account qualify?</span>
            <textarea
              value={reason}
              onChange={(event) => setReason(event.target.value)}
              rows={4}
              className={inputClass}
              aria-label="Application reason"
            />
          </label>
        )}

        {step === 5 && (
          <div className="space-y-2 rounded-xl border border-slate-200 p-3 text-sm dark:border-slate-700">
            <p>
              <strong>Type:</strong> {targetType === 'page' ? 'Page' : 'Personal Account'}
            </p>
            <p>
              <strong>Category:</strong> {category}
            </p>
            <p>
              <strong>Name:</strong> {officialName}
            </p>
            <p>
              <strong>Username:</strong> @{accountUsername}
            </p>
            <p>
              <strong>Identification:</strong> {identificationInfo || '—'}
            </p>
            <p>
              <strong>Evidence:</strong> {evidenceUrls.length ? evidenceUrls.join(', ') : '—'}
            </p>
            <p>
              <strong>Reason:</strong> {reason}
            </p>
          </div>
        )}

        {step === 6 && (
          <div className="space-y-2 text-sm">
            {latest ? (
              <>
                <p>
                  Status: <strong>{latest.status}</strong>
                </p>
                {latest.rejection_reason && <p>Rejection reason: {latest.rejection_reason}</p>}
                <p>Submitted {new Date(latest.created_at).toLocaleString()}</p>
              </>
            ) : (
              <p>No application submitted yet.</p>
            )}
            {requests.length > 1 && (
              <details>
                <summary>Application history ({requests.length})</summary>
                <ul className="mt-2 space-y-1">
                  {requests.map((request) => (
                    <li key={request.id}>
                      {request.status} · {new Date(request.created_at).toLocaleDateString()}
                      {request.rejection_reason ? ` · ${request.rejection_reason}` : ''}
                    </li>
                  ))}
                </ul>
              </details>
            )}
          </div>
        )}

        <div className="flex flex-wrap gap-2">
          {step > 0 && step < 6 && (
            <button
              type="button"
              onClick={() => setStep((value) => value - 1)}
              className={btnSecondary}
            >
              Back
            </button>
          )}
          {step < 5 && (
            <button
              type="button"
              onClick={() => {
                const validation = validationError();
                if (validation) {
                  setError(validation);
                  return;
                }
                setError(null);
                setStep((value) => value + 1);
              }}
              className={btnPrimary}
            >
              Next
            </button>
          )}
          {step === 5 && (
            <button
              type="submit"
              disabled={busy}
              className={btnPrimary}
              aria-label="Request verification"
            >
              {busy ? 'Submitting…' : 'Request verification'}
            </button>
          )}
          {step === 6 && (
            <button type="button" onClick={() => setStep(0)} className={btnSecondary}>
              New application
            </button>
          )}
        </div>
      </form>

      <div className="text-xs text-slate-500">
        {requests.length > 0 && step !== 6 && <p>Latest application: {requests[0]?.status}</p>}
      </div>
    </div>
  );
}
