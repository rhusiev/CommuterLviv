/** Reader for the anonymous live snapshot. Mirrors
 * `commuterlviv/live/snapshot.py` the way `wire.ts` mirrors `wire.py`: the
 * magic, version and layout below must stay identical to it. Positions decode
 * on the same box as a frame, so its constants are reused, not repeated.
 *
 * Layout, all little-endian: magic `CLVL` (4 bytes), version u8, epoch u32
 * (unix seconds), catalog tag length u8 plus tag bytes, vehicle count u16,
 * stop count u16, then the `wire.ROW` rows, 10 bytes each, then per stop with
 * rows: stop u16, n u8, then n rows of route u16, veh u16, t offset u16
 * (seconds past the epoch) and flags u8 (bit 0 planned, bit 1 low floor,
 * bit 2 stuck, bit 3 silent, bit 4 ends the trip). */

import type { Arrival } from "./types";
import { DLAT, DLON, LAT0, LON0, SCALE } from "./wire";

export const SNAPSHOT_MAGIC = "CLVL";
export const SNAPSHOT_VERSION = 1;

/** Arrival flag bits, as `snapshot.py` writes them */
export const PLANNED_FLAG = 1;
export const SNAPSHOT_LOW_FLOOR_FLAG = 2;
export const SNAPSHOT_STUCK_FLAG = 4;
export const SNAPSHOT_SILENT_FLAG = 8;
export const SNAPSHOT_ENDS_FLAG = 16;

const HEAD = 9; // magic 4, version 1, epoch u32
const COUNTS = 4; // vehicle count u16, stop count u16
const VEHICLE_ROW = 10; // id u16, route u16, x u16, y u16, heading u8, flags u8
const STOP_HEAD = 3; // stop u16, n u8
const ARRIVAL_ROW = 7; // route u16, veh u16, t offset u16, flags u8

export type SnapshotVehicles = {
  n: number;
  ids: Uint16Array;
  routes: Uint16Array;
  lats: Float64Array;
  lons: Float64Array;
  headings: Float32Array;
  flags: Uint8Array;
};

export type Snapshot = {
  /** Unix seconds the body was serialised for */
  epoch: number;
  /** The catalog's ETag, so a client knows which city the indexes refer to */
  tag: string;
  vehicles: SnapshotVehicles;
  /** Arrivals by catalog stop index, soonest first */
  arrivals: Map<number, Arrival[]>;
};

export function decodeSnapshot(buf: ArrayBuffer): Snapshot {
  const v = new DataView(buf);
  const end = (at: number, need: number, what: string) => {
    if (at + need > buf.byteLength)
      throw new Error(`snapshot ends in the ${what}: ${at + need} past ${buf.byteLength}`);
  };
  end(0, HEAD, "header");
  let magic = "";
  for (let i = 0; i < 4; i++) magic += String.fromCharCode(v.getUint8(i));
  if (magic !== SNAPSHOT_MAGIC)
    throw new Error(`snapshot magic ${JSON.stringify(magic)}, expected ${JSON.stringify(SNAPSHOT_MAGIC)}`);
  const version = v.getUint8(4);
  if (version !== SNAPSHOT_VERSION)
    throw new Error(`snapshot version ${version}, expected ${SNAPSHOT_VERSION}`);
  const epoch = v.getUint32(5, true);
  const tagLen = v.getUint8(HEAD);
  end(HEAD + 1, tagLen, "catalog tag");
  const tag = String.fromCharCode(...new Uint8Array(buf, HEAD + 1, tagLen));
  let at = HEAD + 1 + tagLen;
  end(at, COUNTS, "counts");
  const nVeh = v.getUint16(at, true);
  const nStops = v.getUint16(at + 2, true);
  at += COUNTS;

  const ids = new Uint16Array(nVeh);
  const routes = new Uint16Array(nVeh);
  // Doubles, as in `wire.ts`: near 50 degrees a float32 steps wider than the
  // wire quantum
  const lats = new Float64Array(nVeh);
  const lons = new Float64Array(nVeh);
  const headings = new Float32Array(nVeh);
  const flags = new Uint8Array(nVeh);
  end(at, nVeh * VEHICLE_ROW, "vehicles");
  for (let i = 0; i < nVeh; i++) {
    const o = at + i * VEHICLE_ROW;
    ids[i] = v.getUint16(o, true);
    routes[i] = v.getUint16(o + 2, true);
    lons[i] = LON0 + (v.getUint16(o + 4, true) / SCALE) * DLON;
    lats[i] = LAT0 + (v.getUint16(o + 6, true) / SCALE) * DLAT;
    headings[i] = (v.getUint8(o + 8) * 360) / 256;
    flags[i] = v.getUint8(o + 9);
  }
  at += nVeh * VEHICLE_ROW;

  const arrivals = new Map<number, Arrival[]>();
  for (let s = 0; s < nStops; s++) {
    end(at, STOP_HEAD, "stop head");
    const stop = v.getUint16(at, true);
    const n = v.getUint8(at + 2);
    at += STOP_HEAD;
    end(at, n * ARRIVAL_ROW, "stop rows");
    const list: Arrival[] = [];
    for (let i = 0; i < n; i++) {
      const o = at + i * ARRIVAL_ROW;
      const f = v.getUint8(o + 6);
      const row: Arrival = {
        route: v.getUint16(o, true),
        veh: v.getUint16(o + 2, true),
        t: epoch + v.getUint16(o + 4, true),
      };
      if (f & PLANNED_FLAG) row.planned = true;
      if (f & SNAPSHOT_ENDS_FLAG) row.ends = true;
      if (f & SNAPSHOT_LOW_FLOOR_FLAG) row.low_floor = true;
      if (f & SNAPSHOT_STUCK_FLAG) row.doubt = "stuck";
      else if (f & SNAPSHOT_SILENT_FLAG) row.doubt = "silent";
      list.push(row);
    }
    at += n * ARRIVAL_ROW;
    arrivals.set(stop, list);
  }
  if (at !== buf.byteLength)
    throw new Error(`snapshot has ${buf.byteLength - at} trailing bytes`);
  return { epoch, tag, vehicles: { n: nVeh, ids, routes, lats, lons, headings, flags }, arrivals };
}
