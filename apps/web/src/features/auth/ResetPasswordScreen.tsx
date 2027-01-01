import React, { useState } from 'react';
import { BrandMark } from '@/components/ui/Brand';
import { btnPrimary, btnSecondary, inputClass, labelClass } from '@/components/ui/styles';
import { useI18n } from '@/lib/i18n';
import { supabase } from '@/lib/supabase';

interface ResetPasswordScreenProps {
  readonly onDone: () => void;
}

/** Shown after a password recovery email link opens Chatty on the Web. */
export const ResetPasswordScreen: React.FC<ResetPasswordScreenProps> = ({ onDone }) => {
  const { t } = useI18n();
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState(false);

  const handleSubmit = async (event: React.FormEvent) => {
    event.preventDefault();
    setError(null);
    if (password.length < 8) {
      setError(t('auth.err.passwordShort'));
      return;
    }
    if (password !== confirmPassword) {
      setError(t('auth.err.passwordMatch'));
      return;
    }
    setLoading(true);
    try {
      const { error: updateError } = await supabase.auth.updateUser({ password });
      if (updateError) {
        throw updateError;
      }
      setPassword('');
      setConfirmPassword('');
      setDone(true);
    } catch (cause: unknown) {
      setError(cause instanceof Error ? cause.message : t('reset.error'));
    } finally {
      setLoading(false);
    }
  };

  const handleBackToSignIn = async () => {
    await supabase.auth.signOut({ scope: 'local' }).catch(() => undefined);
    onDone();
  };

  return (
    <div className="flex min-h-dvh items-center justify-center px-4 py-10">
      <div className="w-full max-w-md space-y-6 rounded-3xl border border-slate-200/80 bg-white/85 p-6 shadow-xl dark:border-slate-800/80 dark:bg-slate-900/80">
        <div className="flex flex-col items-center gap-2 text-center">
          <BrandMark className="h-12 w-12" />
          <h1 className="text-xl font-semibold">{t('reset.title')}</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">{t('reset.subtitle')}</p>
        </div>

        {done ? (
          <div className="space-y-4">
            <p
              role="status"
              className="rounded-xl border border-emerald-500/20 bg-emerald-500/10 p-3 text-sm text-emerald-700 dark:text-emerald-300"
            >
              {t('reset.updated')}
            </p>
            <button type="button" onClick={onDone} className={`${btnPrimary} w-full`}>
              {t('reset.continue')}
            </button>
          </div>
        ) : (
          <form onSubmit={(event) => void handleSubmit(event)} className="space-y-4">
            {error && (
              <p
                role="alert"
                className="rounded-xl border border-red-500/20 bg-red-500/10 p-3 text-sm text-red-700 dark:text-red-300"
              >
                {error}
              </p>
            )}
            <label className="block">
              <span className={labelClass}>{t('reset.newPassword')}</span>
              <input
                type="password"
                autoComplete="new-password"
                required
                minLength={8}
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                className={inputClass}
              />
              <span className="mt-1 block text-xs text-slate-500 dark:text-slate-400">
                {t('reset.atLeast8')}
              </span>
            </label>
            <label className="block">
              <span className={labelClass}>{t('reset.confirmPassword')}</span>
              <input
                type="password"
                autoComplete="new-password"
                required
                value={confirmPassword}
                onChange={(event) => setConfirmPassword(event.target.value)}
                className={inputClass}
              />
            </label>
            <button type="submit" disabled={loading} className={`${btnPrimary} w-full`}>
              {loading ? t('reset.updating') : t('reset.update')}
            </button>
            <button
              type="button"
              onClick={() => void handleBackToSignIn()}
              className={`${btnSecondary} w-full`}
            >
              {t('reset.back')}
            </button>
          </form>
        )}
      </div>
    </div>
  );
};
