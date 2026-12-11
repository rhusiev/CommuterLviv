/** The plan as the app's types read it. A TypeScript port of `Planner.wire` /
 * `_leg` / `_ride` / `_sent` in `commuterlviv/live/journeys.py`, scheduled
 * only: no live predictions, so `veh` is always null, `live` always false and
 * `confidence` always `schedule`.
 *
 * Two things the server draws from its network are answered from the bundle
 * instead: `pts` is always empty (where a leg goes is a rendering concern,
 * and the app draws from the same walk graph separately), and a ride's
 * `stops` are read off the first of its route's day patterns that calls at
 * the boarding stop and later at the alighting one - the same first-covering
 * rule as the server's `_stretch`, without its shapes.
 */

import { backupWalk, journeyArr, journeyBackup, journeyConfidence, journeyDep, journeyRides } from "./journey";
import type { Backup, Journey, Leg } from "./journey";
import type { Pattern } from "./timetable";
import type { Backup as WireBackup, Journey as WireJourney, Leg as WireLeg } from "../types";

/** The leg a hurried journey hurries to: the ride after its first walk */
export const HURRIED = 1;

export interface WireContext {
  /** Timetable stop index -> catalog stop index, -1 for the door */
  stopOf: (timetable: number) => number;
  /** Feed route id -> catalog route index */
  routeOf: (route: string) => number;
  /** Whether the catalog carries the feed route at all */
  knownRoute: (route: string) => boolean;
  /** The day's patterns by feed route id, in bundle order */
  patternsByRoute: Map<string, Pattern[]>;
  /** Feed stop id by timetable index */
  stopIds: string[];
  /** Feed stop id -> catalog stop index */
  catStopOf: (feedId: string) => number;
}

/** A ride's catalog stops between boarding and alighting, in order, off the
 * first of its route's patterns covering the stretch; empty to the very next
 * stop. The pattern always covers a scheduled ride. */
function stopsBetween(ctx: WireContext, leg: Leg): number[] {
  const from = ctx.stopIds[leg.a];
  const to = ctx.stopIds[leg.b];
  for (const pat of ctx.patternsByRoute.get(leg.route!) ?? []) {
    const ids = Array.from(pat.stops, (s) => ctx.stopIds[s]!);
    const i = ids.indexOf(from!);
    if (i < 0) continue;
    const j = ids.indexOf(to!, i + 1);
    if (j < 0) continue;
    return ids.slice(i + 1, j).map((s) => ctx.catStopOf(s));
  }
  return [];
}

/** The backups the wire carries: those on routes the catalog has */
function sent(backups: Backup[], ctx: WireContext): Backup[] {
  return backups.filter((b) => b.rides.every((r) => ctx.knownRoute(r.route!)));
}

function rideWire(r: Leg, planned: boolean, ctx: WireContext): WireBackup["rides"][number] {
  return {
    route: ctx.routeOf(r.route!),
    dep: Math.trunc(r.dep),
    arr: Math.trunc(r.arr),
    a: ctx.stopOf(r.a),
    b: ctx.stopOf(r.b),
    live: false,
    planned,
  };
}

function legWire(leg: Leg, backups: Backup[], ctx: WireContext): WireLeg {
  const out: WireLeg = {
    kind: leg.kind,
    dep: Math.trunc(leg.dep),
    arr: Math.trunc(leg.arr),
    a: ctx.stopOf(leg.a),
    b: ctx.stopOf(leg.b),
    pts: [],
  };
  if (leg.kind === "ride") {
    out.route = ctx.routeOf(leg.route!);
    out.veh = null;
    out.live = false;
    out.confidence = "schedule";
    out.stops = stopsBetween(ctx, leg);
    out.backups = sent(backups, ctx).map((b) => ({
      rides: b.rides.map((r, k) => rideWire(r, b.planned[k]! >= 0, ctx)),
      arr: Math.trunc(b.arr),
      walk: Math.trunc(backupWalk(b)),
      option: b.option,
    }));
  }
  return out;
}

/** `j` as sent */
export function wireJourney(j: Journey, ctx: WireContext): WireJourney {
  const legs = j.legs;
  const shown = j.hurry ? [{ ...legs[0]!, arr: Math.min(legs[0]!.arr, legs[HURRIED]!.dep) }, ...legs.slice(1)] : legs;
  const out: WireJourney = {
    dep: Math.trunc(journeyDep(j)),
    arr: Math.trunc(journeyArr(j)),
    rides: journeyRides(j),
    live: false,
    confidence: journeyConfidence(j),
    backup: journeyBackup(j),
    legs: shown.map((leg, i) => legWire(leg, j.backups[i] ?? [], ctx)),
  };
  if (j.hurry) out.hurry = true;
  return out;
}
