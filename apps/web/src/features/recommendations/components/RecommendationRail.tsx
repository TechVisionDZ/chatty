import { Avatar } from '@/components/ui/Avatar';
import { btnSecondary } from '@/components/ui/styles';
import { navigate } from '@/lib/router';
import type {
  RecommendedAccount,
  RecommendedGroup,
  RecommendedPage,
} from '@/features/recommendations/api';

interface RecommendationRailProps {
  readonly pages: readonly RecommendedPage[];
  readonly groups: readonly RecommendedGroup[];
  readonly accounts: readonly RecommendedAccount[];
  readonly showReasons?: boolean;
  readonly error?: string | null;
  readonly onRetry?: () => void;
}

export function RecommendationRail({
  pages,
  groups,
  accounts,
  showReasons = true,
  error,
  onRetry,
}: RecommendationRailProps) {
  if (error) {
    return (
      <section className="rounded-2xl border border-slate-200/80 bg-white/70 p-4 text-sm dark:border-slate-800/80 dark:bg-slate-900/50">
        <h2 className="text-sm font-semibold tracking-wide uppercase">Recommended for you</h2>
        <p className="mt-2 text-xs text-slate-500 dark:text-slate-400">{error}</p>
        {onRetry && (
          <button type="button" onClick={onRetry} className={`${btnSecondary} mt-2`}>
            Try again
          </button>
        )}
      </section>
    );
  }

  const empty = pages.length === 0 && groups.length === 0 && accounts.length === 0;
  if (empty) {
    return null;
  }

  return (
    <div className="space-y-4">
      {pages.length > 0 && (
        <section className="rounded-2xl border border-slate-200/80 bg-white/70 p-4 dark:border-slate-800/80 dark:bg-slate-900/50">
          <h2 className="text-sm font-semibold tracking-wide uppercase">Recommended Pages</h2>
          <ul className="mt-3 space-y-2">
            {pages.map((page) => (
              <li
                key={page.id}
                className="rounded-xl border border-slate-200/70 p-2 dark:border-slate-800/70"
              >
                <button
                  type="button"
                  onClick={() => navigate(`p/${page.id}`)}
                  className="flex w-full items-center gap-2 text-left"
                >
                  <Avatar name={page.name} url={page.avatar_url} size="xs" />
                  <span className="min-w-0">
                    <span className="block truncate text-sm font-medium">{page.name}</span>
                    {page.category && (
                      <span className="block truncate text-xs text-slate-500 dark:text-slate-400">
                        {page.category}
                      </span>
                    )}
                  </span>
                </button>
                {showReasons && (
                  <p className="mt-1 text-[11px] text-slate-500 dark:text-slate-400">
                    {page.recommendation_reason}
                  </p>
                )}
              </li>
            ))}
          </ul>
        </section>
      )}

      {groups.length > 0 && (
        <section className="rounded-2xl border border-slate-200/80 bg-white/70 p-4 dark:border-slate-800/80 dark:bg-slate-900/50">
          <h2 className="text-sm font-semibold tracking-wide uppercase">Recommended Groups</h2>
          <ul className="mt-3 space-y-2">
            {groups.map((group) => (
              <li
                key={group.id}
                className="rounded-xl border border-slate-200/70 p-2 dark:border-slate-800/70"
              >
                <button
                  type="button"
                  onClick={() => navigate(`c/${group.id}`)}
                  className="flex w-full items-center gap-2 text-left"
                >
                  <Avatar name={group.name} url={group.avatar_url} size="xs" />
                  <span className="min-w-0">
                    <span className="block truncate text-sm font-medium">{group.name}</span>
                    <span className="block text-xs text-slate-500 dark:text-slate-400">
                      {group.members_count} members
                    </span>
                  </span>
                </button>
                {showReasons && (
                  <p className="mt-1 text-[11px] text-slate-500 dark:text-slate-400">
                    {group.recommendation_reason}
                  </p>
                )}
              </li>
            ))}
          </ul>
        </section>
      )}

      {accounts.length > 0 && (
        <section className="rounded-2xl border border-slate-200/80 bg-white/70 p-4 dark:border-slate-800/80 dark:bg-slate-900/50">
          <h2 className="text-sm font-semibold tracking-wide uppercase">Recommended Accounts</h2>
          <ul className="mt-3 space-y-2">
            {accounts.map((account) => (
              <li
                key={account.id}
                className="rounded-xl border border-slate-200/70 p-2 dark:border-slate-800/70"
              >
                <button
                  type="button"
                  onClick={() => navigate(`u/${account.id}`)}
                  className="flex w-full items-center gap-2 text-left"
                >
                  <Avatar name={account.display_name} url={account.avatar_url} size="xs" />
                  <span className="min-w-0">
                    <span className="block truncate text-sm font-medium">
                      {account.display_name}
                    </span>
                    <span className="block truncate text-xs text-slate-500 dark:text-slate-400">
                      @{account.username}
                      {account.mutual_count > 0 ? ` · ${account.mutual_count} mutual` : ''}
                    </span>
                  </span>
                </button>
                {showReasons && (
                  <p className="mt-1 text-[11px] text-slate-500 dark:text-slate-400">
                    {account.recommendation_reason}
                  </p>
                )}
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}
