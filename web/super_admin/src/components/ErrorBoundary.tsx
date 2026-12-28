import React from 'react';

/**
 * Last line of defence: a render error anywhere in the dashboard shows a friendly screen with a reload button
 * instead of a blank page. Plain utility classes only, so it still looks right if the error came from a
 * styled component (no legacy k-* component classes).
 */
export class ErrorBoundary extends React.Component<{ children: React.ReactNode }, { failed: boolean }> {
  state = { failed: false };

  static getDerivedStateFromError() { return { failed: true }; }

  componentDidCatch(error: unknown) {
    // Only the message: nothing from the page (tokens, customer data) goes to the console.
    console.error('dashboard crashed:', error instanceof Error ? error.message : 'unknown error');
  }

  render() {
    if (!this.state.failed) return this.props.children;
    return (
      <div role="alert" className="v21-admin flex min-h-screen flex-col items-center justify-center gap-4 bg-[#f3f6fb] px-6 text-center">
        <h1 className="text-2xl font-extrabold text-[#152f50]">Something went wrong</h1>
        <p className="max-w-sm text-sm text-slate-600">The dashboard hit an unexpected problem. Reloading usually fixes it, and your session stays signed in.</p>
        <button type="button" className="v21-primary-button" onClick={() => window.location.reload()}>Reload</button>
      </div>
    );
  }
}
