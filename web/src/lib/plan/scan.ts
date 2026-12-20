/** The profile scan backwards from the door, and the slack a change needs. A
 * TypeScript port of `commuterlviv/plan/scan.py`, scheduled only: every ride
 * is timetabled, so there are no live trips, nothing is covered or trusted,
 * and only waving (`GRACE`) never catches a scheduled ride.
 *
 * Iteration order and tie-breaks match the Python exactly; sorted lists carry
 * explicit comparators. The inner loops stay allocation-light.
 */

import {
  backupLegs,
  journeyArr,
  journeyBoards,
  journeyDep,
  journeyRides,
  makeJourney,
  rideLeg,
  walkLeg,
  type Backup,
  type Journey,
  type Leg,
} from "./journey";
import type { Hops } from "./hops";
import { isNear, scoreJourney } from "./ranking";
import type { Transfers } from "./transfers";

// s of slack a change needs over and above the walk, by how far ahead it is:
// the forecasts of both vehicles miss by more the further out they are.
// Measured on a replay of 2026-09-16..21 (docs/service.md); copied into the
// clients' `follow`, for the pace hurrying needs.
export const CHANGE_AHEAD = [60.0, 210.0, 450.0, 750.0, 1050.0, 1500.0, 2250.0];
export const CHANGE_SLACK = [60.0, 90.0, 150.0, 180.0, 210.0, 270.0, 300.0];
// The same, per whole second ahead, for the scan's inner loop; past the last
// band the slack stays at its last.
const SLACK_BY_S: Float64Array = (() => {
  const n = Math.trunc(CHANGE_AHEAD[CHANGE_AHEAD.length - 1]!) + 1;
  const out = new Float64Array(n);
  let k = 0;
  for (let s = 0; s < n; s++) {
    while (k + 1 < CHANGE_AHEAD.length - 1 && CHANGE_AHEAD[k + 1]! < s) k++;
    const x0 = CHANGE_AHEAD[k]!;
    const x1 = CHANGE_AHEAD[k + 1]!;
    const y0 = CHANGE_SLACK[k]!;
    const y1 = CHANGE_SLACK[k + 1]!;
    out[s] = s <= x0 ? y0 : y0 + ((s - x0) / (x1 - x0)) * (y1 - y0);
  }
  return out;
})();

// s after a ride's departure within which another way leaving its stop counts
// as a backup. Counted from the departure, not from the journey's arrival.
export const BACKUP_WINDOW = 2700.0;

// s a tracked vehicle may leave before somebody walking to it gets there and
// still be caught. Scheduled rides are never caught by waving.
export const GRACE = 10.0;

// m the first stop may be away for an option only hurrying catches.
export const HURRY_WALK_M = 800.0;

/** Whether a journey only hurrying catches is offered. */
export function worthHurrying(walkS: number, capS: number, hurry: number, duration: number, ceiling: number): boolean {
  return walkS <= capS && duration + walkS * (1 - hurry) < ceiling;
}

/** Seconds of slack a change `ahead` s from now needs */
export function changeSlack(ahead: number): number {
  const i = Math.trunc(Math.min(Math.max(ahead, 0), SLACK_BY_S.length - 1));
  return SLACK_BY_S[i]!;
}

/** `access`, stop -> seconds walked, as soon as hurrying and waving to the
 * driver could get there */
export function quickest(access: Map<number, number>, hurry: number): Map<number, number> {
  const out = new Map<number, number>();
  for (const [u, t] of access) out.set(u, Math.max(t * hurry - GRACE, 0.0));
  return out;
}

/** The way boarding hop `c` at slot `i`: per ride, the hop boarded, the hop
 * alighted from and the seconds walked after it. */
export type Way = [number, number, number][];

interface HowEntry {
  /** The hop alighted from */
  e: number;
  /** The next hop boarded and its slot, or null at the door */
  next: { c: number; i: number } | null;
  walked: number;
}

const wayKey = (way: Way): string => JSON.stringify(way);

function bisectRight(a: number[], x: number): number {
  let lo = 0;
  let hi = a.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (a[mid]! <= x) lo = mid + 1;
    else hi = mid;
  }
  return lo;
}

export class Profile {
  private readonly now: number;
  private readonly hops: Hops;
  private readonly trips: string[];
  private readonly transfers: Transfers;
  private readonly egress: Map<number, number>;
  private readonly caps: number[];
  private readonly rounds: number;
  private readonly n: number;
  /** hop -> per slot, door arrival riding on, and how */
  private readonly via = new Map<number, { door: number[]; how: (HowEntry | null)[] }>();
  /** stop -> latest first: -departure */
  private readonly deps = new Map<number, number[]>();
  /** stop -> latest first: per slot door arrival and boarding hop */
  private readonly profile = new Map<number, { door: number[]; hop: number[] }[]>();
  private readonly steps = new Map<number, { walk: number; w: number; ok: number }[]>();
  /** every (stop, departure, hop) boarded, latest first */
  private readonly boards: { u: number; d: number; c: number }[] = [];
  private readonly besideCache = new Map<number, [number, number][]>();

  constructor(
    hops: Hops,
    trips: string[],
    transfers: Transfers,
    egress: Map<number, number>,
    caps: number[],
    rounds: number,
    now: number,
  ) {
    this.now = now;
    this.hops = hops;
    this.trips = trips;
    this.transfers = transfers;
    this.egress = egress;
    this.caps = caps;
    this.rounds = rounds;
    this.n = caps.length * rounds;
    const stay = new Map<number, { door: number[]; how: (HowEntry | null)[] }>();
    const n = this.n;
    const { depS, arrS, depT, arrT, tripOf } = hops;
    for (let c = 0; c < depS.length; c++) {
      const u = depS[c]!;
      const v = arrS[c]!;
      const d = depT[c]!;
      const a = arrT[c]!;
      const t = tripOf[c]!;
      const held = stay.get(t);
      const door = held ? [...held.door] : new Array<number>(n).fill(Infinity);
      const how: (HowEntry | null)[] = held ? [...held.how] : new Array<HowEntry | null>(n).fill(null);
      this.alight(c, v, a, door, how);
      this.fewer(door, how);
      this.change(c, v, a, door, how);
      this.fewer(door, how);
      if (door[rounds - 1] === Infinity) continue;
      stay.set(t, { door, how });
      this.via.set(c, { door, how });
      // Scheduled: every departure boards (`covered` is empty).
      this.board(u, d, c, door, how);
    }
  }

  /** Off hop `c` at `v` and on foot to the door: a first ride. */
  private alight(c: number, v: number, a: number, door: number[], how: (HowEntry | null)[]): void {
    const e = this.egress.get(v);
    if (e === undefined) return;
    const rounds = this.rounds;
    let allowing = 0;
    for (const cap of this.caps) {
      if (e <= cap) allowing++;
      else break;
    }
    for (let cap = 0; cap < allowing; cap++) {
      if (a + e < door[cap * rounds]!) {
        door[cap * rounds] = a + e;
        how[cap * rounds] = { e: c, next: null, walked: e };
      }
    }
  }

  /** Off hop `c` at `v` and onto the best departure worth boarding at a stop
   * in reach: a ride more than that departure's. */
  private change(c: number, v: number, a: number, door: number[], how: (HowEntry | null)[]): void {
    const rounds = this.rounds;
    let steps = this.steps.get(v);
    if (!steps) {
      // (stop, seconds), as elsewhere; the self step leads with 0 s walked.
      const all: [number, number][] = [[v, 0.0], ...this.transfers.near(v, this.caps[0]!)];
      steps = all
        .map(([w, walk]) => ({ walk, w, ok: this.caps.filter((cap) => walk <= cap).length }))
        .sort((p, q) => (p.walk === q.walk ? p.w - q.w : p.walk - q.walk));
      this.steps.set(v, steps);
    }
    const slack = changeSlack(a - this.now);
    for (const { walk, w, ok } of steps) {
      const x = walk + slack;
      // A slot of a shorter cap is never ahead of a longer one's.
      if (a + x >= door[(ok - 1) * rounds + 1]!) break;
      const at = this.deps.get(w);
      if (at === undefined || at[0]! > -(a + x)) continue;
      const prof = this.profile.get(w)!;
      const hit = prof[bisectRight(at, -(a + x)) - 1]!;
      const then = hit.door;
      const hop = hit.hop;
      for (let i = 0; i < ok * rounds; i++) {
        if (i % rounds && then[i - 1]! < door[i]!) {
          door[i] = then[i - 1]!;
          how[i] = { e: c, next: { c: hop[i - 1]!, i: i - 1 }, walked: walk };
        }
      }
    }
  }

  /** A slot no better than the one with a ride fewer takes that one. */
  private fewer(door: number[], how: (HowEntry | null)[]): void {
    const rounds = this.rounds;
    for (let i = 1; i < this.n; i++) {
      if (i % rounds && door[i - 1]! <= door[i]!) {
        door[i] = door[i - 1]!;
        how[i] = how[i - 1]!;
      }
    }
  }

  /** Hop `c`, leaving `u` at `d`, among the departures worth boarding there
   * if it beats every later one in some slot. */
  private board(u: number, d: number, c: number, door: number[], _how: (HowEntry | null)[]): void {
    void _how;
    this.boards.push({ u, d, c });
    let at = this.deps.get(u);
    let got = this.profile.get(u);
    if (at === undefined || got === undefined) {
      at = [];
      got = [];
      this.deps.set(u, at);
      this.profile.set(u, got);
    }
    if (got.length > 0) {
      const last = got[got.length - 1]!;
      const best = door.map((x, i) => Math.min(x, last.door[i]!));
      if (best.every((x, i) => x === last.door[i])) return;
      const hop = door.map((x, i) => (x < last.door[i]! ? c : last.hop[i]!));
      if (at[at.length - 1] === -d) {
        got[got.length - 1] = { door: best, hop };
      } else {
        at.push(-d);
        got.push({ door: best, hop });
      }
    } else {
      if (at.length > 0 && at[at.length - 1] === -d) {
        got[got.length - 1] = { door: [...door], hop: new Array<number>(this.n).fill(c) };
      } else {
        at.push(-d);
        got.push({ door: [...door], hop: new Array<number>(this.n).fill(c) });
      }
    }
  }

  /** The way boarding hop `c` at slot `i`. */
  chain(c: number, i: number): Way {
    const out: Way = [];
    let cc: number | null = c;
    let ii = i;
    while (cc !== null) {
      const entry: HowEntry = this.via.get(cc)!.how[ii]!;
      out.push([cc, entry.e, entry.walked]);
      if (entry.next) {
        cc = entry.next.c;
        ii = entry.next.i;
      } else {
        cc = null;
      }
    }
    return out;
  }

  ride(c: number, e: number): Leg {
    const { depS, arrS, depT, arrT, tripOf } = this.hops;
    return rideLeg(depT[c]!, arrT[e]!, depS[c]!, arrS[e]!, this.trips[tripOf[c]!]!);
  }

  /** For each slot, the soonest door arrival from a stop the origin walks
   * to, the shortest walk winning a tie, as a journey with its way. */
  options(access: Map<number, number>, now: number): [Journey, Way][] {
    const best = new Map<number, { door: number; u: number; t: number; c: number }>();
    const ordered = [...access.entries()].sort((a, b) => (a[1] === b[1] ? a[0] - b[0] : a[1] - b[1]));
    for (const [u, t] of ordered) {
      const at = this.deps.get(u);
      if (at === undefined || at[0]! > -(now + t)) continue;
      const hit = this.profile.get(u)![bisectRight(at, -(now + t)) - 1]!;
      let allowing = 0;
      for (const cap of this.caps) {
        if (t <= cap) allowing++;
        else break;
      }
      for (let i = 0; i < allowing * this.rounds; i++) {
        if (hit.door[i]! < (best.get(i)?.door ?? Infinity)) {
          best.set(i, { door: hit.door[i]!, u, t, c: hit.hop[i]! });
        }
      }
    }
    // Insertion order, as the Python reads `best.items()`: reassignment keeps
    // a slot's first place, and later stages break score ties by it.
    const found = new Map<string, [Journey, Way]>();
    for (const [i, { u, t, c }] of best) {
      const way = this.chain(c, i);
      const key = JSON.stringify([u, way]);
      if (!found.has(key)) found.set(key, [this.journey(u, t, now, way), way]);
    }
    return [...found.values()];
  }

  /** The options only hurrying to the first stop catches. */
  hurrying(
    access: Map<number, number>,
    hurry: number,
    now: number,
    found: [Journey, Way][],
    cap: number,
    ceiling: number,
  ): [Journey, Way][] {
    const taken = new Set(found.map(([, way]) => wayKey(way)));
    const out: [Journey, Way][] = [];
    for (const [j, way] of this.options(quickest(access, hurry), now)) {
      const [walk, ride, ...rest] = j.legs;
      const full = access.get(walk!.b);
      if (full === undefined) continue;
      const q = now + full * hurry;
      if (taken.has(wayKey(way)) || ride!.dep >= now + full) continue;
      const worth = worthHurrying(full, cap, hurry, journeyArr(j) - journeyDep(j), ceiling);
      if (ride!.dep < q) {
        // Only waving catches it, which never catches a scheduled ride.
        continue;
      } else if (!worth) {
        continue;
      }
      const hurriedWalk: Leg = { ...walk!, arr: q };
      out.push([{ ...j, legs: [hurriedWalk, ride!, ...rest], hurry: true }, way]);
    }
    return out;
  }

  /** Per option of `found`, soonest first, a near tie of it. */
  near(access: Map<number, number>, now: number, found: [Journey, Way][]): [Journey, Way][] {
    const firsts = found.filter(([j]) => journeyRides(j) > 0).map(([j]) => j);
    firsts.sort((a, b) => compareScore(scoreJourney(a), scoreJourney(b)));
    const tripOf = this.hops.tripOf;
    const ways = this.earlier(access, now, firsts);
    const taken = new Set<number>();
    for (const [, way] of found) for (const [c] of way) taken.add(tripOf[c]!);
    const out: [Journey, Way][] = [];
    for (const o of firsts) {
      const nearWays: [{ h: number; n: number }, number][] = [];
      ways.forEach(([j, way], n) => {
        if (
          isNear(o, journeyBoards(j), journeyArr(j)) &&
          !way.some(([c]) => taken.has(tripOf[c]!))
        ) {
          nearWays.push([{ h: hurried(j), n }, n]);
        }
      });
      if (nearWays.length > 0) {
        nearWays.sort((a, b) => (a[0].h === b[0].h ? a[0].n - b[0].n : a[0].h - b[0].h));
        const pick = nearWays[0]![1];
        out.push(ways[pick]!);
        for (const [c] of ways[pick]![1]) taken.add(tripOf[c]!);
      }
    }
    return out;
  }

  /** Per stop the origin walks to, its own soonest ways on vehicles no way
   * of `found` rides, each kept where it rides no vehicle one kept before it
   * rides. */
  close(access: Map<number, number>, now: number, found: [Journey, Way][]): [Journey, Way][] {
    const tripOf = this.hops.tripOf;
    const taken = new Set<number>();
    for (const [, way] of found) for (const [c] of way) taken.add(tripOf[c]!);
    const ways: [Journey, Way][] = [];
    for (const [u, t] of access) {
      for (const x of this.soonestFree(u, t, now, taken)) ways.push(x);
    }
    ways.sort((a, b) => compareScore(scoreJourney(a[0]), scoreJourney(b[0])));
    const out: [Journey, Way][] = [];
    for (const [j, way] of ways) {
      const trips = new Set<number>(way.map(([c]) => tripOf[c]!));
      if (trips.size > 0 && [...trips].every((t) => !taken.has(t))) {
        out.push([j, way]);
        for (const t of trips) taken.add(t);
      }
    }
    return out;
  }

  /** Per slot, the soonest way to the door from `u`, `t` s away, riding no
   * trip of `taken`, as `options` gives journeys: read off every boarding at
   * `u`, a tie at the door going to the later departure, then to the hop met
   * first. Mirrors `_Profile._soonest_free`. */
  private soonestFree(u: number, t: number, now: number, taken: Set<number>): [Journey, Way][] {
    const tripOf = this.hops.tripOf;
    const catchable = this.boardingAt(u).filter(({ d }) => d >= now + t);
    let allowing = 0;
    for (const cap of this.caps) {
      if (t <= cap) allowing++;
      else break;
    }
    const ways = new Map<string, Way>();
    for (let i = 0; i < allowing * this.rounds; i++) {
      const ranked = catchable
        .map(({ d, c }) => ({ arr: this.via.get(c)!.door[i]!, d, c }))
        .sort((a, b) => (a.arr !== b.arr ? a.arr - b.arr : a.d !== b.d ? b.d - a.d : a.c - b.c));
      for (const { arr, c } of ranked) {
        if (arr === Infinity) break;
        const way = this.chain(c, i);
        if (!way.some(([h]) => taken.has(tripOf[h]!))) {
          const key = wayKey(way);
          if (!ways.has(key)) ways.set(key, way);
          break;
        }
      }
    }
    return [...ways.values()].map((way) => [this.journey(u, t, now, way), way]);
  }

  private atStop: Map<number, { d: number; c: number }[]> | null = null;

  /** Every (departure, hop) boarded at stop `u`. */
  private boardingAt(u: number): { d: number; c: number }[] {
    if (this.atStop === null) {
      this.atStop = new Map();
      for (const { u: w, d, c } of this.boards) {
        const got = this.atStop.get(w);
        if (got) got.push({ d, c });
        else this.atStop.set(w, [{ d, c }]);
      }
    }
    return this.atStop.get(u) ?? [];
  }

  private onTrip: Map<number, { u: number; d: number; c: number }[]> | null = null;

  /** Every (stop, departure, hop) boarded on `trip`. */
  private tripBoards(trip: number): { u: number; d: number; c: number }[] {
    if (this.onTrip === null) {
      this.onTrip = new Map();
      for (const b of this.boards) {
        const t = this.hops.tripOf[b.c]!;
        const got = this.onTrip.get(t);
        if (got) got.push(b);
        else this.onTrip.set(t, [b]);
      }
    }
    return this.onTrip.get(trip) ?? [];
  }

  /** Each of `found`, its first vehicle boarded instead at the stop the
   * origin walks least to among those it calls at before it is left and
   * leaves after the walk there; as it was where none walks less, or where
   * the move would make it a bus waited for with rides added. Mirrors
   * `_Profile.reboarded`. */
  reboarded(access: Map<number, number>, now: number, found: [Journey, Way][]): [Journey, Way][] {
    const { depS } = this.hops;
    const leaves = this.leaves();
    return found.map(([j, way]) => {
      const [c, e, walked] = way[0]!;
      let best: { walk: number; h: number } | null = null;
      // hops are latest first and a trip's later hop first on a tie, so its
      // hops boarded no later than `e` are those from `e` on
      for (const { u, d, c: h } of this.tripBoards(this.hops.tripOf[c]!)) {
        const walk = access.get(u);
        if (h < e || walk === undefined || now + walk > d) continue;
        if (best === null || walk < best.walk || (walk === best.walk && h < best.h)) best = { walk, h };
      }
      if (best === null || best.walk >= access.get(depS[c]!)!) return [j, way];
      const moved: Way = [[best.h, e, walked], ...way.slice(1)];
      if (this.waits(moved, leaves)) return [j, way];
      return [{ ...this.journey(depS[best.h]!, best.walk, now, moved), tiedAt: journeyBoards(j)! }, moved];
    });
  }

  /** Every way from a stop the origin walks to that is a near tie of one of
   * `firsts`, but for those `waits` says waited for a bus with rides added. */
  private earlier(access: Map<number, number>, now: number, firsts: Journey[]): [Journey, Way][] {
    const rounds = this.rounds;
    const leaves = this.leaves();
    const out = new Map<string, [Journey, Way]>();
    for (const { u, d, c } of this.boards) {
      const t = access.get(u);
      if (t === undefined || d < now + t) continue;
      const door = this.via.get(c)?.door;
      if (!door) continue;
      let allowing = 0;
      for (const cap of this.caps) {
        if (t <= cap) allowing++;
        else break;
      }
      for (let i = 0; i < allowing * rounds; i++) {
        const arr = door[i]!;
        if (arr === Infinity || (i % rounds && arr === door[i - 1])) continue;
        if (!firsts.some((o) => isNear(o, d, arr))) continue;
        const way = this.chain(c, i);
        const key = JSON.stringify([u, way]);
        if (!out.has(key) && !this.waits(way, leaves)) {
          out.set(key, [this.journey(u, t, now, way), way]);
        }
      }
    }
    return [...out.values()];
  }

  /** The walk from the origin to `u`, `t` seconds, then `way`. */
  private journey(u: number, t: number, now: number, way: Way): Journey {
    const rides = way.map(([c, e]) => this.ride(c, e));
    const walks = way.map(([, , w]) => w);
    return makeJourney([walkLeg(now, now + t, -1, u), ...backupLegs(rides, walks)]);
  }

  /** Each journey with, per leg, the other ways to the door from where the
   * leg boards. */
  backed(found: [Journey, Way][]): Journey[] {
    const after = new Map<number, number>();
    for (const [j] of found) {
      for (const leg of j.legs) {
        if (leg.kind === "ride") after.set(leg.a, Math.min(leg.dep, after.get(leg.a) ?? Infinity));
      }
    }
    const ways = new Map<number, Map<string, { d: number; arr: number; walked: number; back: Way }>>();
    for (const u of after.keys()) ways.set(u, new Map());
    const leaves = this.leaves();
    for (const { u, d, c } of this.boards) {
      if (d <= (after.get(u) ?? Infinity)) continue;
      const door = this.via.get(c)?.door;
      if (!door) continue;
      for (let i = 0; i < door.length; i++) {
        const arr = door[i]!;
        if (arr === Infinity || (i % this.rounds && arr === door[i - 1])) continue;
        const way = this.chain(c, i);
        if (this.waits(way, leaves)) continue;
        const walked = way.reduce((s, [, , w]) => s + w, 0);
        const slot = ways.get(u)!;
        const key = wayKey(way);
        if (!slot.has(key)) slot.set(key, { d, arr, walked, back: way });
      }
    }
    return found.map(([j, way]) => ({ ...j, backups: this.backupsOf(j, way, ways) }));
  }

  /** When each (trip, stop) boarding leaves */
  private leaves(): Map<string, number> {
    const tripOf = this.hops.tripOf;
    const out = new Map<string, number>();
    for (const { u, d, c } of this.boards) out.set(`${tripOf[c]!}:${u}`, d);
    return out;
  }

  /** Whether a later ride of `way` could have been boarded, short of where it
   * is left, at or beside a stop an earlier one boards. */
  private waits(way: Way, leaves: Map<string, number>): boolean {
    const { depS, depT, tripOf } = this.hops;
    for (let k = 0; k < way.length; k++) {
      const [c, e] = way[k]!;
      for (let b = 0; b < k; b++) {
        for (const [w, x] of this.beside(depS[way[b]![0]]!)) {
          const left = depT[way[b]![0]]! + x;
          const at = leaves.get(`${tripOf[c]!}:${w}`);
          const right = depT[e]!;
          if (at !== undefined && left <= at && at <= right) return true;
        }
      }
    }
    return false;
  }

  /** `u` and the stops within the shortest walk cap of it, each with the
   * seconds walked there. */
  private beside(u: number): [number, number][] {
    let got = this.besideCache.get(u);
    if (!got) {
      got = [[u, 0.0], ...this.transfers.near(u, this.caps[this.caps.length - 1]!)];
      this.besideCache.set(u, got);
    }
    return got;
  }

  private backupsOf(
    j: Journey,
    way: Way,
    ways: Map<number, Map<string, { d: number; arr: number; walked: number; back: Way }>>,
  ): Backup[][] {
    const tripOf = this.hops.tripOf;
    const mine = new Map<number, number>();
    const rideLegs = j.legs.map((leg, i) => ({ leg, i })).filter(({ leg }) => leg.kind === "ride");
    way.forEach(([c], k) => mine.set(tripOf[c]!, rideLegs[k]!.i));
    const out: Backup[][] = [];
    for (const leg of j.legs) {
      const runs = new Map<string, { d: number; arr: number; walked: number; back: Way }[]>();
      for (const { d, arr, walked, back } of ways.get(leg.a)?.values() ?? []) {
        if (leg.kind === "ride" && leg.dep < d && d <= leg.dep + BACKUP_WINDOW) {
          const routes = back.map(([c]) => this.trips[tripOf[c]!]!);
          const key = JSON.stringify(routes);
          const got = runs.get(key);
          if (got) got.push({ d, arr, walked, back });
          else runs.set(key, [{ d, arr, walked, back }]);
        }
      }
      const scored: { score: number[]; back: Way; planned: number[] }[] = [];
      for (const held of runs.values()) {
        const first = Math.min(...held.map((h) => h.d));
        for (const { d, arr, walked, back } of held) {
          if (d !== first) continue;
          const planned = back.map(([c]) => mine.get(tripOf[c]!) ?? -1);
          const plannedCount = planned.filter((p) => p >= 0).length;
          scored.push({ score: [d, arr, back.length, walked, plannedCount], back, planned });
        }
      }
      // Whatever beats a way sorts before it, so the kept ones are all it
      // needs checking against.
      scored.sort((p, q) => compareBackupScoreDesc(p.score, q.score, p.back, q.back, p.planned, q.planned));
      const kept: { score: number[]; back: Way; planned: number[] }[] = [];
      for (const s of scored) {
        if (!kept.some((k) => beats(k.score, s.score))) kept.push(s);
      }
      kept.sort((p, q) => compareBackupScoreAsc(p, q));
      out.push(
        kept.map(({ score, back, planned }) => ({
          rides: back.map(([c, e]) => this.ride(c, e)),
          arr: score[1]!,
          walks: back.map(([, , w]) => w),
          planned,
          option: -1,
        })),
      );
    }
    return out;
  }
}

/** Door arrival plus the seconds walked, which settles near ties */
function hurried(j: Journey): number {
  return (
    journeyArr(j) +
    j.legs.reduce((s, l) => (l.kind === "walk" ? s + (l.arr - l.dep) : s), 0)
  );
}

function equalScore(a: number[], b: number[]): boolean {
  return a.length === b.length && a.every((x, i) => x === b[i]);
}

/** Whether backup score `a` - departure, door arrival, rides, seconds walked,
 * rides on the journey's vehicles - is another than `b` and nowhere worse,
 * leaving later being better. */
export function beats(a: number[], b: number[]): boolean {
  return (
    !equalScore(a, b) &&
    a[0]! >= b[0]! &&
    a.slice(1).every((x, i) => x <= b[i + 1]!)
  );
}

/** Numeric tuple order, as Python compares `back` and `planned`: element by
 * element, a prefix losing to the longer one. A JSON-string key misorders
 * multi-digit indexes (`"[12,..."` before `"[9,..."`). */
function compareWay(a: Way, b: Way): number {
  for (let i = 0; i < Math.min(a.length, b.length); i++) {
    for (let k = 0; k < 3; k++) {
      if (a[i]![k] !== b[i]![k]) return a[i]![k]! - b[i]![k]!;
    }
  }
  return a.length - b.length;
}

function compareInts(a: number[], b: number[]): number {
  for (let i = 0; i < Math.min(a.length, b.length); i++) {
    if (a[i] !== b[i]) return a[i]! - b[i]!;
  }
  return a.length - b.length;
}

/** Sort by departure descending, then the rest ascending, then the way and
 * the planned indexes numerically, as Python's tuple sort does. */
function compareBackupScoreDesc(
  a: number[],
  b: number[],
  aw: Way,
  bw: Way,
  ap: number[],
  bp: number[],
): number {
  if (a[0] !== b[0]) return b[0]! - a[0]!;
  for (let i = 1; i < a.length; i++) {
    if (a[i] !== b[i]) return a[i]! - b[i]!;
  }
  return compareWay(aw, bw) || compareInts(ap, bp);
}

function compareBackupScoreAsc(
  p: { score: number[]; back: Way; planned: number[] },
  q: { score: number[]; back: Way; planned: number[] },
): number {
  for (let i = 0; i < p.score.length; i++) {
    if (p.score[i] !== q.score[i]) return p.score[i]! - q.score[i]!;
  }
  return compareWay(p.back, q.back) || compareInts(p.planned, q.planned);
}

function compareScore(a: number[], b: number[]): number {
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) return a[i]! - b[i]!;
  }
  return 0;
}
