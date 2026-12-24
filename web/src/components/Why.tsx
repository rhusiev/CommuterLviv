import { useId, useRef, useState, type PointerEvent, type ReactNode } from "react";
import { Floating } from "./Floating";
import { Icon } from "./Icon";

/** A word marked ⓘ that says `why` on hover, keyboard focus or a tap, in a
 *  bubble floating in its own layer, so nothing moves and no card clips it.
 *  It stays while the pointer is on the word or the bubble; Esc, blur or
 *  leaving both closes it. `align` names the word's edge the bubble keeps */
export function Why({
  why,
  label,
  align = "left",
  pill = "",
  children,
}: {
  why: string;
  /** Said for the button when it shows only the ⓘ */
  label?: string;
  align?: "left" | "right";
  /** The look of the word, inside a target tall enough to tap */
  pill?: string;
  children?: ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const id = useId();
  const word = useRef<HTMLButtonElement>(null);
  /** Pending close after the pointer left the word, cancelled if it reaches
   *  the bubble: the two are apart in the page, so the gap between is crossed */
  const closing = useRef<number | undefined>(undefined);
  /** A mouse only: a touch is a tap, which a browser follows with a made-up
   *  mouse leaving, and that closed what the tap opened */
  const hover = (on: boolean) => (e: PointerEvent) => {
    if (e.pointerType !== "mouse") return;
    window.clearTimeout(closing.current);
    if (on) setOpen(true);
    else closing.current = window.setTimeout(() => setOpen(false), 120);
  };
  return (
    <span
      className="relative inline-flex"
      onPointerEnter={hover(true)}
      onPointerLeave={hover(false)}
    >
      <button
        ref={word}
        type="button"
        aria-label={label}
        aria-describedby={open ? id : undefined}
        // A tap focuses, then clicks: the click only keeps it open
        onClick={(e) => {
          // It sits on cards that take a click of their own
          e.stopPropagation();
          setOpen(true);
        }}
        onFocus={() => setOpen(true)}
        onBlur={() => setOpen(false)}
        onKeyDown={(e) => {
          if (e.key !== "Escape" || !open) return;
          // The panel it may stand in stays open
          e.stopPropagation();
          setOpen(false);
        }}
        className="flex min-h-11 min-w-11 items-center justify-center rounded-full outline-none focus-visible:ring-2 focus-visible:ring-accent/70"
      >
        <span className={`inline-flex items-center gap-1 ${pill}`}>
          {children}
          <Icon name="info" className="size-3.5" />
        </span>
      </button>
      {open && (
        <Floating
          anchor={word}
          align={align}
          gap={2}
          role="tooltip"
          id={id}
          onPointerEnter={hover(true)}
          onPointerLeave={hover(false)}
          className="w-max max-w-64 rounded-lg bg-raised px-3 py-2 text-xs leading-snug text-slate-200 shadow-lg ring-1 ring-white/10"
        >
          {why}
        </Floating>
      )}
    </span>
  );
}
