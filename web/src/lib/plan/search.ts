/** A search from a point to the door. A TypeScript port of
 * `commuterlviv/plan/search.py`, scheduled only: every ride is timetabled,
 * nothing is tracked, quiet or aboard, and there is no catalog of live
 * arrivals. Aboard and live planning stay on the server in this release.
 */

import { corridor, connections } from "./hops";
import { makeJourney, walkLeg, type Journey } from "./journey";
import { listed, rank } from "./ranking";
import { BACKUP_WINDOW, HURRY_WALK_M, Profile, quickest } from "./scan";
import { TRANSFER_CAP, atStops, type Transfers } from "./transfers";
import type { DayTimetable } from "./timetable";
import { metres, SPEED, type Spot, type Walk } from "./walk";

export const ROUNDS = 3;
export const KEEP = 8;

/** Each walk also capped to this many seconds, in slots of the scan of their
 * own. Both caps here are at walking `SPEED`; a search paced slower or faster
 * keeps the distances and scales the seconds. */
export const WALK_CAPS = [600.0, 300.0];

export const LONGEST_WALK = 4 * 3600.0;
/** The first bound on walking the whole way is the straight line's time times
 * DETOUR, but never under FIRST_WALK */
export const DETOUR = 1.3;
export const FIRST_WALK = 300.0;

/** Usual walking pace in km/h: what the footpaths are timed at */
export const USUAL_KMH = SPEED * 3.6;

/** The share of the walk's time at `speedKmh` it takes at `hurryKmh` */
export function hurryShare(speedKmh: number, hurryKmh: number | null): number {
  if (hurryKmh === null) return 1.0;
  return Math.min(speedKmh / hurryKmh, 1.0);
}

export interface SearchOpts {
  /** Share of the walk's time the walk to the first stop takes hurrying */
  hurry: number;
  avoid?: ReadonlySet<string>;
  close?: boolean;
  /** The earliest departure to ride, unix seconds: with the timetable off,
   * when vehicles stop being tracked, and Infinity for a journey leaving now */
  timetableFrom?: number;
}

/** Ranked scheduled journeys from `origin` to `dest` (both lat/lon) leaving
 * at `now`, on the service day starting at `midnight`. `walk` and `transfers`
 * come paced to the traveller; `hurry` is the share of that walk's time the
 * walk to the first stop takes hurrying. Nothing of a vehicle type in `avoid`
 * is ridden, and no ride leaves before `timetableFrom`: every one here rests
 * on the timetable alone. */
export function journeys(
  tt: DayTimetable,
  midnight: number,
  walk: Walk,
  transfers: Transfers,
  origin: [number, number],
  dest: [number, number],
  now: number,
  routeType: (route: string) => string | undefined,
  opts: SearchOpts,
): Journey[] {
  const { hurry, avoid = new Set(), close = false, timetableFrom = -Infinity } = opts;
  const { walked, seen, here } = walkThrough(walk, origin, dest);
  if (timetableFrom === Infinity) return onlyWalking(walked, now);
  const limit = walked ?? TRANSFER_CAP * walk.pace;
  const access = atStops(seen, transfers.stands, limit, here);
  const there = walk.attach(dest[0], dest[1]);
  const egress = atStops(walk.reach(there ? there.ends() : [], limit), transfers.stands, limit, there);
  if (access.size === 0 || egress.size === 0) return onlyWalking(walked, now);

  const paced = WALK_CAPS.map((c) => c * walk.pace);
  const caps = [limit, ...paced.filter((c) => c < limit)];
  // The latest arrival that counts: a backup leaves at most BACKUP_WINDOW
  // after a ride the whole walk bounds, and rides no slower than that walk.
  const hi = now + BACKUP_WINDOW + (walked !== null ? 2 * walked : LONGEST_WALK);
  const soonest = quickest(access, hurry);
  const starts: [number, number][] = [...soonest.entries()].map(([u, t]) => [u, now + t]);
  const hops = connections(tt, midnight, now, hi, routeType, avoid, timetableFrom);
  const cut = corridor(hops, transfers, egress, caps[0]!, starts, hi);
  const scan = new Profile(cut, cut.trips, transfers, egress, caps, ROUNDS, now);
  const found = scan.options(access, now);
  const more = scan.near(access, now, found);
  // A hurry option may ask for a dash, not a run: HURRY_WALK_M is in metres,
  // the walk's own seconds are paced.
  const extra = scan.hurrying(access, hurry, now, found, (HURRY_WALK_M / SPEED) * walk.pace, walked ?? Infinity);
  const further = close ? scan.close(access, now, [...found, ...more, ...extra]) : [];
  // in this order: `rank` breaks ties by it
  const backed = scan.backed([
    ...found,
    ...scan.reboarded(access, now, more),
    ...extra,
    ...scan.reboarded(access, now, further),
  ]);
  const ranked = rank([...backed, ...onlyWalking(walked, now)], KEEP, walked, close);
  return listed(ranked);
}

/** Seconds to walk the whole way, or null if the ends are not connected on
 * foot within `ceiling`. Also the walk from `origin` to every node, and where
 * `origin` steps onto the footpaths. */
function walkThrough(
  walk: Walk,
  origin: [number, number],
  dest: [number, number],
  ceiling = LONGEST_WALK,
): { walked: number | null; seen: Float64Array; here: Spot | null } {
  const start = walk.attach(origin[0], origin[1]);
  const goal = walk.attach(dest[0], dest[1]);
  if (!start || !goal) {
    // An end off the footpath graph (nothing within attach reach - a GPS
    // fix past the last mapped path, say): the only way on foot is the
    // straight line there, which the drawn walk already is when no graph
    // joins the ends. Offer just that, bounded as a walk through is,
    // rather than no journey at all for a point a road's width away.
    const straight = walk.flat(metres(origin[0], origin[1], dest[0], dest[1]));
    return { walked: straight <= ceiling ? straight : null, seen: walk.reach([], 0), here: start };
  }
  const ends = goal.ends();
  const direct = start && goal ? start.along(goal) : Infinity;
  let limit = Math.max(walk.flat(metres(origin[0], origin[1], dest[0], dest[1])) * DETOUR, FIRST_WALK);
  for (;;) {
    const seen = walk.reach(start ? start.ends() : [], limit);
    let walked = direct;
    for (const [i, t] of ends) {
      const cand = seen[i]! + t;
      if (cand < walked) walked = cand;
    }
    // A plain float: as a wider type this cap makes the scan half again slower.
    if (!(walked > limit)) return { walked: walked === Infinity ? null : walked, seen, here: start };
    if (limit >= ceiling) return { walked: null, seen, here: start };
    limit = Math.min(limit * 2, ceiling);
  }
}

function onlyWalking(walked: number | null, now: number): Journey[] {
  if (walked === null) return [];
  return [makeJourney([walkLeg(now, now + walked, -1, -1)])];
}
