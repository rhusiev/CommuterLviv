/** The hops a scan reads: every trip cut into stop-to-stop connections, and
 * the corridor of them a journey could ride. A TypeScript port of
 * `commuterlviv/plan/hops.py`, scheduled only: no live trips, `trust` always
 * empty, `avoid` by vehicle type from the caller's catalog.
 */

import type { DayTimetable } from "./timetable";
import type { Transfers } from "./transfers";

/** Every hop between consecutive stops leaving at `now` or later and arriving
 * by `hi`, latest first: (from, to, departure, arrival, trip) parallel
 * columns, with each trip's feed route id. Typed arrays where it matters. */
export interface Hops {
  depS: Int32Array;
  arrS: Int32Array;
  depT: Float64Array;
  arrT: Float64Array;
  tripOf: Int32Array;
  trips: string[];
}

const emptyHops = (): Hops => ({
  depS: new Int32Array(0),
  arrS: new Int32Array(0),
  depT: new Float64Array(0),
  arrT: new Float64Array(0),
  tripOf: new Int32Array(0),
  trips: [],
});

const isAvoided = (routeType: (route: string) => string | undefined, avoid: ReadonlySet<string>) => {
  return (route: string): boolean => {
    const t = routeType(route);
    return t !== undefined && avoid.has(t);
  };
};

/** Scheduled connections leaving at `now` or later and arriving by `hi`,
 * latest first, none leaving before `timetableFrom`. Ties keep a trip's later
 * hop first, which a hop of no running time needs. */
export function connections(
  tt: DayTimetable,
  midnight: number,
  now: number,
  hi: number,
  routeType: (route: string) => string | undefined,
  avoid: ReadonlySet<string> = new Set(),
  timetableFrom = -Infinity,
): Hops {
  const soonest = Math.max(now, timetableFrom);
  const avoided = isAvoided(routeType, avoid);
  const depS: number[] = [];
  const arrS: number[] = [];
  const depT: number[] = [];
  const arrT: number[] = [];
  const tripOf: number[] = [];
  const trips: string[] = [];
  for (const pat of tt.patterns) {
    if (avoided(pat.route)) continue;
    for (let r = 0; r < pat.times.length; r++) {
      const row = pat.times[r]!;
      if (row[0]! + midnight > hi || row[row.length - 1]! + midnight < soonest) continue;
      const trip = trips.length;
      trips.push(pat.route);
      for (let c = 0; c < pat.stops.length - 1; c++) {
        depS.push(pat.stops[c]!);
        arrS.push(pat.stops[c + 1]!);
        depT.push(row[c]! + midnight);
        arrT.push(row[c + 1]! + midnight);
        tripOf.push(trip);
      }
    }
  }
  if (depS.length === 0) return emptyHops();
  const keep: number[] = [];
  for (let c = 0; c < depS.length; c++) {
    if (depT[c]! >= soonest && arrT[c]! <= hi) keep.push(c);
  }
  // Latest first; ties keep a trip's later hop first.
  keep.sort((a, b) => (depT[a] === depT[b] ? b - a : depT[b]! - depT[a]!));
  return {
    depS: Int32Array.from(keep.map((c) => depS[c]!)),
    arrS: Int32Array.from(keep.map((c) => arrS[c]!)),
    depT: Float64Array.from(keep.map((c) => depT[c]!)),
    arrT: Float64Array.from(keep.map((c) => arrT[c]!)),
    tripOf: Int32Array.from(keep.map((c) => tripOf[c]!)),
    trips,
  };
}

/** The hops a journey could ride: leaving a stop no sooner than it can be
 * reached from the origin, and reaching one from which the door is still in
 * reach by `hi`. Both are bounds - any number of rides, a change taking no
 * time - so nothing a journey could ride is lost. */
export function corridor(
  hops: Hops,
  transfers: Transfers,
  egress: Map<number, number>,
  cap: number,
  starts: [number, number][],
  hi: number,
): Hops {
  const { depS, arrS, depT, arrT, tripOf, trips } = hops;
  const n = depS.length;
  const nearCache = new Map<number, [number, number][]>();
  const walked = (v: number): [number, number][] => {
    let got = nearCache.get(v);
    if (!got) {
      got = transfers.near(v, cap);
      nearCache.set(v, got);
    }
    return got;
  };

  const reach = (best: Map<number, number>, v: number, t: number, sign: 1 | -1): void => {
    const has = best.get(v) ?? -sign * Infinity;
    if (sign * (t - has) > 0) {
      best.set(v, t);
      for (const [w, x] of walked(v)) {
        const hw = best.get(w) ?? -sign * Infinity;
        if (sign * (t - sign * x - hw) > 0) best.set(w, t - sign * x);
      }
    }
  };

  const latest = new Map<number, number>();
  for (const [v, e] of egress) {
    if (e <= cap) latest.set(v, hi - e);
  }
  const useful = new Set<number>();
  for (let c = 0; c < n; c++) {
    const u = depS[c]!;
    const v = arrS[c]!;
    const d = depT[c]!;
    const a = arrT[c]!;
    const t = tripOf[c]!;
    if (useful.has(t) || a <= (latest.get(v) ?? -Infinity)) {
      useful.add(t);
      reach(latest, u, d, 1);
    }
  }
  const soonest = new Map<number, number>();
  for (const [u, d] of starts) reach(soonest, u, d, -1);
  const boarded = new Set<number>();
  for (let c = n - 1; c >= 0; c--) {
    const u = depS[c]!;
    const v = arrS[c]!;
    const d = depT[c]!;
    const a = arrT[c]!;
    const t = tripOf[c]!;
    if (boarded.has(t) || d >= (soonest.get(u) ?? Infinity)) {
      boarded.add(t);
      reach(soonest, v, a, -1);
    }
  }
  const keep: number[] = [];
  for (let c = 0; c < n; c++) {
    const u = depS[c]!;
    const v = arrS[c]!;
    if ((soonest.get(u) ?? Infinity) <= depT[c]! && arrT[c]! <= (latest.get(v) ?? -Infinity)) keep.push(c);
  }
  return {
    depS: Int32Array.from(keep.map((c) => depS[c]!)),
    arrS: Int32Array.from(keep.map((c) => arrS[c]!)),
    depT: Float64Array.from(keep.map((c) => depT[c]!)),
    arrT: Float64Array.from(keep.map((c) => arrT[c]!)),
    tripOf: Int32Array.from(keep.map((c) => tripOf[c]!)),
    trips,
  };
}
