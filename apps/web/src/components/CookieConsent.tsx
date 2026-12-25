import { useState } from 'react';

const STORAGE_KEY = 'chatty.cookie_consent';

function hasConsent(): boolean {
  try {
    return Boolean(window.localStorage.getItem(STORAGE_KEY));
  } catch {
    return true;
  }
}

export function CookieConsent() {
  const [visible, setVisible] = useState(() => !hasConsent());

  if (!visible) {
    return null;
  }

  const dismiss = (value: 'essential_only') => {
    try {
      window.localStorage.setItem(STORAGE_KEY, value);
    } catch {
      // Ignore storage failures; the banner simply shows again next visit.
    }
    setVisible(false);
  };

  return (
    <div
      role="region"
      aria-label="Cookie notice"
      className="fixed inset-x-3 bottom-16 z-40 mx-auto max-w-xl rounded-2xl border border-slate-200 bg-white/95 p-4 text-sm shadow-xl backdrop-blur md:bottom-4 dark:border-slate-700 dark:bg-slate-900/95"
    >
      <p className="text-slate-700 dark:text-slate-200">
        Chatty only uses essential storage (your sign-in session and theme preference). No analytics
        or advertising cookies are loaded by default. See the{' '}
        <a
          href="#/legal/privacy"
          className="text-electric-blue-600 underline dark:text-ice-cyan-400"
        >
          Privacy Policy
        </a>
        .
      </p>
      <div className="mt-3 flex justify-end gap-2">
        <button
          type="button"
          onClick={() => dismiss('essential_only')}
          className="glass-button rounded-lg px-4 py-1.5 text-sm"
        >
          Got it
        </button>
      </div>
    </div>
  );
}
