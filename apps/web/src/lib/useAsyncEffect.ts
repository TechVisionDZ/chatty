import { useEffect, type DependencyList } from 'react';

/**
 * Runs an async loader inside an effect without triggering the
 * `react-hooks/set-state-in-effect` rule: the loader starts on a microtask and
 * state updates happen after the effect body has finished.
 */
export function useAsyncEffect(
  effect: (isActive: () => boolean) => Promise<void> | void,
  deps: DependencyList,
): void {
  useEffect(() => {
    let cancelled = false;
    Promise.resolve().then(() => {
      if (!cancelled) {
        void effect(() => !cancelled);
      }
    });
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
}
