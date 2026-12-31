import { useCallback, useState } from 'react';

import {
  alertClass,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import {
  deleteContentFeedback,
  fetchContentPreferences,
  fetchHiddenContent,
  saveContentPreferences,
  type ContentFeedbackRecord,
  type ContentPreferences,
  type ContentPreferencesPatch,
} from '@/features/recommendations/api';
import {
  FEEDBACK_LABELS,
  FILTER_STRENGTHS,
  HIDDEN_CATEGORY_OPTIONS,
  INTEREST_OPTIONS,
  MAX_CUSTOM_INTERESTS,
  RECOMMENDATION_SETTINGS,
  validateCustomInterest,
} from '@/features/recommendations/options';
import { errorMessage } from '@/lib/format';
import { navigate } from '@/lib/router';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface ContentPreferencesPageProps {
  readonly currentUserId: string;
}

function toggleValue(list: readonly string[], value: string): readonly string[] {
  return list.includes(value) ? list.filter((item) => item !== value) : [...list, value];
}

export function ContentPreferencesPage({ currentUserId }: ContentPreferencesPageProps) {
  const [prefs, setPrefs] = useState<ContentPreferences | null>(null);
  const [feedback, setFeedback] = useState<readonly ContentFeedbackRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [customInterest, setCustomInterest] = useState('');

  const load = useCallback(async () => {
    try {
      const [nextPrefs, nextFeedback] = await Promise.all([
        fetchContentPreferences(currentUserId),
        fetchHiddenContent(100).catch(() => [] as ContentFeedbackRecord[]),
      ]);
      setPrefs(nextPrefs);
      setFeedback(nextFeedback);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(() => load(), [load]);

  const save = async (patch: ContentPreferencesPatch, successMessage = 'Preferences saved.') => {
    if (!prefs) {
      return;
    }
    const previous = prefs;
    setPrefs({ ...prefs, ...patch });
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const saved = await saveContentPreferences(patch);
      setPrefs(saved);
      setNotice(successMessage);
    } catch (cause: unknown) {
      setPrefs(previous);
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const addCustomInterest = () => {
    if (!prefs) {
      return;
    }
    const result = validateCustomInterest(customInterest);
    if (result.error) {
      setError(result.error);
      return;
    }
    if (prefs.custom_interests.some((item) => item.toLowerCase() === result.value.toLowerCase())) {
      setError('That interest is already in your list.');
      return;
    }
    if (prefs.custom_interests.length >= MAX_CUSTOM_INTERESTS) {
      setError(`You can add up to ${MAX_CUSTOM_INTERESTS} custom interests.`);
      return;
    }
    void save(
      { custom_interests: [...prefs.custom_interests, result.value] },
      'Custom interest added.',
    );
    setCustomInterest('');
  };

  const restore = async (item: ContentFeedbackRecord) => {
    setBusy(true);
    setError(null);
    try {
      await deleteContentFeedback(item.id);
      setFeedback((current) => current.filter((entry) => entry.id !== item.id));
      setNotice('Choice undone. You may see this content again.');
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  if (loading || !prefs) {
    return (
      <p role="status" className="text-sm text-slate-500">
        Loading content preferences…
      </p>
    );
  }

  const hiddenAccounts = feedback.filter((item) => item.feedback === 'hide_author');
  const hiddenTopics = feedback.filter((item) => item.feedback === 'hide_topic');
  const feedbackHistory = feedback.filter(
    (item) =>
      item.feedback === 'not_interested' ||
      item.feedback === 'show_less' ||
      item.feedback === 'hide_post',
  );

  return (
    <div className="mx-auto max-w-3xl space-y-6">
      <header className="space-y-2">
        <button
          type="button"
          onClick={() => navigate('settings')}
          className="text-sm text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
        >
          ← Back to Settings
        </button>
        <h1 className="text-2xl font-semibold tracking-tight">
          Content Preferences{' '}
          <span lang="ar" dir="rtl">
            / تفضيلات المحتوى
          </span>
        </h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Control what you see in your feed. These preferences are saved to your account and shared
          between Web and Android. Safety rules and moderation always apply and cannot be turned
          off.
        </p>
      </header>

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

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Interests</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Choose topics you want to see more of. Custom interests help describe your niche.
        </p>
        <div className="flex flex-wrap gap-2" role="group" aria-label="Preferred interests">
          {INTEREST_OPTIONS.map((item) => {
            const active = prefs.interests.includes(item.key);
            return (
              <button
                key={item.key}
                type="button"
                aria-pressed={active}
                disabled={busy}
                onClick={() =>
                  void save({ interests: toggleValue(prefs.interests, item.key) as string[] })
                }
                className={
                  active
                    ? 'text-electric-blue-700 dark:text-ice-cyan-300 rounded-full border border-electric-blue-500 bg-electric-blue-500/15 px-3 py-1.5 text-xs font-semibold'
                    : 'hover:border-electric-blue-400 rounded-full border border-slate-300 px-3 py-1.5 text-xs text-slate-600 dark:border-slate-700 dark:text-slate-300'
                }
              >
                {active ? '✓ ' : ''}
                {item.label}
              </button>
            );
          })}
        </div>
        <div className="space-y-2 border-t border-slate-200/70 pt-3 dark:border-slate-800/70">
          <span className={labelClass}>Custom interests</span>
          {prefs.custom_interests.length === 0 ? (
            <p className="text-xs text-slate-500 dark:text-slate-400">No custom interests yet.</p>
          ) : (
            <ul className="flex flex-wrap gap-2">
              {prefs.custom_interests.map((item) => (
                <li
                  key={item}
                  className="flex items-center gap-1 rounded-full border border-slate-300 px-3 py-1 text-xs dark:border-slate-700"
                >
                  <span>{item}</span>
                  <button
                    type="button"
                    aria-label={`Remove ${item}`}
                    disabled={busy}
                    onClick={() =>
                      void save({
                        custom_interests: prefs.custom_interests.filter((entry) => entry !== item),
                      })
                    }
                    className="text-slate-500 hover:text-red-500"
                  >
                    ×
                  </button>
                </li>
              ))}
            </ul>
          )}
          <div className="flex gap-2">
            <label htmlFor="custom-interest" className="sr-only">
              Add custom interest
            </label>
            <input
              id="custom-interest"
              value={customInterest}
              maxLength={40}
              onChange={(event) => setCustomInterest(event.target.value)}
              placeholder="Add a custom interest"
              className={inputClass}
            />
            <button
              type="button"
              disabled={busy}
              onClick={addCustomInterest}
              className={btnSecondary}
            >
              Add
            </button>
          </div>
        </div>
      </section>

      <section className="space-y-2 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Recommendation Settings</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Tell Chatty what you want to see more of. Preferences never create artificial engagement.
        </p>
        <ul className="divide-y divide-slate-200/70 dark:divide-slate-800/70">
          {RECOMMENDATION_SETTINGS.map((item) => (
            <li key={item.field} className="flex items-center justify-between gap-3 py-2.5">
              <span>
                <span className="block text-sm font-medium">{item.label}</span>
                {item.description && (
                  <span className="block text-xs text-slate-500 dark:text-slate-400">
                    {item.description}
                  </span>
                )}
              </span>
              <input
                type="checkbox"
                checked={prefs[item.field]}
                aria-label={item.label}
                disabled={busy}
                onChange={(event) => void save({ [item.field]: event.target.checked })}
                className="h-4 w-4 accent-electric-blue-600"
              />
            </li>
          ))}
        </ul>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Content Filtering</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Reduce content you personally do not want to see. This is different from platform
          moderation: it never deletes content for other people and never overrides safety rules.
        </p>
        <div className="space-y-1">
          <span className={labelClass}>Filtering strength</span>
          <div className="flex flex-wrap gap-2" role="group" aria-label="Filtering strength">
            {FILTER_STRENGTHS.map((item) => {
              const active = prefs.filter_strength === item.key;
              return (
                <button
                  key={item.key}
                  type="button"
                  aria-pressed={active}
                  title={item.description}
                  disabled={busy}
                  onClick={() => void save({ filter_strength: item.key })}
                  className={
                    active
                      ? 'text-electric-blue-700 dark:text-ice-cyan-300 rounded-lg border border-electric-blue-500 bg-electric-blue-500/15 px-3 py-1.5 text-xs font-semibold'
                      : 'rounded-lg border border-slate-300 px-3 py-1.5 text-xs text-slate-600 dark:border-slate-700 dark:text-slate-300'
                  }
                >
                  {item.label}
                </button>
              );
            })}
          </div>
          <p className="text-xs text-slate-500 dark:text-slate-400">
            {FILTER_STRENGTHS.find((item) => item.key === prefs.filter_strength)?.description}
          </p>
        </div>
        <div className="space-y-2 border-t border-slate-200/70 pt-3 dark:border-slate-800/70">
          <span className={labelClass}>Hide unwanted content</span>
          <div className="grid gap-2 sm:grid-cols-2" role="group" aria-label="Hidden categories">
            {HIDDEN_CATEGORY_OPTIONS.map((item) => {
              const active = prefs.hidden_categories.includes(item.key);
              return (
                <label
                  key={item.key}
                  className="flex items-center gap-2 rounded-lg border border-slate-200/70 px-3 py-2 text-sm dark:border-slate-800/70"
                >
                  <input
                    type="checkbox"
                    checked={active}
                    disabled={busy}
                    onChange={() =>
                      void save({
                        hidden_categories: toggleValue(
                          prefs.hidden_categories,
                          item.key,
                        ) as string[],
                      })
                    }
                    className="h-4 w-4 accent-electric-blue-600"
                  />
                  {item.label}
                </label>
              );
            })}
          </div>
        </div>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Hidden Accounts and Topics</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Review accounts and topics you hid from recommendations. Undo any choice at any time.
        </p>
        <div className="space-y-1">
          <h3 className="text-sm font-semibold">Hidden accounts ({hiddenAccounts.length})</h3>
          {hiddenAccounts.length === 0 ? (
            <p className="text-xs text-slate-500 dark:text-slate-400">No hidden accounts.</p>
          ) : (
            <ul className="space-y-1.5">
              {hiddenAccounts.map((item) => (
                <li
                  key={item.id}
                  className="flex items-center justify-between gap-2 rounded-lg border border-slate-200/70 p-2 text-sm dark:border-slate-800/70"
                >
                  <span>
                    {item.author_display_name ?? 'Account'}{' '}
                    <span className="text-slate-500">
                      {item.author_username ? `@${item.author_username}` : ''}
                    </span>
                  </span>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void restore(item)}
                    className={btnSecondary}
                  >
                    Undo
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
        <div className="space-y-1 border-t border-slate-200/70 pt-3 dark:border-slate-800/70">
          <h3 className="text-sm font-semibold">Hidden topics ({hiddenTopics.length})</h3>
          {hiddenTopics.length === 0 ? (
            <p className="text-xs text-slate-500 dark:text-slate-400">No hidden topics.</p>
          ) : (
            <ul className="flex flex-wrap gap-2">
              {hiddenTopics.map((item) => (
                <li
                  key={item.id}
                  className="flex items-center gap-2 rounded-full border border-slate-300 px-3 py-1 text-xs dark:border-slate-700"
                >
                  <span>#{item.topic}</span>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void restore(item)}
                    aria-label={`Undo hidden topic ${item.topic}`}
                    className="font-medium text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
                  >
                    Undo
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          To review hiding categories, use the Content Filtering section above.
        </p>
      </section>

      <section className="space-y-3 rounded-2xl border border-slate-200/80 bg-white/80 p-4 dark:border-slate-800/80 dark:bg-slate-900/60">
        <h2 className="text-base font-semibold">Recommendation Feedback</h2>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Your recent &quot;not interested&quot; and &quot;show less&quot; choices. Undo a choice to
          let similar posts return.
        </p>
        {feedbackHistory.length === 0 ? (
          <p className="text-xs text-slate-500 dark:text-slate-400">
            No recommendation feedback yet. Use the feedback actions on any post in your feed.
          </p>
        ) : (
          <ul className="space-y-1.5">
            {feedbackHistory.map((item) => (
              <li
                key={item.id}
                className="flex items-start justify-between gap-2 rounded-lg border border-slate-200/70 p-2 text-sm dark:border-slate-800/70"
              >
                <span className="min-w-0">
                  <span className="block text-xs font-medium text-slate-600 dark:text-slate-300">
                    {FEEDBACK_LABELS[item.feedback] ?? item.feedback}
                  </span>
                  {item.post_preview && (
                    <span className="line-clamp-2 block text-xs text-slate-500 dark:text-slate-400">
                      {item.post_preview}
                    </span>
                  )}
                </span>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => void restore(item)}
                  className={btnSecondary}
                >
                  Undo
                </button>
              </li>
            ))}
          </ul>
        )}
        <button type="button" onClick={() => navigate('feed')} className={btnPrimary}>
          Back to feed
        </button>
      </section>
    </div>
  );
}
