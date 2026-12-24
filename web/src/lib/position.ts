/** One watch on the device's position for the whole page. A browser already
 * watching may not answer a second watch, or a single ask, until the position
 * moves - so a device standing still would never be found by the second one.
 * Whoever comes later is handed the last fix instead. */

/** Why no fix came: the browser was refused it, or it did not come in time */
export type NoFix = "refused" | "none";

type Watcher = { fix: PositionCallback; fail: PositionErrorCallback };

// Each fix a fresh one: the follower tells boarding from how fast they move
const OPTIONS: PositionOptions = { enableHighAccuracy: true, maximumAge: 0 };

/** A held fix older than this is not where the device now is, so a watcher
 * joining a watch in progress is not handed it as a current position; the
 * next fix reaches it instead. The phone halves hold fixes to the same bound */
const STALE_MS = 60_000;

const watchers = new Set<Watcher>();
let watch: number | null = null;
let last: GeolocationPosition | null = null;

function start() {
  watch = navigator.geolocation.watchPosition(
    (pos) => {
      // Out of order, as after a resumed watch: the watcher keeps the newer
      if (last !== null && pos.timestamp <= last.timestamp) return;
      last = pos;
      for (const w of [...watchers]) w.fix(pos);
    },
    (err) => {
      // A refused watch says nothing more, so the next watcher asks again
      if (err.code === err.PERMISSION_DENIED) stop();
      for (const w of [...watchers]) w.fail(err);
    },
    OPTIONS,
  );
}

function stop() {
  if (watch !== null) navigator.geolocation.clearWatch(watch);
  watch = null;
  last = null;
}

/** Calls `fix` with each fix, the last one first if there is one already, and
 * `fail` with each error, until the function it returns is called */
export function watchHere(fix: PositionCallback, fail: PositionErrorCallback): () => void {
  const watcher = { fix, fail };
  watchers.add(watcher);
  if (watch === null) {
    start();
  } else if (last !== null && Date.now() - last.timestamp <= STALE_MS) {
    const held = last;
    queueMicrotask(() => {
      if (watchers.has(watcher)) fix(held);
    });
  }
  return () => {
    watchers.delete(watcher);
    if (watchers.size === 0) stop();
  };
}

/** How long a one-off fix is waited for before giving up */
const FIX_TIMEOUT_MS = 10_000;

/** What a one-off fix asks the browser for */
export const ONE_FIX = { enableHighAccuracy: true, timeout: FIX_TIMEOUT_MS };

/** One fix: the last one, while the position is watched, else the browser is
 * asked with `options`. Rejects with a `NoFix` */
export function hereOnce(options: PositionOptions & { timeout: number }): Promise<GeolocationPosition> {
  return new Promise((ok, fail) => {
    const no = (err: GeolocationPositionError) =>
      fail((err.code === err.PERMISSION_DENIED ? "refused" : "none") satisfies NoFix);
    if (watch === null) {
      navigator.geolocation.getCurrentPosition(ok, no, options);
      return;
    }
    const timer = setTimeout(() => {
      leave();
      fail("none" satisfies NoFix);
    }, options.timeout);
    const leave = watchHere(
      (pos) => {
        clearTimeout(timer);
        leave();
        ok(pos);
      },
      (err) => {
        if (err.code !== err.PERMISSION_DENIED) return;
        clearTimeout(timer);
        leave();
        no(err);
      },
    );
  });
}

/** How old a fix the browser holds may be to open the map around: chosen, not
 * derived. A rider seldom crosses more than a district in that time, so the
 * map still opens on the streets they are in or next to. The app holds its
 * opening fix to the same bound (`openingFixAge`) */
export const OPENING_FIX_AGE_MS = 10 * 60_000;
/** How long the opening map waits on that fix before it stays where it is */
const OPENING_FIX_TIMEOUT_MS = 3_000;

/** Where the device already is, for the opening map, only where location is
 * already granted: never a permission prompt. Null when it is not granted, the
 * browser cannot say, or no fix comes in time */
export async function knownHere(): Promise<{ lat: number; lon: number } | null> {
  try {
    const grant = await navigator.permissions?.query({ name: "geolocation" });
    if (grant?.state !== "granted") return null;
    const pos = await hereOnce({
      enableHighAccuracy: false,
      maximumAge: OPENING_FIX_AGE_MS,
      timeout: OPENING_FIX_TIMEOUT_MS,
    });
    return { lat: pos.coords.latitude, lon: pos.coords.longitude };
  } catch {
    // Refused, timed out, or a browser without the permissions API: the
    // opening map stays where it opened
    return null;
  }
}
