/** The snapshot decoder against a body laid out exactly as
 * `commuterlviv/live/snapshot.py` writes it, and `Live.applySnapshot` on top
 * of it. The body is built by hand here, not by the decoder itself. */

import { readFileSync } from "node:fs";
import { describe, expect, test, vi } from "vitest";
import { ApiError, api, catalog } from "./api";
import { Live } from "./live";
import { decodeSnapshot } from "./snapshot";

const EPOCH = 1760000000;
const TAG = 'W/"7-1234"';

/** The encodable box, as `wire.py` fixes it */
const LAT0 = 49.7;
const LON0 = 23.85;
const DLAT = 0.3;
const DLON = 0.45;
const SCALE = 65535;

/** Half a metre is the quantum, so equality is to five decimal places */
const TOLERANCE = 1e-5;

type VehRow = { id: number; route: number; lon: number; lat: number; heading: number; flags: number };
type ArrRow = { route: number; veh: number; off: number; flags: number };

const VEHICLES: VehRow[] = [
  { id: 7, route: 3, lon: 24.05, lat: 49.84, heading: 90, flags: 2 },
  { id: 9, route: 5, lon: 23.9, lat: 49.76, heading: 180, flags: 0 },
];

const STOPS: { stop: number; rows: ArrRow[] }[] = [
  {
    stop: 4,
    rows: [
      // planned and low floor
      { route: 3, veh: 7, off: 120, flags: 3 },
      // stuck
      { route: 5, veh: 9, off: 300, flags: 4 },
    ],
  },
  {
    stop: 11,
    rows: [
      // silent
      { route: 3, veh: 7, off: 60, flags: 8 },
      // ends its trip here
      { route: 5, veh: 9, off: 90, flags: 16 },
    ],
  },
];

function body(): ArrayBuffer {
  const tag = new TextEncoder().encode(TAG);
  const len =
    9 + 1 + tag.length + 4 + VEHICLES.length * 10 +
    STOPS.reduce((n, s) => n + 3 + s.rows.length * 7, 0);
  const buf = new ArrayBuffer(len);
  const v = new DataView(buf);
  for (const [i, c] of ["C", "L", "V", "L"].entries()) v.setUint8(i, c.charCodeAt(0));
  v.setUint8(4, 1);
  v.setUint32(5, EPOCH, true);
  v.setUint8(9, tag.length);
  new Uint8Array(buf, 10, tag.length).set(tag);
  let at = 10 + tag.length;
  v.setUint16(at, VEHICLES.length, true);
  v.setUint16(at + 2, STOPS.length, true);
  at += 4;
  for (const veh of VEHICLES) {
    v.setUint16(at, veh.id, true);
    v.setUint16(at + 2, veh.route, true);
    v.setUint16(at + 4, Math.round(((veh.lon - LON0) / DLON) * SCALE), true);
    v.setUint16(at + 6, Math.round(((veh.lat - LAT0) / DLAT) * SCALE), true);
    v.setUint8(at + 8, Math.round((veh.heading * 256) / 360) % 256);
    v.setUint8(at + 9, veh.flags);
    at += 10;
  }
  for (const s of STOPS) {
    v.setUint16(at, s.stop, true);
    v.setUint8(at + 2, s.rows.length);
    at += 3;
    for (const r of s.rows) {
      v.setUint16(at, r.route, true);
      v.setUint16(at + 2, r.veh, true);
      v.setUint16(at + 4, r.off, true);
      v.setUint8(at + 6, r.flags);
      at += 7;
    }
  }
  return buf;
}

describe("decodeSnapshot", () => {
  test("reads the epoch, tag, vehicles and per-stop arrivals", () => {
    const snap = decodeSnapshot(body());

    expect(snap.epoch).toBe(EPOCH);
    expect(snap.tag).toBe(TAG);
    expect(snap.vehicles.n).toBe(2);
    expect([...snap.vehicles.ids]).toEqual([7, 9]);
    expect([...snap.vehicles.routes]).toEqual([3, 5]);
    VEHICLES.forEach((veh, i) => {
      expect(Math.abs(snap.vehicles.lats[i]! - veh.lat)).toBeLessThanOrEqual(TOLERANCE);
      expect(Math.abs(snap.vehicles.lons[i]! - veh.lon)).toBeLessThanOrEqual(TOLERANCE);
    });
    expect([...snap.vehicles.headings]).toEqual([90, 180]);
    expect([...snap.vehicles.flags]).toEqual([2, 0]);

    expect(snap.arrivals.size).toBe(2);
    const four = snap.arrivals.get(4)!;
    expect(four.length).toBe(2);
    expect(four[0]).toEqual({ route: 3, veh: 7, t: EPOCH + 120, planned: true, low_floor: true });
    expect(four[1]).toEqual({ route: 5, veh: 9, t: EPOCH + 300, doubt: "stuck" });
    expect(snap.arrivals.get(11)).toEqual([
      { route: 3, veh: 7, t: EPOCH + 60, doubt: "silent" },
      { route: 5, veh: 9, t: EPOCH + 90, ends: true },
    ]);
  });

  test("a body from a newer server is refused, not misread", () => {
    const wrong = new Uint8Array(body());
    wrong[4] = 2;
    expect(() => decodeSnapshot(wrong.buffer)).toThrow(/version/);
  });

  test("a body with the wrong magic is refused", () => {
    const wrong = new Uint8Array(body());
    wrong[0] = "X".charCodeAt(0);
    expect(() => decodeSnapshot(wrong.buffer)).toThrow(/magic/);
  });

  test("a truncated body is refused", () => {
    const bytes = new Uint8Array(body());
    expect(() => decodeSnapshot(bytes.slice(0, bytes.length - 1).buffer)).toThrow();
  });

  test("trailing bytes are refused", () => {
    const bytes = new Uint8Array(body());
    const longer = new Uint8Array(bytes.length + 1);
    longer.set(bytes, 0);
    expect(() => decodeSnapshot(longer.buffer)).toThrow(/trailing/);
  });
});

describe("applySnapshot", () => {
  test("fills the vehicles on the watched routes and the arrivals", () => {
    const live = new Live(() => {});
    live.setRoutes([3]);

    const before = performance.now();
    live.applySnapshot(decodeSnapshot(body()));

    expect(live.connection).toBe("live");
    expect(live.arrivalsAt).toBe(EPOCH);
    expect([...live.vehicles.keys()]).toEqual([7]);
    const veh = live.vehicles.get(7)!;
    expect(veh.route).toBe(3);
    expect(veh.flags).toBe(2);
    // Steady, not eased: one position stamped with the arrival wall clock
    expect([veh.lat0, veh.lon0]).toEqual([veh.lat1, veh.lon1]);
    expect(veh.h0).toBe(veh.h1);
    expect(veh.t0).toBeGreaterThanOrEqual(before);
    expect(veh.t0).toBeLessThanOrEqual(performance.now());
    expect(Object.keys(live.arrivals).sort()).toEqual(["11", "4"]);
    expect(live.arrivals["4"]!.length).toBe(2);
    expect(live.arrivals["11"]![0]!.t).toBe(EPOCH + 60);
  });

  test("watching another route refills the map without a new poll", () => {
    const live = new Live(() => {});
    live.setRoutes([3]);
    live.applySnapshot(decodeSnapshot(body()));

    live.setRoutes([5]);

    expect([...live.vehicles.keys()]).toEqual([9]);
    expect(live.arrivals["4"]!.length).toBe(2);
  });

  test("a tag past the held catalog renews, as on hello", async () => {
    vi.stubGlobal(
      "fetch",
      async () => new Response(JSON.stringify({ routes: [], stops: [] }), { headers: { ETag: '"held-1"' } }),
    );
    await catalog();
    const renewed = vi.fn();
    const live = new Live(renewed);
    live.setRoutes([3]);

    live.applySnapshot(decodeSnapshot(body()));

    expect(renewed).toHaveBeenCalledOnce();
    expect(live.vehicles.size).toBe(0);
  });
});

describe("api.liveSnapshot", () => {
  test("sends no query and reads the bytes with their tag", async () => {
    const bytes = body();
    const fetch = vi.fn(
      async () => new Response(bytes, { headers: { ETag: '"e-1"' } }),
    );
    vi.stubGlobal("fetch", fetch);

    const res = await api.liveSnapshot('"e-0"');

    expect(res?.tag).toBe('"e-1"');
    expect(new Uint8Array(res!.bytes)).toEqual(new Uint8Array(bytes));
    expect(fetch).toHaveBeenCalledOnce();
    const [url, init] = fetch.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe("/api/live");
    expect(init.credentials).toBe("include");
    expect((init.headers as Record<string, string>)["If-None-Match"]).toBe('"e-0"');
  });

  test("a 304 keeps the current data", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(null, { status: 304 })));

    expect(await api.liveSnapshot('"e-1"')).toBeNull();
  });

  test("an error answers as one", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response("warming up", { status: 503 })));

    const err = await api.liveSnapshot().catch((e) => e);
    expect(err).toBeInstanceOf(ApiError);
    expect((err as ApiError).status).toBe(503);
  });

test("the shared production fixture decodes as the server wrote it", () => {
  const raw = readFileSync(
    new URL("../../../tests/snapshot_frame.bin", import.meta.url),
  );
  const buf = raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength);
  const s = decodeSnapshot(buf as ArrayBuffer);

  expect(s.epoch).toBe(1791180600);
  expect(s.tag).toBe('W/"fixture"');
  expect([...s.vehicles.ids]).toEqual([7, 9]);
  expect([...s.vehicles.routes]).toEqual([3, 4]);
  expect([...s.vehicles.flags]).toEqual([1, 12]);
  const first = s.arrivals.get(0)!;
  expect(first.find((a) => a.veh === 7)!.planned).toBe(true);
  expect(first.find((a) => a.veh === 7)!.doubt).toBe("silent");
  expect(first.find((a) => a.veh === 9)!.low_floor).toBe(true);
  expect(first.find((a) => a.veh === 9)!.doubt).toBe("stuck");
  expect(s.arrivals.get(1)![0]!.t).toBe(1791180600 + 300);
});

});
