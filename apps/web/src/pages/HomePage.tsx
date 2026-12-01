import { StatusBadge, type StatusTone } from '@/components/ui/StatusBadge';
import { env } from '@/lib/env';

interface FoundationItem {
  readonly label: string;
  readonly description: string;
  readonly status: string;
  readonly tone: StatusTone;
}

const backendConfigured = env.supabaseUrl !== undefined;

const foundationItems: readonly FoundationItem[] = [
  {
    label: 'Web client',
    description: 'React, TypeScript, Vite, and Tailwind CSS 4 with strict type and lint gates.',
    status: 'Ready',
    tone: 'ready',
  },
  {
    label: 'Android client',
    description: 'Kotlin, Jetpack Compose, and Material 3 organized by Clean Architecture layers.',
    status: 'Ready',
    tone: 'ready',
  },
  {
    label: 'API contracts',
    description: 'OpenAPI and JSON Schema workspace reserved for the first approved contract.',
    status: 'Planned',
    tone: 'planned',
  },
  {
    label: 'Supabase backend',
    description: backendConfigured
      ? 'Local configuration detected. Integration begins in an approved later step.'
      : 'No project configured. No keys, migrations, or remote resources exist yet.',
    status: backendConfigured ? 'Configured' : 'Not configured',
    tone: backendConfigured ? 'ready' : 'pending',
  },
];

export function HomePage() {
  return (
    <div className="space-y-10">
      <section className="max-w-2xl space-y-4">
        <p className="text-sm font-medium text-brand-600 dark:text-brand-500">
          Phase 01 · Foundation
        </p>
        <h1 className="text-4xl font-semibold tracking-tight text-balance sm:text-5xl">
          Global Social Network
        </h1>
        <p className="text-lg leading-relaxed text-slate-600 dark:text-slate-300">
          A shared social platform built as a modular monolith: one repository, two native-quality
          clients, and a single Supabase backend.
        </p>
        <p className="text-sm leading-relaxed text-slate-500 dark:text-slate-400">
          This shell exists to prove the toolchain. Authentication, feeds, messaging, and database
          integration are intentionally absent and will be introduced only after the foundation is
          reviewed.
        </p>
      </section>

      <section aria-labelledby="foundation-heading" className="space-y-4">
        <h2 id="foundation-heading" className="text-sm font-semibold tracking-wide uppercase">
          Foundation status
        </h2>
        <ul className="grid gap-4 sm:grid-cols-2">
          {foundationItems.map((item) => (
            <li
              key={item.label}
              className="flex h-full flex-col justify-between gap-4 rounded-xl border border-slate-200 bg-white p-5 shadow-sm dark:border-slate-800 dark:bg-slate-900"
            >
              <div className="space-y-2">
                <h3 className="font-medium">{item.label}</h3>
                <p className="text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                  {item.description}
                </p>
              </div>
              <div>
                <StatusBadge tone={item.tone}>{item.status}</StatusBadge>
              </div>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
