import fs from 'node:fs';
import { fileURLToPath, URL } from 'node:url';

import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import { loadEnv } from 'vite';
import { defineConfig, type Plugin } from 'vitest/config';

const rootDir = fileURLToPath(new URL('.', import.meta.url));
const swTemplatePath = fileURLToPath(new URL('./firebase-messaging-sw.template.js', import.meta.url));

function readPublicFirebaseConfig(env: Record<string, string>): Record<string, string> | null {
  const required = {
    apiKey: env.VITE_FIREBASE_API_KEY?.trim(),
    authDomain: env.VITE_FIREBASE_AUTH_DOMAIN?.trim(),
    projectId: env.VITE_FIREBASE_PROJECT_ID?.trim(),
    messagingSenderId: env.VITE_FIREBASE_MESSAGING_SENDER_ID?.trim(),
    appId: env.VITE_FIREBASE_APP_ID?.trim(),
  };
  if (Object.values(required).some((value) => !value)) {
    return null;
  }
  const config: Record<string, string> = {
    apiKey: required.apiKey as string,
    authDomain: required.authDomain as string,
    projectId: required.projectId as string,
    messagingSenderId: required.messagingSenderId as string,
    appId: required.appId as string,
  };
  const storageBucket = env.VITE_FIREBASE_STORAGE_BUCKET?.trim();
  if (storageBucket) {
    config.storageBucket = storageBucket;
  }
  return config;
}

function renderServiceWorker(env: Record<string, string>): string {
  const template = fs.readFileSync(swTemplatePath, 'utf8');
  const config = readPublicFirebaseConfig(env);
  return template.replace('__FIREBASE_CONFIG__', JSON.stringify(config));
}

function firebaseServiceWorkerPlugin(env: Record<string, string>): Plugin {
  return {
    name: 'chatty-firebase-messaging-sw',
    configureServer(server) {
      server.middlewares.use('/firebase-messaging-sw.js', (_request, response) => {
        response.setHeader('Content-Type', 'application/javascript; charset=utf-8');
        response.setHeader('Cache-Control', 'no-store');
        response.end(renderServiceWorker(env));
      });
    },
    generateBundle() {
      this.emitFile({
        type: 'asset',
        fileName: 'firebase-messaging-sw.js',
        source: renderServiceWorker(env),
      });
    },
  };
}

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, rootDir, 'VITE_');
  return {
    plugins: [react(), tailwindcss(), firebaseServiceWorkerPlugin(env)],
    resolve: {
      alias: {
        '@': fileURLToPath(new URL('./src', import.meta.url)),
      },
    },
    server: {
      port: 5173,
      strictPort: true,
    },
    preview: {
      port: 4173,
      strictPort: true,
    },
    build: {
      sourcemap: true,
    },
    test: {
      environment: 'jsdom',
      setupFiles: ['./src/test/setup.ts'],
      css: false,
      restoreMocks: true,
      include: ['src/**/*.{test,spec}.{ts,tsx}'],
    },
  };
});
