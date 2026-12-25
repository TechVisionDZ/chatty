import type { ReactNode } from 'react';

interface AppShellProps {
  readonly children: ReactNode;
  readonly headerAction?: ReactNode;
}

export function AppShell({ children, headerAction }: AppShellProps) {
  return (
    <div className="flex min-h-dvh flex-col">
      <header className="border-b border-slate-200/80 bg-white/80 backdrop-blur-sm dark:border-slate-800 dark:bg-slate-950/80">
        <div className="mx-auto flex w-full max-w-5xl items-center justify-between gap-4 px-6 py-4">
          <div className="flex items-center gap-3">
            <span
              aria-hidden="true"
              className="grid size-9 place-items-center rounded-xl bg-brand-600 text-sm font-semibold text-white shadow-sm"
            >
              C
            </span>
            <div className="leading-tight">
              <p className="text-sm font-semibold tracking-tight">Chatty</p>
              <p className="text-xs text-slate-500 dark:text-slate-400">Global Social Network</p>
            </div>
          </div>
          {headerAction ?? (
            <span className="rounded-full border border-slate-200 px-3 py-1 text-xs font-medium text-slate-600 dark:border-slate-800 dark:text-slate-300">
              Phase 3
            </span>
          )}
        </div>
      </header>

      <main className="mx-auto w-full max-w-5xl flex-1 px-6 py-12">{children}</main>

      <footer className="border-t border-slate-200/80 py-6 dark:border-slate-800">
        <div className="mx-auto flex w-full max-w-5xl flex-col gap-2 px-6 text-xs text-slate-500 sm:flex-row sm:items-center sm:justify-between dark:text-slate-400">
          <p>© {new Date().getFullYear()} Chatty — Global Social Network</p>
          <p>Built by Tech Vision DZ</p>
        </div>
      </footer>
    </div>
  );
}
