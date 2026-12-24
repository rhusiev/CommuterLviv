import { along, GRACE_S, type Progress, type Stage } from "./follow";
import { metres } from "./geo";
import type { Arrival, Journey, Leg } from "./types";

/** One line of a journey's plan: a leg, or the wait at a stop before a ride.
 *  `leg` is the journey leg it belongs to, the ride waited for on a wait */
export type Row =
  | { kind: "walk"; leg: number; dep: number; arr: number; to: number; change: boolean }
  | { kind: "wait"; leg: number; dep: number; arr: number; at: number }
  | { kind: "ride"; leg: number; dep: number; arr: number; route?: number; a: number; b: number };

/** A shorter gap before a ride is not worth a line of its own */
export const WAIT_MIN_S = 60;

/** The seconds between leg `i` leaving and the leg before it arriving: the
 *  wait at the stop when `i` is a ride. Nothing comes before the first leg */
export function waitBefore(j: Journey, i: number): number {
  return i > 0 ? j.legs[i]!.dep - j.legs[i - 1]!.arr : 0;
}

/** One shown stretch of a journey: a walk, the wait before a ride (once it
 *  is worth listing), or a ride. A wait too short to list rides on its
 *  ride's minutes instead. */
export type Part = { leg: number; kind: "walk" | "wait" | "ride"; minutes: number };

/** The minutes shown for each part of `journey`, read off the clock times
 *  shown: a part lasts from the shown minute it starts at to the shown minute
 *  it ends at. So the parts sum to the headline `spanMins(dep, arr)`, and a
 *  ride's shown clock time is the leave time plus the parts before it. Parts
 *  rounded on their own read as a journey that cannot be added up (22 min
 *  over a 16 min wait and a 7 min ride). A part inside one clock minute
 *  shows 0, as its two clock times do */
export function partMinutes(j: Journey): Part[] {
  const minute = (s: number) => Math.floor(s / 60);
  const out: Part[] = [];
  j.legs.forEach((leg, i) => {
    if (leg.kind === "walk") {
      out.push({ leg: i, kind: "walk", minutes: minute(leg.arr) - minute(leg.dep) });
      return;
    }
    const wait = waitBefore(j, i);
    const from = i > 0 ? j.legs[i - 1]!.arr : leg.dep;
    if (wait >= WAIT_MIN_S) {
      out.push({ leg: i, kind: "wait", minutes: minute(leg.dep) - minute(from) });
      out.push({ leg: i, kind: "ride", minutes: minute(leg.arr) - minute(leg.dep) });
    } else {
      out.push({ leg: i, kind: "ride", minutes: minute(leg.arr) - minute(from) });
    }
  });
  return out;
}

/** The journey's legs in order, with a wait wherever a ride leaves a minute or
 *  more after the leg before it got there */
export function rows(j: Journey): Row[] {
  return rowsOf(j.legs, j.legs);
}

/** A walk that starts where it ends, from a stop or to the door beside it,
 *  and that the plan gives no time: a step with nothing to do, so it is not
 *  listed */
export const emptyWalk = (leg: Leg) =>
  leg.kind === "walk" && leg.arr <= leg.dep && along(leg.pts ?? []) < EMPTY_M;

/** A walk shorter than this goes nowhere: a stop's own position, rounded */
const EMPTY_M = 1;

/** `rows` of legs already carrying their times. Which walks are empty is read
 *  off the `planned` legs: a walk under way that live times end now is still
 *  the step under way */
function rowsOf(legs: Leg[], planned: Leg[]): Row[] {
  const out: Row[] = [];
  legs.forEach((leg, i) => {
    if (leg.kind === "walk") {
      if (emptyWalk(planned[i]!)) return;
      // Consecutive walks are folded before they are sent, so a walk with a
      // ride either side is the change itself
      const change = leg.b >= 0 && i > 0 && i < legs.length - 1;
      out.push({ kind: "walk", leg: i, dep: leg.dep, arr: leg.arr, to: leg.b, change });
      return;
    }
    if (i > 0 && leg.dep - legs[i - 1]!.arr >= WAIT_MIN_S)
      out.push({ kind: "wait", leg: i, dep: legs[i - 1]!.arr, arr: leg.dep, at: leg.a });
    out.push({ kind: "ride", leg: i, dep: leg.dep, arr: leg.arr, route: leg.route, a: leg.a, b: leg.b });
  });
  return out;
}

/** The row `stage` is at: its own kind on its leg, else the leg's last row -
 *  the ride, when its wait was too short to list. On an empty walk, which has
 *  no row, the next row: the step it leads straight into, or past the end
 *  when it was the last. -1 once arrived */
export function current(list: Row[], stage: Stage): number {
  if (stage.kind === "arrived") return -1;
  const same = list.findIndex((r) => r.leg === stage.leg && r.kind === stage.kind);
  if (same >= 0) return same;
  const next = list.findIndex((r) => r.leg > stage.leg);
  if (!list.some((r) => r.leg === stage.leg)) return next < 0 ? list.length : next;
  return (next < 0 ? list.length : next) - 1;
}

/** The vehicles a journey's rides are planned on */
export function riddenBy(journey: Journey | null): Set<number> {
  const ids = new Set<number>();
  for (const leg of journey?.legs ?? []) if (leg.veh != null) ids.add(leg.veh);
  return ids;
}

/** What a followed plan's times are worked out from, all of it already on the
 *  device */
export type LivePlan = {
  /** Unix seconds */
  now: number;
  /** Where the follower is, or null while that is not known */
  stage: Stage | null;
  /** Metres left on the leg under way */
  left: number;
  /** Predicted arrivals by catalog stop index, as the socket sends them */
  arrivals: Record<string, Arrival[]>;
};

/** The followed journey's rows, every time still to come taken from live
 *  predictions and how far along the device is; the legs done keep the times
 *  they were planned with. Nothing here asks the service. */
export function liveRows(j: Journey, plan: LivePlan): Row[] {
  return rowsOf(liveLegs(j, plan), j.legs);
}

/** `j` with its times made live as `liveRows` makes its rows'; its dep and
 * arr are the first and last legs' then. The map's pills and the follow
 * steps read this one journey, so they cannot disagree on when a ride
 * leaves or gets in. */
export function liveJourney(j: Journey, plan: LivePlan): Journey {
  const legs = liveLegs(j, plan);
  if (legs === j.legs || legs.length === 0) return j;
  return { ...j, dep: legs[0]!.dep, arr: legs[legs.length - 1]!.arr, legs };
}

/** The followed journey's legs with their times still to come made live, as
 *  `liveRows` describes. */
export function liveLegs(j: Journey, plan: LivePlan): Leg[] {
  const { stage } = plan;
  if (stage === null || stage.kind === "arrived") return j.legs;
  const at = (stop: number): Arrival[] => plan.arrivals[String(stop)] ?? [];
  const out: Leg[] = [];
  /** When the leg before the one being built gets in */
  let inAt = plan.now;
  j.legs.forEach((leg, i) => {
    if (i < stage.leg) {
      // A leg done keeps its planned times, unless they are still to come: a
      // journey planned for later and followed now did it just now
      const late = Math.max(0, leg.arr - plan.now);
      out.push(late === 0 ? leg : { ...leg, dep: leg.dep - late, arr: plan.now });
      inAt = leg.arr - late;
      return;
    }
    if (leg.kind === "walk") {
      const arr = i === stage.leg ? plan.now + walkRest(leg, plan.left) : inAt + walkTime(leg);
      // The walk under way starts a planned walk before it gets in, counted
      // back from the rest: keeping the planned departure would run the step
      // backwards when a journey planned for later is followed now
      const dep = i === stage.leg ? arr - walkTime(leg) : inAt;
      out.push({ ...leg, dep, arr });
      inAt = arr;
      return;
    }
    if (i === stage.leg) {
      // Waiting at the stop: the ride is picked from the predictions where the
      // device is now, not from where the walk was to get in
      if (stage.kind === "wait") {
        const waiting = leavingAt(at(leg.a), leg.route, leg.veh ?? null, plan.now);
        const dep = waiting === undefined ? leg.dep : Math.max(waiting.t, plan.now);
        const arr = waiting === undefined
          ? leg.arr
          : (arrivalOf(at(leg.b), waiting.veh, dep)?.t ?? dep + rideTime(leg));
        out.push({ ...leg, dep, arr });
        inAt = arr;
        return;
      }
      // A ride under way keeps when it was boarded; only its arrival moves
      const veh = stage.kind === "ride" ? stage.veh : null;
      const arr = veh === null
        ? leg.arr
        : (arrivalOf(at(leg.b), veh, leg.dep)?.t ?? leg.arr);
      out.push({ ...leg, arr });
      inAt = arr;
      return;
    }
    const leaving = leavingAt(at(leg.a), leg.route, leg.veh ?? null, inAt);
    const dep = leaving === undefined
      ? Math.max(leg.dep, inAt)
      : Math.max(leaving.t, inAt);
    const arr = leaving === undefined
      ? dep + rideTime(leg)
      : (arrivalOf(at(leg.b), leaving.veh, dep)?.t ?? dep + rideTime(leg));
    out.push({ ...leg, dep, arr });
    inAt = arr;
  });
  return out;
}

/** How much later than planned the next ride to board may leave before the
 *  follow card says so: chosen, not derived - a minute is the planner's own
 *  rounding */
export const LATER_S = 120;

/** When the next ride still to board leaves by the live times, once that is
 *  `LATER_S` or more after the plan's time; else null, and on a ride or
 *  arrived */
export function laterThanPlanned(j: Journey, plan: LivePlan): number | null {
  const { stage } = plan;
  if (stage === null || (stage.kind !== "walk" && stage.kind !== "wait")) return null;
  const i = j.legs.findIndex((l, k) => k >= stage.leg && l.kind === "ride");
  if (i < 0) return null;
  const dep = liveLegs(j, plan)[i]!.dep;
  return dep - j.legs[i]!.dep >= LATER_S ? dep : null;
}

/** Seconds the rest of `leg` takes at the pace it was planned at. The service
 *  times a walk over the footpaths, slopes and all, so its own seconds are kept
 *  and shared out by distance rather than assumed flat. */
export function walkRest(leg: Leg, left: number): number {
  const planned = walkTime(leg);
  const length = along(leg.pts ?? []);
  // Without a line to share the planned seconds along, the service's own pace
  // is all there is to go by; a service that sends no line cannot be followed
  if (length <= 0) return left / FLAT_MPS;
  return planned * Math.min(1, Math.max(0, left / length));
}

/** The service's walking pace on the level, m/s: `SPEED` in `walk.py` */
const FLAT_MPS = 1.25;

const walkTime = (leg: Leg) => Math.max(0, leg.arr - leg.dep);
const rideTime = walkTime;

/** The row of `veh` at or after `from`: the trip it is on then, not an earlier
 *  one it already ran */
export const arrivalOf = (list: Arrival[], veh: number, from: number) =>
  list.find((a) => a.veh === veh && a.t >= from);

/** The arrival of `route` to leave at or after `from`, preferring the planned
 *  vehicle `veh` on its current trip whenever it is still catchable. A row
 *  that ends its trip here is passed over: at a terminus a vehicle is listed
 *  once getting in and again leaving, and only the second carries the rider */
export function leavingAt(
  list: Arrival[],
  route: number | undefined,
  veh: number | null,
  from: number,
): Arrival | undefined {
  const ofRoute = (route === undefined ? [] : list.filter((a) => a.route === route && !a.ends)).sort(
    (a, b) => a.t - b.t,
  );
  if (veh !== null) {
    // The current trip only: a `planned` row is the vehicle's next lap at its
    // terminus, and another bus of the route may leave sooner
    const held = ofRoute.find(
      (a) => a.veh === veh && !a.planned && a.t >= from - GRACE_S,
    );
    if (held) return held;
  }
  return ofRoute.find((a) => a.t >= from);
}

/** How much sooner a plan that still works must arrive to be followed instead:
 *  chosen, not derived - enough to matter, not so little that a jumping
 *  prediction moves the rider */
export const BETTER_S = 120;

/** `options` with the one to follow in place of a plan arriving at
 *  `currentArr`: the best the planner offers when the plan is `broken`, else
 *  one reaching the door at least `BETTER_S` sooner. Null when the plan still
 *  is the best. */
export function betterPlan(
  currentArr: number,
  options: Journey[],
  broken: boolean,
): Journey | null {
  const first = options[0];
  if (!first) return null;
  if (broken || currentArr === Infinity) return first;
  return first.arr <= currentArr - BETTER_S ? first : null;
}

/** Whether `a` and `b` ride the same: the same routes, boarded at the same
 *  stops, whatever their times */
export function sameRides(a: Journey, b: Journey): boolean {
  const rides = (j: Journey) => j.legs.filter((l) => l.kind === "ride");
  const ra = rides(a);
  const rb = rides(b);
  return ra.length === rb.length && ra.every((l, i) => l.route === rb[i]!.route && l.a === rb[i]!.a);
}

/** Whether `b` is the plan `a` already is, so following it would change
 *  nothing */
export function samePlan(a: Journey, b: Journey): boolean {
  if (a.dep !== b.dep || a.arr !== b.arr || a.legs.length !== b.legs.length) return false;
  return a.legs.every((l, i) => {
    const o = b.legs[i]!;
    return (
      l.kind === o.kind &&
      l.a === o.a &&
      l.b === o.b &&
      l.route === o.route &&
      l.dep === o.dep &&
      l.arr === o.arr
    );
  });
}

type Here = { lat: number; lon: number; t: number };

/** The journey as it is under way, for the map: the legs already done left
 *  off, and a walk under way, unless strayed from, drawn from where the device
 *  is. Arrived, it is left whole. */
export function underWay(j: Journey, progress: Progress, here: Here): Journey {
  const { stage } = progress;
  if (stage.kind === "arrived") return j;
  const legs = j.legs.slice(stage.leg);
  if (stage.kind === "walk" && !progress.astray) legs[0] = walkingFrom(legs[0]!, progress.left, here);
  return { ...j, legs };
}

/** A walk drawn from `here` along the last `left` metres of its line, setting
 *  off now */
function walkingFrom(leg: Leg, left: number, here: Here): Leg {
  const pts = leg.pts ?? [];
  const rest: [number, number][] = [];
  let gone = 0;
  for (let i = pts.length - 1; i > 0; i--) {
    rest.unshift(pts[i]!);
    const [lat, lon] = pts[i]!;
    const [lat0, lon0] = pts[i - 1]!;
    gone += metres({ lat, lon }, { lat: lat0, lon: lon0 });
    if (gone >= left) break;
  }
  return { ...leg, dep: Math.min(here.t, leg.arr), pts: [[here.lat, here.lon] as [number, number], ...rest] };
}

/** How option `j` is listed while `following` is followed: as the journey
 *  followed, with the live times the follow card says rather than those it
 *  was planned with, when it is that journey; else as it was found */
export function listedAs(
  j: Journey,
  following: Journey | null,
  followingLive: Journey | null,
): { journey: Journey; followed: boolean } {
  const followed = following !== null && (j === following || samePlan(j, following));
  return { journey: followed ? (followingLive ?? j) : j, followed };
}
