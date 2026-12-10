/** Walking between stops: the stop-to-stop table as CSR, and where stops step
 * onto the footpaths. A TypeScript port of `commuterlviv/plan/transfers.py`
 * (`Transfers.near`, `Transfers.paced`, `_at_stops`) and the Dart
 * `Stands.read`.
 */

import type { Spot, Walk } from "./walk";

/** Longest stop-to-stop walk kept in the cached transfer table, whose size is
 * quadratic in it; the search's own limit is the pure walk */
export const TRANSFER_CAP = 900.0;

/** The transfer matrix: `to`/`cost` in CSR over `start`, `cost` in seconds of
 * walking. Mirrors `plan/transfers.py`. */
export class Transfers {
  readonly stands: Stands;
  readonly to: Int32Array;
  readonly cost: Float64Array;
  readonly start: Int32Array;

  constructor(stands: Stands, to: ArrayLike<number>, cost: ArrayLike<number>, start: ArrayLike<number>) {
    this.stands = stands;
    this.to = Int32Array.from(to);
    this.cost = Float64Array.from(cost);
    this.start = Int32Array.from(start);
  }

  /** The table for somebody walking `pace` times as long */
  paced(pace: number): Transfers {
    return new Transfers(
      this.stands.paced(pace),
      this.to,
      Float64Array.from(this.cost, (c) => c * pace),
      this.start,
    );
  }

  /** `(stop, seconds)` walked to from stop `i` within `limit`, like
   * `Transfers.near`. Empty off the table, which a journey search reads as no
   * walk rather than turning into an error. */
  near(i: number, limit: number): [number, number][] {
    if (i < 0 || i + 1 >= this.start.length) return [];
    const out: [number, number][] = [];
    for (let k = this.start[i]!; k < this.start[i + 1]!; k++) {
      const t = this.cost[k]!;
      if (t <= limit) out.push([this.to[k]!, t]);
    }
    return out;
  }
}

/** Where points step onto the footpaths, as arrays: the bundle's `at`
 * (`Stands` in `commuterlviv/walk.py`). */
export class Stands {
  constructor(
    readonly lat: Float64Array,
    readonly lon: Float64Array,
    readonly u: Int32Array,
    readonly v: Int32Array,
    readonly t: Float64Array,
    readonly edge: Float64Array,
    readonly off: Float64Array,
  ) {}

  static fromBundle(j: {
    lat: number[];
    lon: number[];
    u: number[];
    v: number[];
    t: number[];
    edge: number[];
    off: number[];
  }): Stands {
    return new Stands(
      Float64Array.from(j.lat),
      Float64Array.from(j.lon),
      Int32Array.from(j.u),
      Int32Array.from(j.v),
      Float64Array.from(j.t),
      Float64Array.from(j.edge),
      Float64Array.from(j.off),
    );
  }

  /** Each point stood on `walk`: -1 in `u` off the graph */
  static stand(walk: Walk, points: [number, number][], within = 150.0): Stands {
    const n = points.length;
    const lat = new Float64Array(n);
    const lon = new Float64Array(n);
    const u = new Int32Array(n);
    const v = new Int32Array(n);
    const t = new Float64Array(n);
    const edge = new Float64Array(n);
    const off = new Float64Array(n);
    points.forEach(([pLat, pLon], i) => {
      const s = walk.attach(pLat, pLon, within);
      lat[i] = pLat;
      lon[i] = pLon;
      u[i] = s?.u ?? -1;
      v[i] = s?.v ?? -1;
      t[i] = s?.t ?? 0;
      edge[i] = s?.edge ?? 0;
      off[i] = s?.off ?? 0;
    });
    return new Stands(lat, lon, u, v, t, edge, off);
  }

  get length(): number {
    return this.u.length;
  }

  /** The same points for somebody walking `pace` times as long */
  paced(pace: number): Stands {
    const edge = Float64Array.from(this.edge, (e) => e * pace);
    const off = Float64Array.from(this.off, (o) => o * pace);
    return new Stands(this.lat, this.lon, this.u, this.v, this.t, edge, off);
  }

  /** Seconds to each point, from a `Walk.reach` that started at `spot`:
   * through whichever end of its edge is nearer, or along the edge itself
   * when it is the spot's own. Infinity off the graph and out of reach.
   * Mirrors `Stands.read`. */
  read(seen: Float64Array, spot: Spot | null): Float64Array {
    const out = new Float64Array(this.length).fill(Infinity);
    for (let i = 0; i < this.length; i++) {
      if (this.u[i]! < 0) continue;
      const a = this.u[i]! < seen.length ? seen[this.u[i]!]! : Infinity;
      const b = this.v[i]! < seen.length ? seen[this.v[i]!]! : Infinity;
      let best = Math.min(a + this.off[i]! + this.edge[i]! * this.t[i]!, b + this.off[i]! + this.edge[i]! * (1 - this.t[i]!));
      if (
        spot !== null &&
        ((this.u[i] === spot.u && this.v[i] === spot.v) || (this.u[i] === spot.v && this.v[i] === spot.u))
      ) {
        // Along the shared edge itself, which the graph cannot see:
        // `Spot.along`, with the reach's start as self.
        const tp = this.u[i] === spot.u ? this.t[i]! : 1 - this.t[i]!;
        const along = spot.off + this.off[i]! + spot.edge * Math.abs(spot.t - tp);
        if (along < best) best = along;
      }
      out[i] = best;
    }
    return out;
  }
}

/** A reach read at the stops: stop -> seconds. Mirrors
 * `plan/transfers.py::_at_stops`. */
export function atStops(
  seen: Float64Array,
  stands: Stands,
  limit: number,
  spot: Spot | null = null,
): Map<number, number> {
  const t = stands.read(seen, spot);
  const out = new Map<number, number>();
  for (let i = 0; i < t.length; i++) {
    if (t[i]! <= limit) out.set(i, t[i]!);
  }
  return out;
}
