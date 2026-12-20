/** What a search answers: journeys of walks and rides, and the backups behind
 * each ride. A TypeScript port of `commuterlviv/plan/journey.py`, scheduled
 * only: no live vehicles, so no aboard journeys.
 *
 * Times are unix seconds (floats, truncated only on the wire), stops are
 * timetable indexes (`-1` for the door at either end), routes are feed ids.
 * Everything is immutable; edited copies are built, never mutated.
 */

/** Weakest first, so the minimum over this order is the weakest ground a
 * journey stands on */
export const CONFIDENCE = ["quiet", "schedule", "terminus", "live"] as const;
export type Confidence = (typeof CONFIDENCE)[number];

export interface Leg {
  /** "walk" or "ride". `route` is absent on a walk. */
  kind: "walk" | "ride";
  dep: number;
  arr: number;
  /** Timetable stop index, or -1 for the origin/destination */
  a: number;
  b: number;
  route?: string;
  veh?: number | null;
  live?: boolean;
  confidence?: Confidence;
}

export const rideLeg = (
  dep: number,
  arr: number,
  a: number,
  b: number,
  route: string,
): Leg => ({ kind: "ride", dep, arr, a, b, route, veh: null, live: false, confidence: "schedule" });

export const walkLeg = (dep: number, arr: number, a: number, b: number): Leg => ({
  kind: "walk",
  dep,
  arr,
  a,
  b,
});

export interface Backup {
  /** The rides it takes, the first leaving from the backed stop */
  rides: Leg[];
  arr: number;
  /** Seconds walked after each ride */
  walks: number[];
  /** Per ride, the index of the journey's leg riding the same trip, or -1 */
  planned: number[];
  /** The place in the plan's options of the journey riding exactly these
   * rides, or -1 */
  option: number;
}

export const backupWalk = (b: Backup): number => b.walks.reduce((s, w) => s + w, 0);

/** A backup as journey legs, from the stop it leaves on. Mirrors
 * `Backup.legs`/`_onward`. */
export function backupLegs(rides: Leg[], walks: number[]): Leg[] {
  const out: Leg[] = [];
  for (let k = 0; k < rides.length; k++) {
    const ride = rides[k]!;
    out.push(ride);
    const to = k + 1 < rides.length ? rides[k + 1]!.a : -1;
    if (to !== ride.b) out.push(walkLeg(ride.arr, ride.arr + walks[k]!, ride.b, to));
  }
  return out;
}

export interface Journey {
  legs: Leg[];
  /** Per leg, the other ways to the door from where it boards */
  backups: Backup[][];
  /** Its first ride is caught only by hurrying to it */
  hurry: boolean;
  /** When its first vehicle left the stop it was found boarding at, where
   * `Profile.reboarded` moved it to a stop nearer the origin. `rank` judges
   * near ties by it */
  tiedAt?: number;
}

export const makeJourney = (legs: Leg[], backups: Backup[][] = [], hurry = false): Journey => ({
  legs,
  backups,
  hurry,
});

export const journeyDep = (j: Journey): number => j.legs[0]!.dep;
export const journeyArr = (j: Journey): number => j.legs[j.legs.length - 1]!.arr;
export const journeyRides = (j: Journey): number =>
  j.legs.filter((l) => l.kind === "ride").length;

/** When the first ride leaves, or null on a walk */
export function journeyBoards(j: Journey): number | null {
  for (const leg of j.legs) if (leg.kind === "ride") return leg.dep;
  return null;
}

/** When the first ride leaves for judging a near tie (`isNear`): from the stop
 * it was found boarding at (`tiedAt`). Mirrors `Journey.tied` */
export const journeyTied = (j: Journey): number | null => j.tiedAt ?? journeyBoards(j);

export const journeyWalking = (j: Journey): number =>
  j.legs.reduce((s, l) => (l.kind === "walk" ? s + (l.arr - l.dep) : s), 0);

/** The weakest ground any ride in it stands on; "live" when there is none */
export function journeyConfidence(j: Journey): Confidence {
  let worst = CONFIDENCE.length - 1;
  let any = false;
  for (const leg of j.legs) {
    if (leg.kind !== "ride") continue;
    any = true;
    const i = CONFIDENCE.indexOf(leg.confidence ?? "schedule");
    if (i < worst) worst = i;
  }
  return any ? CONFIDENCE[worst]! : "live";
}

/** How many ways back up the weakest ride, for the ranking to prefer. One
 * catching that ride's own trip further along is no help when it does not
 * come, so it does not count. */
export function journeyBackup(j: Journey): number {
  let best = Infinity;
  for (let i = 0; i < j.legs.length; i++) {
    if (j.legs[i]!.kind !== "ride") continue;
    const backs = j.backups[i] ?? [];
    best = Math.min(best, backs.filter((b) => !b.planned.includes(i)).length);
  }
  return best === Infinity ? 0 : best;
}
