import { useEffect } from "react";

/** How long a toast stands before it goes on its own: chosen, long enough to
 *  read a line and reach its button */
export const TOAST_MS = 6000;

/** A line that floats over the page for `TOAST_MS`, with at most one action
 *  beside it. It moves nothing under it and says what happened, not what to do */
export function Toast({
  text,
  action,
  onAction,
  onGone,
}: {
  text: string;
  /** Left out where there is nothing to undo, as for a set saved */
  action?: string;
  onAction?: () => void;
  /** Its time is up */
  onGone: () => void;
}) {
  useEffect(() => {
    const id = window.setTimeout(onGone, TOAST_MS);
    return () => window.clearTimeout(id);
  }, [text, onGone]);
  return (
    <div
      role="status"
      className={`panel pointer-events-auto flex w-full max-w-md items-center gap-2 py-1 pl-4 text-sm ${action ? "pr-1" : "pr-4"}`}
    >
      <p className="min-w-0 flex-1 py-2 text-slate-200">{text}</p>
      {action && (
        <button onClick={onAction} className="btn-quiet h-11 shrink-0 font-medium text-accent">
          {action}
        </button>
      )}
    </div>
  );
}
