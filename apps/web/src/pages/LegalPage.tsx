import type { ReactNode } from 'react';

import { btnSecondary } from '@/components/ui/styles';
import { navigate } from '@/lib/router';

type LegalDoc = 'terms' | 'privacy' | 'guidelines';

interface LegalPageProps {
  readonly doc: LegalDoc;
}

const UPDATED = '25 December 2026';

function Section({ title, children }: { readonly title: string; readonly children: ReactNode }) {
  return (
    <section className="space-y-2">
      <h2 className="text-lg font-semibold tracking-tight">{title}</h2>
      <div className="space-y-2 text-sm leading-relaxed text-slate-600 dark:text-slate-300">
        {children}
      </div>
    </section>
  );
}

function Terms() {
  return (
    <>
      <Section title="1. About Chatty">
        <p>
          Chatty is a social network that lets people publish posts, stories, comments and messages,
          join communities, and follow each other. By creating an account or using the service you
          agree to these Terms.
        </p>
      </Section>
      <Section title="2. Your account">
        <p>
          You must provide accurate registration details and keep your credentials secure. You are
          responsible for activity under your account. You must be old enough to consent to digital
          services in your jurisdiction.
        </p>
      </Section>
      <Section title="3. Content and conduct">
        <p>
          You keep ownership of content you create. You grant Chatty a non-exclusive licence to
          host, display and distribute that content to operate the service. You must follow the
          Community Guidelines and applicable law.
        </p>
        <p>
          Moderators may hide content, restrict accounts, or remove communities that violate the
          rules. Automated external moderation and video transcoding are not connected on this
          deployment; moderation is performed by authorised staff through the admin console.
        </p>
      </Section>
      <Section title="4. Termination">
        <p>
          You can deactivate or permanently delete your account at any time from Settings. We may
          suspend accounts that breach these Terms or the law.
        </p>
      </Section>
      <Section title="5. Disclaimers and liability">
        <p>
          The service is provided “as is” to the extent permitted by law. We are not liable for
          user-generated content or for indirect or consequential losses.
        </p>
      </Section>
      <Section title="6. Changes">
        <p>
          We may update these Terms as the product evolves. Material changes will be announced in
          the app. Continued use after changes take effect constitutes acceptance.
        </p>
      </Section>
    </>
  );
}

function Privacy() {
  return (
    <>
      <Section title="What we store">
        <p>
          Account data (email address managed by our authentication provider, username, display
          name, bio, optional website and location), the content you create (posts, media, comments,
          stories, messages, community memberships), your settings, and moderation records.
          Passwords are never stored by Chatty; authentication is handled by Supabase Auth.
        </p>
      </Section>
      <Section title="How we use it">
        <p>
          To provide and secure the service, personalise what you see (for example private accounts
          and followers-only posts), deliver in-app notifications, and enforce our rules. Row Level
          Security policies enforce who can read or change each record.
        </p>
      </Section>
      <Section title="Cookies and analytics">
        <p>
          Chatty stores a session token in your browser so you stay signed in. Analytics cookies are
          off by default and no third-party analytics or advertising script is loaded by this build.
          If you enable the analytics preference in Settings, only data you have consented to would
          be used.
        </p>
      </Section>
      <Section title="Sharing">
        <p>
          We do not sell personal data. Hosting and database infrastructure is provided by Supabase
          and your data is processed on that infrastructure. Email and push notification providers
          and an external media-transcoding service are not connected on this deployment.
        </p>
      </Section>
      <Section title="Your rights">
        <p>
          From Settings you can access, export a machine-readable copy of your data, correct your
          profile, deactivate your account, or permanently delete your account and associated data.
          To make another privacy request, contact the project maintainers through the repository.
        </p>
      </Section>
      <Section title="Retention">
        <p>
          Data is kept while your account is active. Deactivated accounts are hidden from other
          users. Deletion removes your account and cascades to your content; moderation logs may
          retain limited records for integrity and legal compliance.
        </p>
      </Section>
    </>
  );
}

function Guidelines() {
  return (
    <>
      <Section title="Be respectful">
        <p>
          No harassment, threats, hate speech, doxxing, or targeted abuse. Disagree with ideas, not
          people.
        </p>
      </Section>
      <Section title="Keep it lawful">
        <p>
          No illegal content, fraud, impersonation, non-consensual intimate imagery, or content that
          exploits minors.
        </p>
      </Section>
      <Section title="No spam or manipulation">
        <p>
          No bulk spam, fake engagement, scams, malware links, or automated manipulation. Use
          #hashtags and mentions honestly.
        </p>
      </Section>
      <Section title="Respect privacy">
        <p>
          Do not share other people’s private information. Private accounts and followers-only posts
          are enforced by the platform, do not try to circumvent them.
        </p>
      </Section>
      <Section title="Reporting and appeals">
        <p>
          Every post, comment, profile, message and community can be reported. Moderators review
          open reports in the admin console and record a resolution. If you believe a moderation
          decision is wrong, contact the maintainers through the repository with the details of your
          case.
        </p>
      </Section>
    </>
  );
}

const TITLES: Record<LegalDoc, string> = {
  terms: 'Terms of Service',
  privacy: 'Privacy Policy',
  guidelines: 'Community Guidelines',
};

export function LegalPage({ doc }: LegalPageProps) {
  return (
    <div className="mx-auto max-w-2xl space-y-6">
      <button type="button" onClick={() => navigate('feed')} className={btnSecondary}>
        ← Back to Chatty
      </button>
      <header className="space-y-1">
        <h1 className="text-2xl font-semibold tracking-tight">{TITLES[doc]}</h1>
        <p className="text-xs text-slate-500 dark:text-slate-400">Last updated: {UPDATED}</p>
      </header>
      <div className="space-y-6 rounded-2xl border border-slate-200/80 bg-white/80 p-5 dark:border-slate-800/80 dark:bg-slate-900/60">
        {doc === 'terms' ? <Terms /> : doc === 'privacy' ? <Privacy /> : <Guidelines />}
      </div>
      <div className="flex flex-wrap gap-3 text-sm">
        <button
          type="button"
          onClick={() => navigate('legal/terms')}
          className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
        >
          Terms
        </button>
        <button
          type="button"
          onClick={() => navigate('legal/privacy')}
          className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
        >
          Privacy
        </button>
        <button
          type="button"
          onClick={() => navigate('legal/guidelines')}
          className="text-electric-blue-600 hover:underline dark:text-ice-cyan-400"
        >
          Guidelines
        </button>
      </div>
    </div>
  );
}
