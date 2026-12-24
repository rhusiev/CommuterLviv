import { allEnd } from "./eta";
import { metres } from "./geo";
import { readJson, writeJson } from "./storage";
import type { Arrival, Catalog, Route, RouteSet, RouteShape } from "./types";

/** One way a line runs, by the stops it calls at in order */
export type Direction = { dir: number; stops: number[] };

/** One stop of a line: this route's next arrival there, and the vehicles whose
 * soonest stop on the line it is */
/** `ends`: every row here ends its trip, so the line ends at this stop */
export type LineRow = { stop: number; next: Arrival | null; vehs: number[]; ends: boolean };

/** Each way the route runs, once: of several shapes one way, the one calling
 * at the most stops, since the others are short workings of it */
export function directions(shape: RouteShape | undefined): Direction[] {
  const best = new Map<number, number[]>();
  for (const line of shape?.lines ?? []) {
    const stops = line.stops ?? [];
    if (stops.length > (best.get(line.dir)?.length ?? 0)) best.set(line.dir, stops);
  }
  return [...best].sort(([a], [b]) => a - b).map(([dir, stops]) => ({ dir, stops }));
}

/** The stops of one direction, each with what `route` has due to leave there:
 * a row that ends its vehicle's trip is not one. A vehicle is shown at the stop it reaches soonest, which is the one it is heading for;
 * one still finishing its previous trip (`planned`) is not on the line yet. */
export function lineRows(
  stops: number[],
  arrivals: Record<string, Arrival[]>,
  route: number,
): LineRow[] {
  const rows = stops.map((stop) => {
    const here = (arrivals[String(stop)] ?? []).filter((a) => a.route === route);
    return { stop, here, next: here.find((a) => !a.ends) ?? null, vehs: [] as number[] };
  });
  const soonest = new Map<number, { t: number; row: number }>();
  rows.forEach(({ here }, row) => {
    for (const a of here) {
      if (a.planned) continue;
      const held = soonest.get(a.veh);
      if (!held || a.t < held.t) soonest.set(a.veh, { t: a.t, row });
    }
  });
  for (const [veh, { row }] of soonest) rows[row]!.vehs.push(veh);
  return rows.map(({ stop, here, next, vehs }) => ({ stop, next, vehs, ends: allEnd(here) }));
}

/** Routes calling at any stop within `radius` metres of `at` */
export function routesNear(cat: Catalog, at: { lat: number; lon: number }, radius: number) {
  const out = new Set<number>();
  for (const s of cat.stops) {
    if (metres(at, s) <= radius) for (const r of s.routes) out.add(r);
  }
  return out;
}

/** How many lines opened lately the Lines tab offers again */
export const RECENT_LINES = 5;

const RECENT_KEY = "commuterlviv.recentLines";

/** `id` first, then the rest as they were, `RECENT_LINES` at most */
export function opened(recent: string[], id: string): string[] {
  return [id, ...recent.filter((r) => r !== id)].slice(0, RECENT_LINES);
}

/** Whether the Lines filters keep route `i`: watched-only, near, and the
 * typed filter on its number or name. The grid and the lines opened lately
 * are narrowed by this alike, so a recent line the filters leave out is
 * not offered either. */
/** Cyrillic letters that read as Latin ones, folded to the Latin letter: a
 * rider typing the number they were given, on either keyboard layout,
 * finds the line either way */
const LOOKALIKES: Record<string, string> = {
  а: "a",
  в: "b",
  с: "c",
  е: "e",
  н: "h",
  к: "k",
  м: "m",
  о: "o",
  р: "p",
  т: "t",
  х: "x",
  і: "i",
};

export function foldLookalikes(s: string): string {
  return s
    .toLowerCase()
    .replace(/[авсенкмортихі]/g, (c) => LOOKALIKES[c] ?? c);
}

export function routeKept(
  r: Route,
  i: number,
  picked: Set<string>,
  onlyWatched: boolean,
  near: Set<number> | null,
  query: string,
): boolean {
  const q = foldLookalikes(query.trim());
  return (
    (!onlyWatched || picked.has(r.id)) &&
    (!near || near.has(i)) &&
    (!q || foldLookalikes(r.short).includes(q) || foldLookalikes(r.long).includes(q))
  );
}

/** The routes of `recent` (ids, latest first) the filters keep, as indexes */
export function recentRoutes(
  cat: Catalog,
  recent: string[],
  picked: Set<string>,
  onlyWatched: boolean,
  near: Set<number> | null,
  query: string,
): number[] {
  return recent.flatMap((id) => {
    const i = cat.routes.findIndex((r) => r.id === id);
    return i >= 0 && routeKept(cat.routes[i]!, i, picked, onlyWatched, near, query) ? [i] : [];
  });
}

/** Route ids, latest first; on this device only */
export function loadRecent(): string[] {
  const held = readJson<unknown>(RECENT_KEY);
  return Array.isArray(held) ? held.filter((r): r is string => typeof r === "string") : [];
}

export const saveRecent = (recent: string[]) => writeJson(RECENT_KEY, recent);

const WATCHED_KEY = "commuterlviv.watched";

/** The route ids the map watched when last left, on this device only; null
 *  before anything was kept */
export function loadWatched(): string[] | null {
  const held = readJson<unknown>(WATCHED_KEY);
  return Array.isArray(held) ? held.filter((r): r is string => typeof r === "string") : null;
}

export const saveWatched = (ids: string[]) => writeJson(WATCHED_KEY, ids);

/** Around now means within this of it, either way. Chosen, not derived */
export const HOW_OFTEN_AROUND_S = 30 * 60;

/** A line's day at one stop: its first and last departure and, around `now`,
 * the typical gap between them in seconds - null outside its hours or where
 * it leaves too seldom to say */
export type Hours = { first: number; last: number; every: number | null };

/** `dep` is the day's departures from the stop, soonest first */
export function lineHours(dep: number[], now: number): Hours | null {
  if (dep.length === 0) return null;
  const near = dep.filter((t) => Math.abs(t - now) <= HOW_OFTEN_AROUND_S);
  const gaps = near.slice(1).map((t, i) => t - near[i]!).sort((a, b) => a - b);
  const every = gaps.length > 0 ? gaps[Math.floor(gaps.length / 2)]! : null;
  return { first: dep[0]!, last: dep.at(-1)!, every };
}

/** Whether the last departure falls on the calendar day after the first, as
 * a night bus past midnight: its clock alone would read as before the first */
export function lastNextDay(h: Hours): boolean {
  const first = new Date(h.first * 1000);
  const last = new Date(h.last * 1000);
  return last.toDateString() !== first.toDateString();
}

/** A stop's name without the code the catalog appends, as "Опера (482)" */
export const withoutCode = (name: string) => name.replace(/\s*\(\d+\)$/, "");

/** The set the Lines toolbar names, and whether what is watched has been
 * edited since. Lines watched that are exactly a set's are that set, the
 * active one first, so re-watching a set's lines by hand shows its name; else
 * the active set, edited; else none */
export function shownSet(
  sets: RouteSet[],
  active: string | null,
  picked: ReadonlySet<string>,
): { set: RouteSet | undefined; edited: boolean } {
  const same = (s: RouteSet) => s.routes.length === picked.size && s.routes.every((id) => picked.has(id));
  const current = sets.find((s) => s.id === active);
  if (picked.size > 0) {
    const match = current && same(current) ? current : sets.find(same);
    if (match) return { set: match, edited: false };
  }
  return { set: current, edited: current !== undefined };
}
