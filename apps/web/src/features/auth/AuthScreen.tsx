import React, { useState } from 'react';
import { BrandMark } from '@/components/ui/Brand';
import { Icon3D } from '@/components/ui/Icon3D';
import { btnPrimary, btnSecondary, inputClass, labelClass } from '@/components/ui/styles';
import { useI18n } from '@/lib/i18n';
import { supabase } from '@/lib/supabase';

import {
  EMPTY_REGISTRATION,
  REGISTRATION_STEPS,
  formatPhonePreview,
  normalizePhoneNumber,
  registrationMetadata,
  validateAllRegistration,
  validateRegistrationStep,
  type RegistrationData,
} from './registration';

export type AuthMode = 'login' | 'register' | 'recovery';

const GENDER_VALUES = ['male', 'female', 'other', 'prefer_not_to_say'] as const;

function validationKey(message: string | null): string | null {
  if (!message) return null;
  if (message.startsWith('First name is required')) return 'auth.err.firstNameRequired';
  if (message.startsWith('First name is too long')) return 'auth.err.firstNameLong';
  if (message.startsWith('Last name is required')) return 'auth.err.lastNameRequired';
  if (message.startsWith('Last name is too long')) return 'auth.err.lastNameLong';
  if (message.startsWith('Username must be')) return 'auth.err.username';
  if (message.startsWith('Enter your age')) return 'auth.err.ageNumber';
  if (message.includes('at least 13')) return 'auth.err.ageMin';
  if (message.startsWith('Select a gender')) return 'auth.err.gender';
  if (message.startsWith('Enter a valid international phone')) return 'auth.err.phone';
  if (message.startsWith('Country is required')) return 'auth.err.countryRequired';
  if (message.startsWith('Country name is too long')) return 'auth.err.countryLong';
  if (message.startsWith('Enter a valid email')) return 'auth.err.email';
  if (message.includes('at least 8 characters')) return 'auth.err.passwordShort';
  if (message.includes('do not match')) return 'auth.err.passwordMatch';
  return 'common.error';
}

export const AuthScreen: React.FC = () => {
  const { t } = useI18n();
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

  const setValidationError = (raw: string | null) => {
    const key = validationKey(raw);
    setError(key ? t(key) : raw);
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
        setMessage(t('auth.loggedIn'));
      } else if (mode === 'register') {
        const validationError = validateAllRegistration(registration);
        if (validationError) {
          setValidationError(validationError);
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
        setMessage(t('auth.registered'));
        setRegistration(EMPTY_REGISTRATION);
        setStep(0);
      } else {
        const { error: err } = await supabase.auth.resetPasswordForEmail(email, {
          redirectTo: window.location.origin,
        });
        if (err) throw err;
        setMessage(t('auth.recoverySent'));
      }
    } catch (err: unknown) {
      setError(err instanceof Error ? err.message : t('auth.authError'));
    } finally {
      setLoading(false);
    }
  };

  const goNext = () => {
    const validationError = validateRegistrationStep(step, registration);
    if (validationError) {
      setValidationError(validationError);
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
                {t('auth.firstName')}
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
                {t('auth.lastName')}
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
                {t('auth.username')}
              </label>
              <input
                id="register-username"
                type="text"
                autoComplete="username"
                required
                maxLength={30}
                value={registration.username}
                onChange={(e) => updateRegistration('username')(e.target.value)}
                placeholder={t('auth.usernamePlaceholder')}
                className={inputClass}
              />
              <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
                {t('auth.usernameHint')}
              </p>
            </div>
          </>
        );
      case 1:
        return (
          <>
            <div>
              <label htmlFor="register-age" className={labelClass}>
                {t('auth.age')}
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
              <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">{t('auth.ageHint')}</p>
            </div>
            <div>
              <label htmlFor="register-gender" className={labelClass}>
                {t('auth.gender')}
              </label>
              <select
                id="register-gender"
                required
                value={registration.gender}
                onChange={(e) => updateRegistration('gender')(e.target.value)}
                className={inputClass}
              >
                <option value="">{t('auth.select')}</option>
                {GENDER_VALUES.map((value) => (
                  <option key={value} value={value}>
                    {t(`auth.gender.${value}`)}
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
                {t('auth.phone')}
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
                {t('auth.phoneHint')}
                {normalizePhoneNumber(registration.phoneNumber)
                  ? ` ${t('auth.phoneSaved', {
                      phone: formatPhonePreview(registration.phoneNumber),
                    })}`
                  : ''}
              </p>
            </div>
            <div>
              <label htmlFor="register-country" className={labelClass}>
                {t('auth.country')}
              </label>
              <input
                id="register-country"
                type="text"
                autoComplete="country-name"
                required
                maxLength={80}
                value={registration.country}
                onChange={(e) => updateRegistration('country')(e.target.value)}
                placeholder={t('auth.countryPlaceholder')}
                className={inputClass}
              />
              <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
                {t('auth.countryHint')}
              </p>
            </div>
          </>
        );
      case 3:
        return (
          <>
            <div>
              <label htmlFor="register-email" className={labelClass}>
                {t('auth.emailAddress')}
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
                {t('auth.password')}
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
                {t('auth.confirmPassword')}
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
            {(
              [
                ['auth.nameLabel', `${registration.firstName} ${registration.lastName}`.trim()],
                ['auth.username', `@${registration.username}`],
                ['auth.age', registration.age],
                ['auth.gender', t(`auth.gender.${registration.gender || 'prefer_not_to_say'}`)],
                ['auth.phoneLabel', formatPhonePreview(registration.phoneNumber)],
                ['auth.countryLabel', registration.country],
                ['auth.emailLabel', registration.email],
              ] as ReadonlyArray<readonly [string, string]>
            ).map(([labelKey, value]) => (
              <div key={labelKey} className="flex justify-between gap-3">
                <dt className="text-slate-500 dark:text-slate-400">{t(labelKey)}</dt>
                <dd className="text-end font-medium break-all">{value}</dd>
              </div>
            ))}
            <p className="pt-2 text-xs text-slate-500 dark:text-slate-400">
              {t('auth.reviewNotice')}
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
            {mode === 'login' && t('auth.welcomeBack')}
            {mode === 'register' && t('auth.createTitle')}
            {mode === 'recovery' && t('auth.resetTitle')}
          </h1>
          <p className="mt-1 flex items-center justify-center gap-1.5 text-sm text-slate-500 dark:text-slate-400">
            <Icon3D name="security" className="size-4" decorative />
            {t('auth.tagline')}
          </p>
        </div>

        {isRegister && (
          <div className="mb-5 space-y-2" aria-label={t('auth.registrationProgress')}>
            <div className="flex items-center justify-between text-xs font-medium text-slate-600 dark:text-slate-300">
              <span>
                {t('auth.stepOf', {
                  step: step + 1,
                  total: REGISTRATION_STEPS.length,
                })}
              </span>
              <span>{t(`auth.step.${step}`)}</span>
            </div>
            <div
              className="flex gap-1"
              role="progressbar"
              aria-valuemin={1}
              aria-valuemax={5}
              aria-valuenow={step + 1}
            >
              {REGISTRATION_STEPS.map((_, index) => (
                <span
                  key={index}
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
                  {t('auth.emailAddress')}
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
                    {t('auth.password')}
                  </label>
                  <input
                    id="auth-password"
                    type="password"
                    autoComplete="current-password"
                    required
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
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
                  {t('auth.back')}
                </button>
              )}
              <button
                type="submit"
                disabled={loading}
                className={`${btnPrimary} flex-1 justify-center disabled:opacity-50`}
              >
                {loading
                  ? t('auth.creating')
                  : isReview
                    ? t('auth.createAccount')
                    : t('auth.next')}
              </button>
            </div>
          ) : (
            <button
              type="submit"
              disabled={loading}
              className={`${btnPrimary} w-full justify-center py-3 disabled:opacity-50`}
            >
              {loading
                ? t('auth.processing')
                : mode === 'login'
                  ? t('auth.signIn')
                  : t('auth.sendReset')}
            </button>
          )}
        </form>

        <div className="mt-6 space-y-2 text-center text-sm text-slate-500 dark:text-slate-400">
          {mode === 'login' && (
            <>
              <p>
                {t('auth.noAccount')}{' '}
                <button
                  type="button"
                  onClick={() => switchMode('register')}
                  className="text-electric-blue-500 font-semibold hover:underline"
                >
                  {t('auth.signUp')}
                </button>
              </p>
              <p>
                <button
                  type="button"
                  onClick={() => switchMode('recovery')}
                  className="text-xs text-slate-400 hover:underline"
                >
                  {t('auth.forgot')}
                </button>
              </p>
            </>
          )}
          {mode !== 'login' && (
            <p>
              {t('auth.haveAccount')}{' '}
              <button
                type="button"
                onClick={() => switchMode('login')}
                className="text-electric-blue-500 font-semibold hover:underline"
              >
                {t('auth.signIn')}
              </button>
            </p>
          )}
        </div>
      </div>
    </div>
  );
};
