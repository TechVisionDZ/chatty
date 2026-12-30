import React, { useState } from 'react';
import { BrandMark } from '@/components/ui/Brand';
import { supabase } from '@/lib/supabase';

export type AuthMode = 'login' | 'register' | 'recovery';

export const AuthScreen: React.FC = () => {
  const [mode, setMode] = useState<AuthMode>('login');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [username, setUsername] = useState('');
  const [displayName, setDisplayName] = useState('');
  const [loading, setLoading] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const handleAuth = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError(null);
    setMessage(null);

    try {
      if (mode === 'login') {
        const { error: err } = await supabase.auth.signInWithPassword({
          email,
          password,
        });
        if (err) throw err;
        setMessage('Successfully logged in.');
      } else if (mode === 'register') {
        const { error: err } = await supabase.auth.signUp({
          email,
          password,
          options: {
            data: {
              username,
              display_name: displayName || username,
            },
            emailRedirectTo: window.location.origin,
          },
        });
        if (err) throw err;
        setMessage('Registration successful! Please check your email for verification.');
      } else if (mode === 'recovery') {
        const { error: err } = await supabase.auth.resetPasswordForEmail(email, {
          redirectTo: window.location.origin,
        });
        if (err) throw err;
        setMessage('Password recovery instructions sent to your email.');
      }
    } catch (err: unknown) {
      if (err instanceof Error) {
        setError(err.message);
      } else {
        setError('An unexpected authentication error occurred.');
      }
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="flex min-h-screen items-center justify-center bg-gradient-to-br from-slate-50 via-blue-50/20 to-slate-100 p-6 dark:from-slate-950 dark:via-slate-900 dark:to-slate-950">
      <div className="glass-card w-full max-w-md rounded-3xl border border-white/50 p-8 shadow-2xl backdrop-blur-2xl dark:border-slate-800/60">
        <div className="mb-8 text-center">
          <div className="mb-4 flex justify-center">
            <BrandMark className="h-28 w-auto drop-shadow-lg" />
          </div>
          <h1 className="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
            {mode === 'login' && 'Welcome back to Chatty'}
            {mode === 'register' && 'Create your Chatty account'}
            {mode === 'recovery' && 'Reset your password'}
          </h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            TECH VISION DZ Social Platform
          </p>
        </div>

        {error && (
          <div className="mb-6 rounded-xl border border-red-500/20 bg-red-500/10 p-4 text-sm text-red-600 dark:text-red-400">
            {error}
          </div>
        )}

        {message && (
          <div className="mb-6 rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-4 text-sm text-emerald-600 dark:text-emerald-400">
            {message}
          </div>
        )}

        <form onSubmit={handleAuth} className="space-y-4">
          {mode === 'register' && (
            <>
              <div>
                <label className="mb-1.5 block text-xs font-semibold tracking-wider text-slate-600 uppercase dark:text-slate-400">
                  Username
                </label>
                <input
                  type="text"
                  required
                  value={username}
                  onChange={(e) => setUsername(e.target.value)}
                  placeholder="e.g. techvisiondz"
                  className="w-full rounded-xl border border-slate-200 bg-white/50 px-4 py-3 text-sm focus:ring-2 focus:ring-electric-blue-500 focus:outline-none dark:border-slate-800 dark:bg-slate-900/50"
                />
              </div>
              <div>
                <label className="mb-1.5 block text-xs font-semibold tracking-wider text-slate-600 uppercase dark:text-slate-400">
                  Display Name
                </label>
                <input
                  type="text"
                  value={displayName}
                  onChange={(e) => setDisplayName(e.target.value)}
                  placeholder="e.g. TECH VISION DZ"
                  className="w-full rounded-xl border border-slate-200 bg-white/50 px-4 py-3 text-sm focus:ring-2 focus:ring-electric-blue-500 focus:outline-none dark:border-slate-800 dark:bg-slate-900/50"
                />
              </div>
            </>
          )}

          <div>
            <label className="mb-1.5 block text-xs font-semibold tracking-wider text-slate-600 uppercase dark:text-slate-400">
              Email Address
            </label>
            <input
              type="email"
              required
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder="you@example.com"
              className="w-full rounded-xl border border-slate-200 bg-white/50 px-4 py-3 text-sm focus:ring-2 focus:ring-electric-blue-500 focus:outline-none dark:border-slate-800 dark:bg-slate-900/50"
            />
          </div>

          {mode !== 'recovery' && (
            <div>
              <label className="mb-1.5 block text-xs font-semibold tracking-wider text-slate-600 uppercase dark:text-slate-400">
                Password
              </label>
              <input
                type="password"
                required
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="••••••••"
                className="w-full rounded-xl border border-slate-200 bg-white/50 px-4 py-3 text-sm focus:ring-2 focus:ring-electric-blue-500 focus:outline-none dark:border-slate-800 dark:bg-slate-900/50"
              />
            </div>
          )}

          <button
            type="submit"
            disabled={loading}
            className="glass-button w-full rounded-xl px-4 py-3.5 text-sm font-medium shadow-lg disabled:opacity-50"
          >
            {loading ? 'Processing...' : ''}
            {!loading && mode === 'login' && 'Sign In'}
            {!loading && mode === 'register' && 'Create Account'}
            {!loading && mode === 'recovery' && 'Send Reset Instructions'}
          </button>
        </form>

        <div className="mt-6 space-y-2 text-center text-sm text-slate-500 dark:text-slate-400">
          {mode === 'login' && (
            <>
              <p>
                Don't have an account?{' '}
                <button
                  onClick={() => setMode('register')}
                  className="font-semibold text-electric-blue-500 hover:underline"
                >
                  Sign up
                </button>
              </p>
              <p>
                <button
                  onClick={() => setMode('recovery')}
                  className="text-xs text-slate-400 hover:underline"
                >
                  Forgot password?
                </button>
              </p>
            </>
          )}
          {mode !== 'login' && (
            <p>
              Already have an account?{' '}
              <button
                onClick={() => setMode('login')}
                className="font-semibold text-electric-blue-500 hover:underline"
              >
                Sign in
              </button>
            </p>
          )}
        </div>
      </div>
    </div>
  );
};
