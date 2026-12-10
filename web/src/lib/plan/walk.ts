/** The city on foot: the offline footpath graph, and the shortest walks on it.
 * A TypeScript port of `Walk`/`Spot` in `commuterlviv/walk.py` (and
 * `mobile/lib/src/walk.dart`): the bundle carries the graph with Tobler
 * slopes already bent into `secs`, so this holds no elevation and no hill
 * function. Pure logic, no I/O.
 *
 * Only `reach` is needed for planning; `path` is skipped, the app draws
 * scheduled walks straight.
 */

import { Stands } from "./transfers";

/** Metres per degree of latitude */
export const LAT_M = 111320.0;

/** Metres per second on the level, unhurried */
export const SPEED = 1.25;

/** Grid cell in degrees, about 200 m */
const CELL = 0.002;

/** Equirectangular distance in metres, exact enough over a city block. The
 * cosine of the mean latitude; the coordinates themselves stay in degrees. */
export function metres(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const k = Math.cos(((lat1 + lat2) / 2) * (Math.PI / 180));
  const dLat = (lat2 - lat1) * LAT_M;
  const dLon = (lon2 - lon1) * LAT_M * k;
  return Math.sqrt(dLat * dLat + dLon * dLon);
}

function orient(
  px: number,
  py: number,
  qx: number,
  qy: number,
  rx: number,
  ry: number,
): number {
  return (qx - px) * (ry - py) - (qy - py) * (rx - px);
}

/** Where a point steps onto the footpaths: `t` of the way along the edge
 * from node `u` to node `v` that `edge` seconds walk, `off` seconds of walking
 * from the point. */
export class Spot {
  constructor(
    readonly lat: number,
    readonly lon: number,
    readonly u: number,
    readonly v: number,
    /** How far along the edge from `u` to `v`, 0 to 1 */
    readonly t: number,
    /** Seconds walking the whole edge, and from the point to it */
    readonly edge: number,
    readonly off: number,
  ) {}

  /** Each end of the edge, with the seconds walked getting there from the
   * point. */
  ends(): [number, number][] {
    return [
      [this.u, this.off + this.edge * this.t],
      [this.v, this.off + this.edge * (1 - this.t)],
    ];
  }

  /** Seconds from this spot's point to the other's along their shared edge,
   * which the graph cannot see, or infinity on different edges. */
  along(other: Spot): number {
    if (!((this.u === other.u && this.v === other.v) || (this.u === other.v && this.v === other.u))) {
      return Infinity;
    }
    const t2 = other.u === this.u ? other.t : 1 - other.t;
    return this.off + other.off + this.edge * Math.abs(this.t - t2);
  }
}

/** A small binary heap of (distance, node) pairs, so `reach` needs no new
 * dependency. */
class Heap {
  private dists: number[] = [];
  private nodes: number[] = [];

  get isEmpty(): boolean {
    return this.dists.length === 0;
  }

  push(d: number, n: number): void {
    this.dists.push(d);
    this.nodes.push(n);
    let i = this.dists.length - 1;
    while (i > 0) {
      const parent = (i - 1) >> 1;
      if (this.dists[parent]! <= this.dists[i]!) break;
      this.swap(parent, i);
      i = parent;
    }
  }

  pop(): [number, number] {
    const top: [number, number] = [this.dists[0]!, this.nodes[0]!];
    const lastD = this.dists.pop()!;
    if (this.nodes.length > 1) {
      const lastN = this.nodes.pop()!;
      this.dists[0] = lastD;
      this.nodes[0] = lastN;
      let i = 0;
      for (;;) {
        const left = 2 * i + 1;
        const right = left + 1;
        let next = i;
        if (left < this.dists.length && this.dists[left]! < this.dists[next]!) next = left;
        if (right < this.dists.length && this.dists[right]! < this.dists[next]!) next = right;
        if (next === i) break;
        this.swap(i, next);
        i = next;
      }
    } else {
      this.nodes.pop();
    }
    return top;
  }

  private swap(a: number, b: number): void {
    [this.dists[a], this.dists[b]] = [this.dists[b]!, this.dists[a]!];
    [this.nodes[a], this.nodes[b]] = [this.nodes[b]!, this.nodes[a]!];
  }
}

/** A footpath graph, and the walks that start anywhere on it. */
export class Walk {
  readonly lat: Float64Array;
  readonly lon: Float64Array;
  /** Neighbours of node `i` are `to[start[i] .. start[i + 1]]` */
  readonly to: Int32Array;
  readonly start: Int32Array;
  /** Seconds walking each directed edge: metres at `SPEED` on the level, bent
   * by Tobler slopes in the bundle. */
  readonly secs: Float64Array;
  /** The segments a walk cannot step over, as (lat1, lon1, lat2, lon2) */
  readonly wall: Float64Array;
  /** How many times as long somebody walks: scales `secs` and `flat` */
  readonly pace: number;

  private readonly grid = new Map<string, number[]>();
  private readonly wgrid = new Map<string, number[]>();

  constructor(
    lat: ArrayLike<number>,
    lon: ArrayLike<number>,
    to: ArrayLike<number>,
    secs: ArrayLike<number>,
    start: ArrayLike<number>,
    wall: ArrayLike<number> = [],
    pace = 1.0,
    /** Prebuilt grids to share with a paced copy instead of rebuilding */
    grids?: { grid: Map<string, number[]>; wgrid: Map<string, number[]> },
  ) {
    this.lat = Float64Array.from(lat);
    this.lon = Float64Array.from(lon);
    this.to = Int32Array.from(to);
    this.secs = Float64Array.from(secs);
    this.start = Int32Array.from(start);
    this.wall = Float64Array.from(wall);
    this.pace = pace;
    if (grids) {
      this.grid = grids.grid;
      this.wgrid = grids.wgrid;
      return;
    }
    // Only the largest connected piece is ever stood on: a plaza mapped
    // apart from its streets is a nearest edge that leads nowhere.
    const onMain = mainComponent(this.lat.length, this.to, this.start);
    for (let i = 0; i < this.lat.length; i++) {
      if (!onMain[i]) continue;
      const key = `${Math.trunc(this.lat[i]! / CELL)},${Math.trunc(this.lon[i]! / CELL)}`;
      pushTo(this.grid, key, i);
    }
    const nwalls = this.wall.length / 4;
    for (let i = 0; i < nwalls; i++) {
      const aLat = this.wall[4 * i]!;
      const aLon = this.wall[4 * i + 1]!;
      const bLat = this.wall[4 * i + 2]!;
      const bLon = this.wall[4 * i + 3]!;
      const y0 = Math.trunc(Math.min(aLat, bLat) / CELL);
      const y1 = Math.trunc(Math.max(aLat, bLat) / CELL);
      const x0 = Math.trunc(Math.min(aLon, bLon) / CELL);
      const x1 = Math.trunc(Math.max(aLon, bLon) / CELL);
      for (let y = y0; y <= y1; y++) {
        for (let x = x0; x <= x1; x++) {
          pushTo(this.wgrid, `${y},${x}`, i);
        }
      }
    }
  }

  /** The bundle's `walk` map. */
  static fromBundle(j: {
    lat: number[];
    lon: number[];
    to: number[];
    secs: number[];
    start: number[];
    wall: number[][];
  }): Walk {
    return new Walk(
      j.lat,
      j.lon,
      j.to,
      j.secs,
      j.start,
      j.wall.flatMap((s) => s),
    );
  }

  /** The graph for somebody walking `pace` times as long */
  paced(pace: number): Walk {
    const secs = Float64Array.from(this.secs, (s) => s * pace);
    const out = new Walk(this.lat, this.lon, this.to, secs, this.start, this.wall, pace * this.pace, {
      grid: this.grid,
      wgrid: this.wgrid,
    });
    return out;
  }

  /** Seconds to walk `m` metres on the level */
  flat(m: number): number {
    return (m / SPEED) * this.pace;
  }

  /** Every node within `within` metres, nearest first; empty means the point
   * is off the graph. */
  near(lat: number, lon: number, within = 150.0): [number, number][] {
    const r = Math.trunc(within / (CELL * LAT_M)) + 1;
    const cy = Math.trunc(lat / CELL);
    const cx = Math.trunc(lon / CELL);
    const found: [number, number][] = [];
    for (let y = cy - r; y <= cy + r; y++) {
      for (let x = cx - r; x <= cx + r; x++) {
        for (const i of this.grid.get(`${y},${x}`) ?? []) {
          const d = metres(lat, lon, this.lat[i]!, this.lon[i]!);
          if (d <= within) found.push([d, i]);
        }
      }
    }
    found.sort((a, b) => (a[0] === b[0] ? a[1] - b[1] : a[0] - b[0]));
    return found;
  }

  /** Whether the straight line from `a` to `b` crosses one of `walls`
   * (flat `(lat1, lon1, lat2, lon2)` quads). A line that only touches an end
   * does not: joining along a pavement beside a fence is still clear. */
  crossed(walls: Float64Array, a: [number, number], b: [number, number]): boolean {
    const nwalls = walls.length / 4;
    for (let i = 0; i < nwalls; i++) {
      const d1 = orient(a[0], a[1], b[0], b[1], walls[4 * i]!, walls[4 * i + 1]!);
      const d2 = orient(a[0], a[1], b[0], b[1], walls[4 * i + 2]!, walls[4 * i + 3]!);
      const d3 = orient(walls[4 * i]!, walls[4 * i + 1]!, walls[4 * i + 2]!, walls[4 * i + 3]!, a[0], a[1]);
      const d4 = orient(walls[4 * i]!, walls[4 * i + 1]!, walls[4 * i + 2]!, walls[4 * i + 3]!, b[0], b[1]);
      if (
        ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
        ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
      ) {
        return true;
      }
    }
    return false;
  }

  /** The nearest point on any edge of a node within `within` metres, or null
   * off the graph. Only that one, and straight to it: joining a point to
   * every node in reach would cut across the block to any of them. A join
   * that would step over a wall is passed over for the nearest one that does
   * not. */
  attach(lat: number, lon: number, within = 150.0): Spot | null {
    const nearNodes = this.near(lat, lon, within);
    if (nearNodes.length === 0) return null;
    // Every directed edge out of a node in reach, in nearest-node order.
    const us: number[] = [];
    const vs: number[] = [];
    const es: number[] = [];
    for (const [, node] of nearNodes) {
      for (let e = this.start[node]!; e < this.start[node + 1]!; e++) {
        us.push(node);
        vs.push(this.to[e]!);
        es.push(e);
      }
    }
    const k = LAT_M * Math.cos((lat * Math.PI) / 180);
    const ts = new Array<number>(us.length);
    const dists = new Array<number>(us.length);
    for (let i = 0; i < us.length; i++) {
      const ux = (this.lon[us[i]!]! - lon) * k;
      const uy = (this.lat[us[i]!]! - lat) * LAT_M;
      const dx = (this.lon[vs[i]!]! - lon) * k - ux;
      const dy = (this.lat[vs[i]!]! - lat) * LAT_M - uy;
      const t = Math.min(1, Math.max(0, (-(ux * dx + uy * dy) / Math.max(dx * dx + dy * dy, 1e-9))));
      ts[i] = t;
      const ex = ux + t * dx;
      const ey = uy + t * dy;
      dists[i] = Math.sqrt(ex * ex + ey * ey);
    }
    const walls = this.walls(lat, lon, within);
    // Nearest first; ties keep the lower edge, like the stable argsort.
    const order = us.map((_, i) => i);
    order.sort((a, b) => (dists[a] === dists[b] ? a - b : dists[a]! - dists[b]!));
    let pick = -1;
    for (const i of order) {
      const on: [number, number] = [
        this.lat[us[i]!]! + ts[i]! * (this.lat[vs[i]!]! - this.lat[us[i]!]!),
        this.lon[us[i]!]! + ts[i]! * (this.lon[vs[i]!]! - this.lon[us[i]!]!),
      ];
      if (!this.crossed(walls, [lat, lon], on)) {
        pick = i;
        break;
      }
    }
    // A yard fenced all round, with no gate drawn: the nearest edge, as
    // before the walls were known.
    if (pick === -1) pick = order[0]!;
    const u = us[pick]!;
    const v = vs[pick]!;
    const f = ts[pick]!;
    const on: [number, number] = [
      this.lat[u]! + f * (this.lat[v]! - this.lat[u]!),
      this.lon[u]! + f * (this.lon[v]! - this.lon[u]!),
    ];
    return new Spot(on[0], on[1], u, v, f, this.secs[es[pick]!]!, this.flat(metres(lat, lon, on[0], on[1])));
  }

  /** `attach` for each of many points, as `Stands` */
  stands(points: [number, number][], within = 150.0): Stands {
    return Stands.stand(this, points, within);
  }

  /** Seconds of walking from the nearest source to every node, infinity past
   * `limit`. `sources` are (node, seconds already spent) pairs. */
  reach(sources: [number, number][], limit: number): Float64Array {
    return this.reachPrev(sources, limit).seen;
  }

  /** `reach`, with each node's predecessor on its shortest walk too: past the
   * last node for a source's own start, -1 where no walk within `limit`
   * reaches. */
  reachPrev(sources: [number, number][], limit: number): { seen: Float64Array; prev: Int32Array } {
    const n = this.lat.length;
    const seen = new Float64Array(n).fill(Infinity);
    const prev = new Int32Array(n).fill(-1);
    // One extra node with an edge to each source, as long as the walk
    // already spent getting there, starts them all in one search.
    const head = new Map<number, number>();
    for (const [node, spent] of sources) {
      const keep = head.get(node);
      if (keep === undefined || spent < keep) head.set(node, spent);
    }
    const heap = new Heap();
    for (const [node, spent] of head) {
      if (spent < seen[node]!) {
        seen[node] = spent;
        prev[node] = n;
        heap.push(spent, node);
      }
    }
    while (!heap.isEmpty) {
      const [d, u] = heap.pop();
      if (d !== seen[u] || d > limit) continue;
      for (let e = this.start[u]!; e < this.start[u + 1]!; e++) {
        const nd = d + this.secs[e]!;
        if (nd < seen[this.to[e]!]!) {
          seen[this.to[e]!] = nd;
          prev[this.to[e]!] = u;
          heap.push(nd, this.to[e]!);
        }
      }
    }
    for (let i = 0; i < n; i++) {
      if (seen[i]! > limit) {
        seen[i] = Infinity;
        prev[i] = -1;
      }
    }
    return { seen, prev };
  }

  /** The wall segments around a point, close enough to block a join */
  private walls(lat: number, lon: number, within: number): Float64Array {
    if (this.wall.length === 0) return this.wall;
    // A cell is narrower east to west than north to south, so a join up to
    // `within` long needs more cells across than along.
    const across = CELL * LAT_M * Math.cos((lat * Math.PI) / 180);
    const r = Math.trunc(within / Math.min(CELL * LAT_M, across)) + 1;
    const cy = Math.trunc(lat / CELL);
    const cx = Math.trunc(lon / CELL);
    const found = new Set<number>();
    for (let y = cy - r; y <= cy + r; y++) {
      for (let x = cx - r; x <= cx + r; x++) {
        for (const i of this.wgrid.get(`${y},${x}`) ?? []) found.add(i);
      }
    }
    const order = [...found].sort((a, b) => a - b);
    const out = new Float64Array(order.length * 4);
    order.forEach((w, k) => {
      out[4 * k] = this.wall[4 * w]!;
      out[4 * k + 1] = this.wall[4 * w + 1]!;
      out[4 * k + 2] = this.wall[4 * w + 2]!;
      out[4 * k + 3] = this.wall[4 * w + 3]!;
    });
    return out;
  }
}

/** Which nodes are on the largest connected piece of the graph */
function mainComponent(n: number, to: Int32Array, start: Int32Array): boolean[] {
  const root = Array.from({ length: n }, (_, i) => i);
  const find = (x: number): number => {
    while (root[x] !== x) {
      root[x] = root[root[x]!]!;
      x = root[x]!;
    }
    return x;
  };
  for (let u = 0; u < n; u++) {
    for (let e = start[u]!; e < start[u + 1]!; e++) {
      root[find(u)] = find(to[e]!);
    }
  }
  const size = new Map<number, number>();
  for (let i = 0; i < n; i++) {
    const r = find(i);
    size.set(r, (size.get(r) ?? 0) + 1);
  }
  let best = -1;
  let bestSize = -1;
  for (const [r, s] of size) {
    if (s > bestSize || (s === bestSize && r < best)) {
      best = r;
      bestSize = s;
    }
  }
  return Array.from({ length: n }, (_, i) => find(i) === best);
}

function pushTo(map: Map<string, number[]>, key: string, i: number): void {
  const got = map.get(key);
  if (got) got.push(i);
  else map.set(key, [i]);
}
