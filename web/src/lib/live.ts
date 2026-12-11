import { BASE, catalogTag } from "./api";
import { searchMode } from "./mode";
import type { Snapshot } from "./snapshot";
import type { Arrival } from "./types";
import { decode, DELTA, SNAPSHOT } from "./wire";

/** Milliseconds a vehicle takes to slide to its new position. Positions arrive
 * every 5 s, so this must stay well under that. */
const EASE = 1200;

/** The text frames worth reading; everything else on the socket is binary */
type Message =
  | { type: "hello"; catalog?: string; quiet?: boolean }
  | { type: "quiet"; quiet: boolean }
  | { type: "arrivals"; t: number; stops: Record<string, Arrival[]> };

type Vehicle = {
  route: number;
  flags: number;
  lat0: number;
  lon0: number;
  lat1: number;
  lon1: number;
  h0: number;
  h1: number;
  t0: number;
};

export type Connection = "connecting" | "live" | "offline";

/** Everything arriving over the socket. Positions are deliberately outside
 * React state: React subscribes only to the connection, the arrivals and the
 * vehicle count, never to a position frame. */
export class Live {
  /** `renewed` is called when the service has moved to a catalog other than
   * the one this page holds: every route and stop index it has is stale */
  constructor(private readonly renewed: () => void) {}

  readonly vehicles = new Map<number, Vehicle>();
  arrivals: Record<string, Arrival[]> = {};
  /** On the `performance.now()` clock: until when a vehicle is still easing to
   *  its last report, so whoever draws them knows to keep drawing */
  easingUntil = 0;
  arrivalsAt = 0;
  connection: Connection = "connecting";
  /** Too few vehicles report for the trips the timetable has running - during
   * an air raid alert, say, or when the feed fails. Unknown while the socket is
   * down, so false then */
  quiet = false;

  private ws: WebSocket | null = null;
  private routes: number[] = [];
  private stops: number[] = [];
  /** The private snapshot last applied, so watching another route refills the
   *  map without waiting for the next poll */
  private held: Snapshot | null = null;
  private backoff = 500;
  private timer: ReturnType<typeof setTimeout> | undefined;
  private closed = false;
  private listeners = new Set<() => void>();
  private movers = new Set<() => void>();
  private snapshot = {
    connection: "connecting" as Connection,
    arrivalsAt: 0,
    count: 0,
    quiet: false,
  };

  subscribe = (fn: () => void) => {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  };

  /** Called on every position frame, which React never hears of */
  onMove = (fn: () => void) => {
    this.movers.add(fn);
    return () => this.movers.delete(fn);
  };

  /** A stable object per meaningful change: `useSyncExternalStore` tears if a
   * new object is returned on every call. */
  getSnapshot = () => this.snapshot;

  private changed() {
    this.snapshot = {
      connection: this.connection,
      arrivalsAt: this.arrivalsAt,
      count: this.vehicles.size,
      quiet: this.quiet,
    };
    for (const fn of this.listeners) fn();
  }

  open() {
    this.closed = false;
    this.connect();
  }

  close() {
    this.closed = true;
    clearTimeout(this.timer);
    this.ws?.close();
    this.ws = null;
  }

  setRoutes(routes: number[]) {
    this.routes = routes;
    this.vehicles.clear();
    // No socket in private mode to send the filter to: the whole city is
    // held, so refilter what the last poll brought
    if (this.held !== null) {
      this.fillVehicles(this.held, performance.now());
      this.changed();
      return;
    }
    this.send({ type: "routes", routes });
    this.changed();
  }

  setStops(stops: number[]) {
    this.stops = stops;
    this.send({ type: "stops", stops });
  }

  private send(msg: unknown) {
    if (this.ws?.readyState === WebSocket.OPEN) this.ws.send(JSON.stringify(msg));
  }

  private connect() {
    // Private mode sends no watch: the socket would name the lines followed
    if (searchMode() === "private") {
      this.connection = "offline";
      this.changed();
      return;
    }
    const url = new URL(BASE + "/ws", location.href);
    url.protocol = url.protocol === "https:" ? "wss:" : "ws:";
    const ws = new WebSocket(url);
    ws.binaryType = "arraybuffer";
    this.ws = ws;

    ws.onopen = () => {
      this.backoff = 500;
      this.connection = "live";
      this.changed();
    };
    ws.onmessage = (e) => {
      if (typeof e.data === "string") this.text(e.data);
      else this.frame(e.data as ArrayBuffer);
    };
    ws.onclose = () => {
      if (this.ws !== ws) return;
      this.ws = null;
      this.connection = this.closed ? "offline" : "connecting";
      this.quiet = false;
      this.changed();
      if (!this.closed) {
        this.timer = setTimeout(() => this.connect(), this.backoff);
        this.backoff = Math.min(this.backoff * 2, 15000);
      }
    };
    ws.onerror = () => ws.close();
  }

  private text(raw: string) {
    let msg: Message;
    try {
      msg = JSON.parse(raw) as Message;
    } catch {
      return;
    }
    if (msg.type === "hello") {
      // the filters are indexes into the held catalog, so they wait for the
      // hello to say the service still numbers by it
      const held = catalogTag();
      if (msg.catalog && held && msg.catalog !== held) {
        this.renewed();
        return;
      }
      this.send({ type: "routes", routes: this.routes });
      if (this.stops.length) this.send({ type: "stops", stops: this.stops });
      this.quiet = msg.quiet ?? false;
      this.changed();
    } else if (msg.type === "quiet") {
      this.quiet = msg.quiet;
      this.changed();
    } else if (msg.type === "arrivals") {
      this.arrivals = msg.stops;
      this.arrivalsAt = msg.t;
      this.changed();
    }
  }

  private frame(buf: ArrayBuffer) {
    const f = decode(buf);
    const now = performance.now();
    if (f.kind === SNAPSHOT) this.vehicles.clear();
    for (let i = 0; i < f.n; i++) {
      const id = f.ids[i]!;
      const lat = f.lats[i]!;
      const lon = f.lons[i]!;
      const h = f.headings[i]!;
      const had = this.vehicles.get(id);
      if (had) {
        const [lat0, lon0, h0] = sample(had, now);
        had.lat0 = lat0;
        had.lon0 = lon0;
        had.h0 = h0;
        had.lat1 = lat;
        had.lon1 = lon;
        had.h1 = h;
        had.t0 = now;
        had.route = f.routes[i]!;
        had.flags = f.flags[i]!;
      } else {
        this.vehicles.set(id, {
          route: f.routes[i]!,
          flags: f.flags[i]!,
          lat0: lat,
          lon0: lon,
          lat1: lat,
          lon1: lon,
          h0: h,
          h1: h,
          t0: now,
        });
      }
    }
    if (f.kind === DELTA) for (const id of f.gone) this.vehicles.delete(id);
    this.easingUntil = now + EASE;
    for (const fn of this.movers) fn();
    if (f.kind === SNAPSHOT || f.gone.length) this.changed();
  }

  /** A private poll's snapshot, in place of a socket frame: the vehicles held
   *  steady where the epoch put them, the arrivals at epoch plus offset, only
   *  the watched routes drawn. A 304 brings nothing, so the current data
   *  stays. */
  applySnapshot(snap: Snapshot) {
    // A catalog the page does not hold numbers the indexes by, as on hello
    const held = catalogTag();
    if (snap.tag && held && snap.tag !== held) {
      this.renewed();
      return;
    }
    this.held = snap;
    const now = performance.now();
    this.fillVehicles(snap, now);
    const stops: Record<string, Arrival[]> = {};
    for (const [stop, list] of snap.arrivals) stops[String(stop)] = list;
    this.arrivals = stops;
    this.arrivalsAt = snap.epoch;
    this.connection = "live";
    // Steady, not eased: every vehicle starts and ends where it was reported
    this.easingUntil = now;
    for (const fn of this.movers) fn();
    this.changed();
  }

  /** A private poll failed: say so, keep the last snapshot for the retry */
  markOffline() {
    this.connection = "offline";
    this.changed();
  }

  /** The snapshot's vehicles on the watched routes, each standing where the
   *  epoch put it, stamped with the arrival wall clock */
  private fillVehicles(snap: Snapshot, now: number) {
    const keep = new Set(this.routes);
    this.vehicles.clear();
    const v = snap.vehicles;
    for (let i = 0; i < v.n; i++) {
      const route = v.routes[i]!;
      if (!keep.has(route)) continue;
      const lat = v.lats[i]!;
      const lon = v.lons[i]!;
      const h = v.headings[i]!;
      this.vehicles.set(v.ids[i]!, {
        route,
        flags: v.flags[i]!,
        lat0: lat,
        lon0: lon,
        lat1: lat,
        lon1: lon,
        h0: h,
        h1: h,
        t0: now,
      });
    }
  }
}

/** Where a vehicle is at `now`, between the last two reports. `now` is on the
 * clock reports are stamped with (`performance.now()`), passed in when one
 * frame samples many. Heading takes the short way round, so turning past north
 * does not spin the wrong way. */
export function sample(v: Vehicle, now = performance.now()): [number, number, number] {
  const k = Math.min(1, (now - v.t0) / EASE);
  const e = k * (2 - k); // ease-out
  const dh = ((v.h1 - v.h0 + 540) % 360) - 180;
  return [v.lat0 + (v.lat1 - v.lat0) * e, v.lon0 + (v.lon1 - v.lon0) * e, v.h0 + dh * e];
}

export type { Vehicle };
