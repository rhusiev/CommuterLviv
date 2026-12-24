import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type HTMLAttributes,
  type ReactNode,
  type RefObject,
} from "react";
import { createPortal } from "react-dom";
import { useFocusTrap } from "../lib/focus";
import { FLOATING } from "../lib/screen";

/** The gap kept to the screen's edges, px */
const EDGE_PX = 8;

/** Content in its own layer over everything, under its `anchor` - or over it
 *  when it does not fit below and there is more room above - and no taller than
 *  that room, so it covers neither its anchor nor the screen's edge. A panel
 *  that scrolls or clips its content cannot cut it off, as it cut off popups
 *  placed inside it. `align` names the anchor's edge it lines up with; `fill`
 *  makes it as wide as the anchor. With `onAway` a click anywhere else only
 *  calls it: the page under is out of reach meanwhile - unless `through`, when
 *  that click also does what it would have done. `up` opens it over the anchor
 *  wherever it fits there, for an anchor at a phone's foot, so it never covers
 *  the tab bar under that */
export function Floating({
  anchor,
  align = "left",
  gap = 8,
  fill = false,
  onAway,
  trap = false,
  through = false,
  up = false,
  children,
  className = "",
  style,
  ...rest
}: {
  anchor: RefObject<HTMLElement | null>;
  align?: "left" | "right";
  gap?: number;
  fill?: boolean;
  onAway?: () => void;
  /** Holds Tab inside and gives Escape to `onAway`: for a dialog, never a menu */
  trap?: boolean;
  /** A click elsewhere closes it and still acts: for a note, not a dialog */
  through?: boolean;
  up?: boolean;
  children: ReactNode;
} & HTMLAttributes<HTMLDivElement>) {
  const self = useRef<HTMLDivElement>(null);
  useFocusTrap(self, trap, onAway);
  const [at, setAt] = useState<{ left: number; top: number; room: number; width: number } | null>(null);
  useLayoutEffect(() => {
    const place = () => {
      const a = anchor.current?.getBoundingClientRect();
      const s = self.current;
      if (!a || !s) return;
      const width = document.documentElement.clientWidth;
      const height = window.innerHeight;
      const left = Math.min(
        Math.max(align === "right" ? a.right - s.offsetWidth : a.left, EDGE_PX),
        width - s.offsetWidth - EDGE_PX,
      );
      const below = a.bottom + gap;
      const roomBelow = height - EDGE_PX - below;
      const roomAbove = a.top - gap - EDGE_PX;
      // Its whole height, whatever room it was last given
      const over = up
        ? s.scrollHeight <= roomAbove || roomAbove > roomBelow
        : s.scrollHeight > roomBelow && roomAbove > roomBelow;
      const room = over ? roomAbove : roomBelow;
      setAt({
        left: Math.max(left, EDGE_PX),
        top: over ? a.top - gap - Math.min(s.scrollHeight, room) : below,
        room,
        width: a.width,
      });
    };
    place();
    window.addEventListener("resize", place);
    // Any scroller moving the anchor moves this with it
    window.addEventListener("scroll", place, true);
    const resized =
      typeof ResizeObserver === "undefined" ? null : new ResizeObserver(place);
    if (self.current) resized?.observe(self.current);
    return () => {
      window.removeEventListener("resize", place);
      window.removeEventListener("scroll", place, true);
      resized?.disconnect();
    };
  }, [anchor, align, gap, up]);
  useEffect(() => {
    if (!through || !onAway) return;
    const away = (e: PointerEvent) => {
      const target = e.target as Node;
      if (!self.current?.contains(target) && !anchor.current?.contains(target)) onAway();
    };
    document.addEventListener("pointerdown", away, true);
    return () => document.removeEventListener("pointerdown", away, true);
  }, [through, onAway, anchor]);
  return createPortal(
    <>
      {onAway && !through && (
        <button aria-hidden tabIndex={-1} onClick={onAway} className="fixed inset-0 z-[69] cursor-default" />
      )}
      <div
        ref={self}
        {...rest}
        {...{ [FLOATING]: "" }}
        className={`fixed z-[70] ${className}`}
        style={{
          ...style,
          left: at?.left ?? 0,
          top: at?.top ?? 0,
          maxHeight: at?.room,
          ...(fill && { width: at?.width }),
          // Unseen until measured, so it never flashes at the corner; not hidden,
          // as what opens it may focus a control inside at once
          opacity: at ? undefined : 0,
        }}
      >
        {children}
      </div>
    </>,
    document.body,
  );
}
