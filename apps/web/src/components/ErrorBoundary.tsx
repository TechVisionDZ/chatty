import { Component, type ErrorInfo, type ReactNode } from 'react';

interface ErrorBoundaryProps {
  readonly children: ReactNode;
}

interface ErrorBoundaryState {
  readonly hasError: boolean;
}

export class ErrorBoundary extends Component<ErrorBoundaryProps, ErrorBoundaryState> {
  public override state: ErrorBoundaryState = { hasError: false };

  public static getDerivedStateFromError(): ErrorBoundaryState {
    return { hasError: true };
  }

  public override componentDidCatch(error: Error, info: ErrorInfo): void {
    // Keep the details in the console for debugging; never expose stack traces
    // or sensitive values to end users.
    console.error('Unhandled UI error', error.name, info.componentStack);
  }

  public override render(): ReactNode {
    if (this.state.hasError) {
      return (
        <div className="flex min-h-dvh items-center justify-center p-6">
          <div
            role="alert"
            className="max-w-md space-y-3 rounded-2xl border border-red-500/30 bg-red-500/5 p-6 text-center"
          >
            <h1 className="text-lg font-semibold">Something went wrong</h1>
            <p className="text-sm text-slate-600 dark:text-slate-300">
              An unexpected error interrupted Chatty. Reload the page to try again.
            </p>
            <button
              type="button"
              onClick={() => window.location.reload()}
              className="glass-button rounded-lg px-4 py-2 text-sm"
            >
              Reload Chatty
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}
