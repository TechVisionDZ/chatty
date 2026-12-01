import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';

import { App } from '@/app/App';
import { getPublicEnvironment } from '@/lib/env';
import { logger } from '@/lib/logger';

import './index.css';

const rootElement = document.getElementById('root');

if (!rootElement) {
  throw new Error('Application mount point "#root" was not found in index.html.');
}

try {
  getPublicEnvironment();
} catch (error) {
  const message = error instanceof Error ? error.message : 'Invalid public configuration.';
  logger.error(message);
  rootElement.textContent = message;
  throw error;
}

logger.info('Web client starting');

createRoot(rootElement).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
