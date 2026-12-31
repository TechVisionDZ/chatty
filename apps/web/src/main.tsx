import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';

import { App } from '@/app/App';
import { ErrorBoundary } from '@/components/ErrorBoundary';
import { getPublicEnvironment } from '@/lib/env';
import { logger } from '@/lib/logger';

import './index.css';

const rootElement = document.getElementById('root');

if (!rootElement) {
  throw new Error('Application mount point "#root" was not found in index.html.');
}

let configError: string | null = null;
try {
  getPublicEnvironment();
} catch (error) {
  configError = error instanceof Error ? error.message : 'Invalid public configuration.';
  logger.error(configError);
}

logger.info('Web client starting');

createRoot(rootElement).render(
  <StrictMode>
    <ErrorBoundary>
      {configError ? (
        <div className="flex min-h-dvh items-center justify-center bg-slate-50 p-6 text-slate-900 dark:bg-slate-950 dark:text-white">
          <div className="max-w-md space-y-3 rounded-2xl border border-red-500/30 bg-red-500/10 p-6 text-center shadow-lg">
            <h1 className="text-lg font-semibold">Chatty Configuration Required</h1>
            <p className="text-sm text-slate-600 dark:text-slate-300">{configError}</p>
            <p className="text-xs text-slate-500 dark:text-slate-400">
              Please configure <code className="font-mono">VITE_SUPABASE_URL</code> and{' '}
              <code className="font-mono">VITE_SUPABASE_PUBLISHABLE_KEY</code> in Cloudflare Workers
              environment variables or deployment settings.
            </p>
          </div>
        </div>
      ) : (
        <App />
      )}
    </ErrorBoundary>
  </StrictMode>,
);
