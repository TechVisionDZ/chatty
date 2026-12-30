import { BrandMark } from '@/components/ui/Brand';
import { StatusBadge, type StatusTone } from '@/components/ui/StatusBadge';

interface ProductItem {
  readonly label: string;
  readonly description: string;
  readonly status: string;
  readonly tone: StatusTone;
}

const productItems: readonly ProductItem[] = [
  {
    label: 'Web client',
    description:
      'React, TypeScript, Vite, and Tailwind CSS 4 client with feeds, profiles, stories, messaging, communities, notifications, settings and moderation.',
    status: 'Available',
    tone: 'ready',
  },
  {
    label: 'Android client',
    description:
      'Kotlin, Jetpack Compose, and Material 3 client connected to the same Supabase Auth, tables, RPCs and Storage buckets.',
    status: 'Available',
    tone: 'ready',
  },
  {
    label: 'API contracts',
    description: 'OpenAPI and JSON Schema workspace that documents the public backend contracts.',
    status: 'Planned',
    tone: 'planned',
  },
  {
    label: 'Supabase backend',
    description:
      'Twelve ordered migrations for the chatty schema with RLS, RPCs and storage policies. Apply them to the remote project and expose the chatty schema to the Data API to connect clients.',
    status: 'Awaiting remote setup',
    tone: 'pending',
  },
];

export function HomePage() {
  return (
    <div className="space-y-10">
      <section className="max-w-2xl space-y-4">
        <BrandMark className="h-24 w-auto drop-shadow-sm" />
        <p className="text-sm font-medium text-brand-600 dark:text-brand-500">
          Connect, Share, Build Community
        </p>
        <h1 className="text-4xl font-semibold tracking-tight text-balance sm:text-5xl">Chatty</h1>
        <p className="text-lg leading-relaxed text-slate-600 dark:text-slate-300">
          A shared social platform built as a modular monolith: one repository, two native-quality
          clients, and a single Supabase backend.
        </p>
        <p className="text-sm leading-relaxed text-slate-500 dark:text-slate-400">
          Sign in to open the feed. The web and Android clients use the same chatty schema, RPCs,
          storage buckets, and row-level security policies.
        </p>
        <a href="#/feed" className="glass-button inline-flex rounded-lg px-4 py-2 text-sm">
          Open the feed
        </a>
      </section>

      <section aria-labelledby="foundation-heading" className="space-y-4">
        <h2 id="foundation-heading" className="text-sm font-semibold tracking-wide uppercase">
          Platform status
        </h2>
        <ul className="grid gap-4 sm:grid-cols-2">
          {productItems.map((item) => (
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
