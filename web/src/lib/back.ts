import { useEffect, useEffectEvent } from "react";

/** Back closes the topmost sheet or card, as it does in the app, rather than
 *  leaving the site. Each layer open holds one history entry, marked with its
 *  depth in `history.state.layer`; the open layers are `stack`, bottom first.
 *
 *  - A layer opening pushes an entry, unless the entry at its depth stands
 *    already (React's development remount, or a layer replaced by another)
 *  - Back pops an entry: the layers above the depth now current close,
 *    topmost first
 *  - A layer closed by its own control drops its entry with `history.back()`,
 *    so a later Back does not land on an entry with nothing to close
 *
 *  Only depths are compared, never which layer pushed which entry: a lower
 *  layer closing first leaves the right number of entries all the same.
 *  `writeUrl` keeps the state when it replaces the address */
type Layer = { close: () => void };

const stack: Layer[] = [];

const depth = () => ((history.state as { layer?: number } | null)?.layer ?? 0);

/** A `back()` asked for and not yet landed: `history.state` keeps the old
 *  depth until its popstate, so two layers closing in one render would each
 *  ask for one, and the popstate for another, stepping off the site */
let going = false;

/** Drops entries no open layer holds; one step at a time, as each `back()`
 *  lands later, in its own popstate */
const sync = () => {
  if (going || depth() <= stack.length) return;
  going = true;
  history.back();
};

/** The address the app last wrote. Each entry keeps the address it had when
 *  pushed, so a pop would bring back an old tab or stop: the app's own
 *  address is put back on the entry popped to */
let address: string | null = null;

/** Called by `writeUrl` with each address it writes */
export const noteAddress = (url: string) => {
  address = url;
};

const popped = () => {
  going = false;
  if (address !== null && address !== location.pathname + location.search)
    history.replaceState(history.state, "", address);
  while (stack.length > depth()) stack.pop()!.close();
  sync();
};

let started = false;

function start() {
  if (started) return;
  started = true;
  // A reload keeps the entry a layer held, with no layer open on it now
  if (depth() > 0) history.replaceState({ ...(history.state as object), layer: 0 }, "");
  window.addEventListener("popstate", popped);
}

/** While `open`, Back calls `close` instead of leaving the page */
export function useBackCloses(open: boolean, close: () => void) {
  const onBack = useEffectEvent(close);
  useEffect(() => {
    // Listening from the first render, not the first layer: a Back before
    // then still puts the app's address back, and a reload's leftover
    // entries are known
    start();
    if (!open) return;
    const layer: Layer = { close: () => onBack() };
    stack.push(layer);
    if (depth() < stack.length) history.pushState({ ...(history.state as object), layer: stack.length }, "");
    return () => {
      const at = stack.indexOf(layer);
      if (at < 0) return;
      stack.splice(at, 1);
      // Later, so a layer opened in the same render takes the entry over
      window.setTimeout(sync, 0);
    };
  }, [open]);
}
