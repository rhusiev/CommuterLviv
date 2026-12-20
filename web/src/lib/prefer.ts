import { loadFlag, saveFlag } from "./theme";
import type { Backup, Journey } from "./types";

export const PREFERS = ["fastest", "walk", "changes", "reliable"] as const;
export type Prefer = (typeof PREFERS)[number];

const key = "commuterlviv.prefer";

export function heldPrefer(): Prefer {
  const held = localStorage.getItem(key);
  return PREFERS.find((p) => p === held) ?? "fastest";
}

export function holdPrefer(p: Prefer) {
  localStorage.setItem(key, p);
}

const closeKey = "commuterlviv.close";

const timetableKey = "commuterlviv.timetable";

/** Whether rides may rest on the timetable alone. On unless turned off */
export function heldTimetable(): boolean {
  try {
    return localStorage.getItem(timetableKey) !== "0";
  } catch {
    return true;
  }
}

export function holdTimetable(on: boolean) {
  try {
    localStorage.setItem(timetableKey, on ? "1" : "0");
  } catch {
    // the choice simply will not survive a reload
  }
}

const leaveAtKey = "commuterlviv.leaveAt";

/** The leave time held over a reload, unix seconds, or null for now. One
 * already past is cleared and reads as null: the service rejects a stale
 * leave time, and the rider would otherwise search into that error */
export function heldLeaveAt(): number | null {
  try {
    const kept = Number(localStorage.getItem(leaveAtKey));
    if (!(Number.isFinite(kept) && kept > 0)) return null;
    if (kept * 1000 > Date.now()) return kept;
    localStorage.removeItem(leaveAtKey);
    return null;
  } catch {
    return null;
  }
}

export function holdLeaveAt(at: number | null) {
  try {
    if (at === null) localStorage.removeItem(leaveAtKey);
    else localStorage.setItem(leaveAtKey, String(at));
  } catch {
    // the time simply will not survive a reload
  }
}

/** Whether a search also offers ways another beats only narrowly */
export const heldClose = () => loadFlag(closeKey);
export const holdClose = (on: boolean) => saveFlag(closeKey, on);

/** The vehicle types a search can leave out, as the service names them */
export const MODES = ["bus", "tram", "trolleybus"] as const;
export type Mode = (typeof MODES)[number];

const avoidKey = "commuterlviv.avoid";

export function heldAvoid(): Mode[] {
  const held = (localStorage.getItem(avoidKey) ?? "").split(",");
  const avoid = MODES.filter((m) => held.includes(m));
  // Never all of them: the service would refuse the search
  return avoid.length < MODES.length ? avoid : [];
}

export function holdAvoid(avoid: Mode[]) {
  localStorage.setItem(avoidKey, avoid.join(","));
}

const walking = (j: Journey) =>
  j.legs.reduce((s, l) => s + (l.kind === "walk" ? l.arr - l.dep : 0), 0);

/** When the journey is over, a minute on foot counting as two: what a tie on
 * changes or backups is settled by, so a ride from the door beats a slightly
 * earlier one behind a long walk */
const effort = (j: Journey) => j.arr + walking(j);

/** The whole walk has no changes and no backup to speak of, so it goes last
 * wherever those are what is asked for */
const rideOr = (j: Journey, v: number) => (j.rides === 0 ? Infinity : v);

const SCORE: Record<Prefer, (j: Journey) => number[]> = {
  fastest: (j) => [j.arr, j.rides, walking(j)],
  walk: (j) => [walking(j), j.arr, j.rides],
  changes: (j) => [rideOr(j, j.rides), effort(j)],
  reliable: (j) => [rideOr(j, -j.backup), effort(j), j.rides],
};

/** Lowest score first, a tie settled by the next number */
const order = <T>(items: T[], score: (x: T) => number[]): T[] =>
  items
    .map((x) => [score(x), x] as const)
    .sort(([a], [b]) => {
      for (const [n, x] of a.entries()) {
        const y = b[n]!;
        if (x !== y) return x - y;
      }
      return 0;
    })
    .map(([, x]) => x);

export const ranked = (options: Journey[], p: Prefer) => order(options, SCORE[p]);

/** What helps nothing if a planned vehicle does not come: its rides on them */
const planned = (b: Backup) => b.rides.filter((r) => r.planned).length;

const BACKUP_SCORE: Record<Prefer, (b: Backup) => number[]> = {
  fastest: (b) => [b.arr, b.rides.length, b.walk],
  walk: (b) => [b.walk, b.arr, b.rides.length],
  changes: (b) => [b.rides.length, b.arr + b.walk],
  reliable: (b) => [planned(b), b.rides.filter((r) => !r.live).length, b.arr + b.walk],
};

/** The `n` backups worth showing first, soonest first as sent: the best by
 *  what is preferred, then the best by each other preference, so one is
 *  there should what is preferred be the thing that fails, then the next
 *  best by what is preferred */
export function shortlist(backups: Backup[], p: Prefer, n = 4): Backup[] {
  const picks = new Set<Backup>();
  for (const q of [p, ...PREFERS.filter((q) => q !== p)]) {
    const best = order(backups, BACKUP_SCORE[q])[0];
    if (best && picks.size < n) picks.add(best);
  }
  for (const b of order(backups, BACKUP_SCORE[p])) {
    if (picks.size >= n) break;
    picks.add(b);
  }
  return backups.filter((b) => picks.has(b));
}
