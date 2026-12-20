/** Which of the journeys found are offered, and in what order. A TypeScript
 * port of `commuterlviv/plan/ranking.py`. */

import {
  journeyArr,
  journeyBackup,
  journeyBoards,
  journeyRides,
  journeyTied,
  journeyWalking,
  type Backup,
  type Journey,
} from "./journey";

// s: a way whose first ride leaves at most this much before an option's and
// reaches the door at most this much after it is an option too.
export const NEAR_TIE = 300.0;
// s: a way leaving earlier than that is still a near tie when it reaches the
// door at most SAME_DOOR after the option and leaves at most LONG_TIE before it.
export const SAME_DOOR = 60.0;
export const LONG_TIE = 900.0;
// s: with close options asked for, a journey beaten by one at most this much
// sooner at the door, riding no fewer times, is offered too.
export const CLOSE_S = 300.0;

/** Soonest at the door, then most backed up, fewest rides, least walking;
 * hurrying last, so a hurry option never pushes out a calm one. */
export function scoreJourney(j: Journey): number[] {
  return [journeyArr(j), -journeyBackup(j), journeyRides(j), journeyWalking(j), j.hurry ? 1 : 0];
}

function compareScore(a: number[], b: number[]): number {
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) return a[i]! - b[i]!;
  }
  return 0;
}

const legKey = (legs: { kind: string; dep: number; arr: number; a: number; b: number; route?: string; veh?: number | null; live?: boolean; confidence?: string }[]): string =>
  JSON.stringify(legs.map((l) => [l.kind, l.dep, l.arr, l.a, l.b, l.route ?? null, l.veh ?? null, l.live ?? false, l.confidence ?? null]));

/** Marks each backup riding exactly what a listed journey rides with that
 * journey's place in the list. */
export function listed(found: Journey[]): Journey[] {
  const at = new Map<string, number>();
  found.forEach((j, n) => {
    at.set(
      legKey(j.legs.filter((l) => l.kind === "ride")),
      n,
    );
  });
  const mark = (backs: Backup[]): Backup[] =>
    backs.map((b) => ({ ...b, option: at.get(legKey(b.rides)) ?? -1 }));
  return found.map((j) => ({ ...j, backups: j.backups.map(mark) }));
}

/** Whether a way whose first ride leaves at `boards` and which reaches the
 * door at `arr` is a near tie of journey `o`. */
export function isNear(o: Journey, boards: number | null, arr: number): boolean {
  const ob = journeyBoards(o);
  if (ob === null || boards === null) return false;
  if (!(boards < ob) || arr > journeyArr(o) + NEAR_TIE) return false;
  const early = ob - boards;
  return early <= NEAR_TIE || (early <= LONG_TIE && arr <= journeyArr(o) + SAME_DOOR);
}

/** Whether journey `j`, beaten by `o`, is beaten only narrowly. */
function isClose(o: Journey, j: Journey): boolean {
  return journeyArr(j) <= journeyArr(o) + CLOSE_S && journeyRides(j) <= journeyRides(o);
}

/** Whether any ride rests on the timetable alone. `terminus` rides have a
 * vehicle seen, so they do not count here */
export function isTimetable(j: Journey): boolean {
  return j.legs.some(
    (l) =>
      l.kind === "ride" &&
      (l.confidence ?? (l.live ? "live" : "schedule")) !== "live" &&
      (l.confidence ?? (l.live ? "live" : "schedule")) !== "terminus",
  );
}

/** Soonest first, keeping every journey no other one beats outright, except
 * as a near tie of it (`isNear`) or, with `close`, narrowly (`isClose`). A
 * timetable journey never beats a tracked one out of the list */
export function rank(found: Journey[], keep: number, walked: number | null, close: boolean): Journey[] {
  const ceiling = walked ?? Infinity;
  const scores = new Map<Journey, number[]>(found.map((j) => [j, scoreJourney(j)]));
  const ordered = [...found].sort((a, b) => compareScore(scores.get(a)!, scores.get(b)!));
  const out: Journey[] = [];
  for (const j of ordered) {
    const sj = scores.get(j)!;
    if (journeyRides(j) > 0 && journeyArr(j) - j.legs[0]!.dep >= ceiling) continue;
    let beaten = false;
    for (const o of out) {
      const so = scores.get(o)!;
      if (
        so.every((x, i) => x <= sj[i]!) &&
        !(
          (isTimetable(o) && !isTimetable(j)) ||
          (journeyRides(j) > 0 &&
            journeyRides(o) > 0 &&
            (isNear(o, journeyTied(j), journeyArr(j)) || (close && isClose(o, j))))
        )
      ) {
        beaten = true;
        break;
      }
    }
    if (!beaten) out.push(j);
  }
  if (keep > 0 && out.length > keep) {
    // the best way on tracked vehicles is offered even when timetable ways
    // ahead of it fill the kept places
    const free = out.find((j) => journeyRides(j) > 0 && !isTimetable(j));
    if (free && out.indexOf(free) >= keep) return [...out.slice(0, keep - 1), free];
  }
  return out.slice(0, keep);
}
