import { createClient } from '@supabase/supabase-js';
import { getPublicEnvironment } from './env';

const env = getPublicEnvironment();

/**
 * Singleton Supabase client for the web application.
 * Uses only the publishable (client-safe) key per security baselines.
 */
export const supabase = createClient(env.supabaseUrl, env.supabasePublishableKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
  db: {
    // All Chatty tables and RPCs live in the `chatty` schema (ADR-0001).
    schema: 'chatty',
  },
});
