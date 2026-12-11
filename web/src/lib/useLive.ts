import { useEffect, useState, useSyncExternalStore } from "react";
import { api, EPOCH_MS } from "./api";
import { Live } from "./live";
import { searchMode } from "./mode";
import { decodeSnapshot } from "./snapshot";

/** Set across the reload a new catalog forces, so the page can say why */
const RENEWED = "commuterlviv.renewed";

/** Whether this page was reloaded onto a new catalog; true once */
export function takeRenewed() {
  const was = sessionStorage.getItem(RENEWED) !== null;
  sessionStorage.removeItem(RENEWED);
  return was;
}

/** One socket for the life of the page. The snapshot changes on connection and
 * arrivals, never on a position frame. A new catalog reloads the page, which
 * keeps what it shows in its URL by id. */
export function useLive() {
  // State, not a memo: React may drop a memo's value, and a new Live starts over
  // without its socket or vehicles
  const [live] = useState(
    () =>
      new Live(() => {
        sessionStorage.setItem(RENEWED, "");
        location.reload();
      }),
  );

  useEffect(() => {
    // Private mode opens no socket - the watch would name the lines followed -
    // and polls the anonymous snapshot instead
    if (searchMode() === "private") {
      let tag: string | undefined;
      let stopped = false;
      let busy = false;
      const poll = async () => {
        if (busy) return;
        busy = true;
        try {
          const res = await api.liveSnapshot(tag);
          if (stopped) return;
          // A 304 answers null: the epoch did not turn, keep the current data
          if (res !== null) {
            if (res.tag) tag = res.tag;
            live.applySnapshot(decodeSnapshot(res.bytes));
          }
        } catch {
          // Keep the last snapshot; the next round tries again
          if (!stopped) live.markOffline();
        } finally {
          busy = false;
        }
      };
      void poll();
      const timer = setInterval(() => void poll(), EPOCH_MS);
      const onVisible = () => {
        if (document.visibilityState === "visible") void poll();
      };
      document.addEventListener("visibilitychange", onVisible);
      return () => {
        stopped = true;
        clearInterval(timer);
        document.removeEventListener("visibilitychange", onVisible);
        live.close();
      };
    }
    live.open();
    return () => live.close();
  }, [live]);

  const snapshot = useSyncExternalStore(live.subscribe, live.getSnapshot);
  return { live, ...snapshot };
}
