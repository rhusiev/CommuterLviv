import { useEffect, useState, useSyncExternalStore } from "react";

/** Tailwind's `sm`: below it panels span the width, at the foot of the page */
const PHONE = "(width < 40rem)";

const onPhone = (changed: () => void) => {
  const query = window.matchMedia(PHONE);
  query.addEventListener("change", changed);
  return () => query.removeEventListener("change", changed);
};

/** Whether the page is as narrow as a phone's, for what is laid out in another
 *  order there; what only looks different is `max-sm:` */
export const usePhone = () =>
  useSyncExternalStore(
    onPhone,
    () => window.matchMedia(PHONE).matches,
    () => false,
  );

/** What takes text, so a phone raises its keyboard for it */
const TEXT = "textarea, input:not([type=checkbox], [type=radio], [type=date], [type=time])";

/** A tap on a button takes the focus from the field before the click lands.
 *  Nothing may move under the finger until it has. Chosen, not derived */
const SETTLE_MS = 300;

/** A field taken off the page while focused, as on signing in, says nothing:
 *  the browser raises no event, so it is looked for this often. Chosen */
const CHECK_MS = 500;

/** The layer `Floating` draws in: what floats keeps itself in view */
export const FLOATING = "data-floating";

/** Whether a text field the page must make room for has the focus. A field in
 *  a floating layer does not count: opening one moves nothing under it, and it
 *  places itself in the room the keyboard leaves */
export function useTyping() {
  const [typing, setTyping] = useState(false);
  useEffect(() => {
    const onField = () => {
      const at = document.activeElement;
      return (at?.matches(TEXT) ?? false) && !at?.closest(`[${FLOATING}]`);
    };
    let timer: number | undefined;
    const changed = () => {
      window.clearTimeout(timer);
      if (onField()) setTyping(true);
      else timer = window.setTimeout(() => setTyping(onField()), SETTLE_MS);
    };
    const check = window.setInterval(() => {
      if (!onField()) setTyping(false);
    }, CHECK_MS);
    document.addEventListener("focusin", changed);
    document.addEventListener("focusout", changed);
    return () => {
      window.clearTimeout(timer);
      window.clearInterval(check);
      document.removeEventListener("focusin", changed);
      document.removeEventListener("focusout", changed);
    };
  }, []);
  return typing;
}

type Shown = { top: number; height: number };

/** The part of the page an on-screen keyboard leaves in view, px: Safari lays
 *  the keyboard over the page without resizing it. Null where unknown */
export function useShownPart(): Shown | null {
  const [shown, setShown] = useState<Shown | null>(null);
  useEffect(() => {
    const view = window.visualViewport;
    if (!view) return;
    const read = () => setShown({ top: view.offsetTop, height: view.height });
    read();
    view.addEventListener("resize", read);
    view.addEventListener("scroll", read);
    return () => {
      view.removeEventListener("resize", read);
      view.removeEventListener("scroll", read);
    };
  }, []);
  return shown;
}
