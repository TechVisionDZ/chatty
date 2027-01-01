import React, { useState } from 'react';
import { BrandMark } from '@/components/ui/Brand';
import { btnPrimary, btnSecondary, inputClass, labelClass } from '@/components/ui/styles';
import { supabase } from '@/lib/supabase';

import {
  EMPTY_REGISTRATION,
  GENDER_OPTIONS,
  REGISTRATION_STEPS,
  formatPhonePreview,
  normalizePhoneNumber,
  registrationMetadata,
  validateAllRegistration,
  validateRegistrationStep,
  type RegistrationData,
} from './registration';

export type AuthMode = 'login' | 'register' | 'recovery';

export const AuthScreen: React.FC = () => {
  const [mode, setMode] = useState<AuthMode>('login');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [registration, setRegistration] = useState<RegistrationData>(EMPTY_REGISTRATION);
  const [step, setStep] = useState(0);
  const [loading, setLoading] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const switchMode = (next: AuthMode) => {
    setMode(next);
    setError(null);
    setMessage(null);
    if (next === 'register') {
      setStep(0);
    }
  };

  const updateRegistration = (key: keyof RegistrationData) => (value: string) => {
    setRegistration((current) => ({ ...current, [key]: value }));
  };

  const handleAuth = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError(null);
    setMessage(null);

    try {
      if (mode === 'login') {
        const { error: err } = await supabase.auth.signInWithPassword({ email, password });
        if (err) throw err;
        setMessage('Successfully logged in.');
      } else if (mode === 'register') {
        const validationError = validateAllRegistration(registration);
        if (validationError) {
          setError(validationError);
          return;
        }
        const { error: err } = await supabase.auth.signUp({
          email: registration.email.trim(),
          password: registration.password,
          options: {
            data: registrationMetadata(registration),
            emailRedirectTo: window.location.origin,
          },
        });
        if (err) throw err;
        setMessage('Registration successful! Please check your email for verification.');
        setRegistration(EMPTY_REGISTRATION);
        setStep(0);
      } else {
        const { error: err } = await supabase.auth.resetPasswordForEmail(email, {
          redirectTo: window.location.origin,
        });
        if (err) throw err;
        setMessage('Password recovery instructions sent to your email.');
      }
    } catch (err: unknown) {
      setError(err instanceof Error ? err.message : 'An unexpected authentication error occurred.');
    } finally {
      setLoading(false);
    }
  };

  const goNext = () => {
    const validationError = validateRegistrationStep(step, registration);
    if (validationError) {
      setError(validationError);
      return;
    }
    setError(null);
    setStep((current) => Math.min(current + 1, REGISTRATION_STEPS.length - 1));
  };

  const goBack = () => {
    setError(null);
    setStep((current) => Math.max(current - 1, 0));
  };

  const submitRegistration = async (e: React.FormEvent) => {
    e.preventDefault();
    if (step < REGISTRATION_STEPS.length - 1) {
      goNext();
      return;
    }
    await handleAuth(e);
  };

  const renderRegistrationStep = () => {
    switch (step) {
      case 0:
        return (
          <>
            <div>
              <label htmlFor="register-first-name" className={labelClass}>
                First name
              </label>
              <input
                id="register-first-name"
                type="text"
                autoComplete="given-name"
                required
                maxLength={60}
                value={registration.firstName}
                onChange={(e) => updateRegistration('firstName')(e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label htmlFor="register-last-name" className={labelClass}>
                Last name
              </label>
              <input
                id="register-last-name"
                type="text"
                autoComplete="family-name"
                required
                maxLength={60}
                value={registration.lastName}
                onChange={(e) => updateRegistration('lastName')(e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label htmlFor="register-username" className={labelClass}>
                Username
              </label>
              <input
                id="register-username"
                type="text"
                autoComplete="username"
                required
                maxLength={30}
                value={registration.username}
                onChange={(e) => updateRegistration('username')(e.target.value)}
                placeholder="e.g. techvisiondz"
                className={inputClass}
              />
              <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
                3–30 characters: letters, numbers and underscore.
              </p>
            </div>
          </>
        );
      case 1:
        return (
          <>
            <div>
              <label htmlFor="register-age" className={labelClass}>
                Age
              </label>
              <input
                id="register-age"
                type="number"
                min={13}
                max={120}
                inputMode="numeric"
                required
                value={registration.age}
                onChange={(e) => updateRegistration('age')(e.target.value)}
                className={inputClass}
              />
              <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
                Chatty is for people aged 13 and older. Your age is private by default.
              </p>
            </div>
            <div>
              <label htmlFor="register-gender" className={labelClass}>
                Gender
              </label>
              <select
                id="register-gender"
                required
                value={registration.gender}
                onChange={(e) => updateRegistration('gender')(e.target.value)}
                className={inputClass}
              >
                <option value="">Select…</option>
                {GENDER_OPTIONS.map((option) => (
                  <option key={option.value} value={option.value}>
                    {option.label}
                  </option>
                ))}
              </select>
            </div>
          </>
        );
      case 2:
        return (
          <>
            <div>
              <label htmlFor="register-phone" className={labelClass}>
                Phone number
              </label>
              <input
                id="register-phone"
                type="tel"
                autoComplete="tel"
                required
                value={registration.phoneNumber}
                onChange={(e) => updateRegistration('phoneNumber')(e.target.value)}
                placeholder="+213555123456"
                className={inputClass}
              />
              <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
                Use the international format with country code.
                {normalizePhoneNumber(registration.phoneNumber)
                  ? ` Saved as ${formatPhonePreview(registration.phoneNumber)}.`
                  : ''}
              </p>
            </div>
            <div>
              <label htmlFor="register-country" className={labelClass}>
                Country
              </label>
              <input
                id="register-country"
                type="text"
                autoComplete="country-name"
                required
                maxLength={80}
                value={registration.country}
                onChange={(e) => updateRegistration('country')(e.target.value)}
                placeholder="e.g. Algeria"
                className={inputClass}
              />
              <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
                Your phone number and country are private and never shown publicly without your
                permission.
              </p>
            </div>
          </>
        );
      case 3:
        return (
          <>
            <div>
              <label htmlFor="register-email" className={labelClass}>
                Email address
              </label>
              <input
                id="register-email"
                type="email"
                autoComplete="email"
                required
                value={registration.email}
                onChange={(e) => updateRegistration('email')(e.target.value)}
                placeholder="you@example.com"
                className={inputClass}
              />
            </div>
            <div>
              <label htmlFor="register-password" className={labelClass}>
                Password
              </label>
              <input
                id="register-password"
                type="password"
                autoComplete="new-password"
                required
                minLength={8}
                value={registration.password}
                onChange={(e) => updateRegistration('password')(e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label htmlFor="register-confirm-password" className={labelClass}>
                Confirm password
              </label>
              <input
                id="register-confirm-password"
                type="password"
                autoComplete="new-password"
                required
                minLength={8}
                value={registration.confirmPassword}
                onChange={(e) => updateRegistration('confirmPassword')(e.target.value)}
                className={inputClass}
              />
            </div>
          </>
        );
      default:
        return (
          <dl className="space-y-2 rounded-xl border border-slate-200 bg-white/60 p-4 text-sm dark:border-slate-800 dark:bg-slate-900/50">
            {[
              ['Name', `${registration.firstName} ${registration.lastName}`.trim()],
              ['Username', `@${registration.username}`],
              ['Age', registration.age],
              [
                'Gender',
                GENDER_OPTIONS.find((option) => option.value === registration.gender)?.label ?? '',
              ],
              ['Phone', formatPhonePreview(registration.phoneNumber)],
              ['Country', registration.country],
              ['Email', registration.email],
            ].map(([label, value]) => (
              <div key={label} className="flex justify-between gap-3">
                <dt className="text-slate-500 dark:text-slate-400">{label}</dt>
                <dd className="text-right font-medium break-all">{value}</dd>
              </div>
            ))}
            <p className="pt-2 text-xs text-slate-500 dark:text-slate-400">
              By creating an account you agree to the Terms of Service and Privacy Policy. Your
              phone number, age, gender and country stay private unless you choose to share them.
            </p>
          </dl>
        );
    }
  };

  const isRegister = mode === 'register';
  const isReview = step === REGISTRATION_STEPS.length - 1;

  return (
    <div className="flex min-h-screen items-center justify-center bg-gradient-to-br from-slate-50 via-blue-50/20 to-slate-100 p-6 dark:from-slate-950 dark:via-slate-900 dark:to-slate-950">
      <div className="glass-card w-full max-w-md rounded-3xl border border-white/50 p-8 shadow-2xl backdrop-blur-2xl dark:border-slate-800/60">
        <div className="mb-6 text-center">
          <div className="mb-4 flex justify-center">
            <BrandMark className="h-24 w-auto drop-shadow-lg" />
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

        {isRegister && (
          <div className="mb-5 space-y-2" aria-label="Registration progress">
            <div className="flex items-center justify-between text-xs font-medium text-slate-600 dark:text-slate-300">
              <span>
                Step {step + 1} of {REGISTRATION_STEPS.length}
              </span>
              <span>{REGISTRATION_STEPS[step]}</span>
            </div>
            <div
              className="flex gap-1"
              role="progressbar"
              aria-valuemin={1}
              aria-valuemax={5}
              aria-valuenow={step + 1}
            >
              {REGISTRATION_STEPS.map((label, index) => (
                <span
                  key={label}
                  className={`h-1.5 flex-1 rounded-full ${
                    index <= step ? 'bg-electric-blue-500' : 'bg-slate-200 dark:bg-slate-700'
                  }`}
                />
              ))}
            </div>
          </div>
        )}

        {error && (
          <div
            role="alert"
            className="mb-4 rounded-xl border border-red-500/20 bg-red-500/10 p-3 text-sm text-red-600 dark:text-red-400"
          >
            {error}
          </div>
        )}

        {message && (
          <div
            role="status"
            className="mb-4 rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-3 text-sm text-emerald-600 dark:text-emerald-400"
          >
            {message}
          </div>
        )}

        <form
          onSubmit={isRegister ? submitRegistration : handleAuth}
          noValidate={isRegister}
          className="space-y-4"
        >
          {isRegister ? (
            renderRegistrationStep()
          ) : (
            <>
              <div>
                <label htmlFor="auth-email" className={labelClass}>
                  Email address
                </label>
                <input
                  id="auth-email"
                  type="email"
                  autoComplete="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="you@example.com"
                  className={inputClass}
                />
              </div>
              {mode === 'login' && (
                <div>
                  <label htmlFor="auth-password" className={labelClass}>
                    Password
                  </label>
                  <input
                    id="auth-password"
                    type="password"
                    autoComplete="current-password"
                    required
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder="••••••••"
                    className={inputClass}
                  />
                </div>
              )}
            </>
          )}

          {isRegister ? (
            <div className="flex gap-2">
              {step > 0 && (
                <button
                  type="button"
                  onClick={goBack}
                  disabled={loading}
                  className={`${btnSecondary} flex-1 justify-center`}
                >
                  Back
                </button>
              )}
              <button
                type="submit"
                disabled={loading}
                className={`${btnPrimary} flex-1 justify-center disabled:opacity-50`}
              >
                {loading ? 'Creating account…' : isReview ? 'Create account' : 'Next'}
              </button>
            </div>
          ) : (
            <button
              type="submit"
              disabled={loading}
              className={`${btnPrimary} w-full justify-center py-3 disabled:opacity-50`}
            >
              {loading ? 'Processing…' : mode === 'login' ? 'Sign in' : 'Send reset instructions'}
            </button>
          )}
        </form>

        <div className="mt-6 space-y-2 text-center text-sm text-slate-500 dark:text-slate-400">
          {mode === 'login' && (
            <>
              <p>
                Don&apos;t have an account?{' '}
                <button
                  type="button"
                  onClick={() => switchMode('register')}
                  className="font-semibold text-electric-blue-500 hover:underline"
                >
                  Sign up
                </button>
              </p>
              <p>
                <button
                  type="button"
                  onClick={() => switchMode('recovery')}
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
                type="button"
                onClick={() => switchMode('login')}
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
