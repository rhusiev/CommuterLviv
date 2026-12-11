/** The held bundle against the held catalog: a revalidation, a 304 and a
 * planner that answers from them. IndexedDB is a small in-memory fake: the
 * store speaks the same requests the module does, so the wiring is the real
 * one. The bundle is the made-up city `plan_cases` plans with, not the 20 MB
 * one. */

import { readFileSync } from "node:fs";
import { beforeEach, describe, expect, test, vi } from "vitest";

import type { BundleJson } from "./plan/bundle";
import type { Catalog } from "./types";
import type { DayResolver } from "./plan/local";

const fixturePath = new URL("../../../tests/plan_cases.json", import.meta.url).pathname;
const fixture = JSON.parse(readFileSync(fixturePath, "utf-8")) as {
  catalog: Catalog;
  bundle: BundleJson;
  cases: { from: [number, number]; to: [number, number]; at: number; speed: number; hurry: number | null; avoid: string[]; close: boolean; answer: { options: unknown[] } }[];
};

type Handler = (() => void) | null;

const baseDay = new Date((fixture as unknown as { days: string[] }).days[1] + "T12:00:00Z");
const dayOf: DayResolver = (now) => {
  const midnight = (fixture as unknown as { midnight: number }).midnight;
  const k = Math.floor((now - midnight) / 86400);
  const d = new Date(baseDay.getTime() + k * 86400_000);
  const iso = (x: Date) =>
    `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, "0")}-${String(x.getDate()).padStart(2, "0")}`;
  return {
    midnight: midnight + k * 86400,
    days: [
      iso(new Date(d.getFullYear(), d.getMonth(), d.getDate() - 1)),
      iso(d),
      iso(new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1)),
    ],
  };
};

class Req<T> {
  result: T | undefined = undefined;
  error: unknown = undefined;
  onsuccess: Handler = null;
  onerror: Handler = null;
  constructor(run: () => T) {
    queueMicrotask(() => {
      try {
        this.result = run();
        this.onsuccess?.();
      } catch (e) {
        this.error = e;
        this.onerror?.();
      }
    });
  }
}

class Store {
  private rows = new Map<string, unknown>();
  get = (key: string): Req<unknown> => new Req(() => this.rows.get(key));
  put = (value: { key?: string }, key?: string): Req<undefined> =>
    new Req(() => {
      // Real IndexedDB stores without a keyPath reject a put with no key
      if (key === undefined) throw new Error("the store needs a key");
      this.rows.set(key, value);
      return undefined;
    });
}

class Db {
  readonly stores = new Map<string, Store>();
  createObjectStore = (name: string) => {
    this.stores.set(name, new Store());
  };
  transaction = (name: string) => ({
    objectStore: (want: string) => {
      if (want !== name || !this.stores.has(want)) throw new Error(`no store ${want}`);
      return this.stores.get(want)!;
    },
  });
  close = () => {};
}

function installIDB() {
  const dbs = new Map<string, Db>();
  vi.stubGlobal("indexedDB", {
    open: (name: string) => {
      let db = dbs.get(name);
      const fresh = !db;
      if (!db) {
        db = new Db();
        dbs.set(name, db);
      }
      const held = db;
      const req: {
        result: unknown;
        error: unknown;
        onsuccess: Handler;
        onerror: Handler;
        onupgradeneeded: Handler;
      } = { result: undefined, error: undefined, onsuccess: null, onerror: null, onupgradeneeded: null };
      queueMicrotask(() => {
        try {
          req.result = held;
          if (fresh) req.onupgradeneeded?.();
          req.result = held;
          req.onsuccess?.();
        } catch (e) {
          req.error = e;
          req.onerror?.();
        }
      });
      return req;
    },
  });
}

function serve(bundle: unknown, etag: string | null, status = 200) {
  return vi.fn(async () =>
    status === 304
      ? new Response(null, { status: 304 })
      : new Response(JSON.stringify(bundle), {
          status,
          headers: etag ? { ETag: etag } : {},
        }),
  );
}

beforeEach(() => {
  vi.resetModules();
  installIDB();
});

describe("offline bundle", () => {
  test("stores the bundle, then plans from it without asking again", async () => {
    const fetch = serve(fixture.bundle, '"city-1"');
    vi.stubGlobal("fetch", fetch);
    const { ensureLocalPlanner, loadBundle } = await import("./offline");

    const planner = await ensureLocalPlanner(fixture.catalog, dayOf);
    expect(planner).not.toBeNull();
    const held = await loadBundle();
    expect(held?.tag).toBe('"city-1"');

    const c = fixture.cases[0]!;
    const plan = await planner!.plan(c.from, c.to, c.at, c.speed, c.hurry, c.avoid, c.close);
    expect(plan.options.length).toBe(c.answer.options.length);

    // The built planner is kept in memory: revalidated, but not rebuilt
    fetch.mockClear();
    fetch.mockImplementation(async () => new Response(null, { status: 304 }));
    expect(await ensureLocalPlanner(fixture.catalog, dayOf)).toBe(planner);
    expect(fetch).toHaveBeenCalledTimes(1);
  });

  test("a 304 keeps the held bundle", async () => {
    vi.stubGlobal("fetch", serve(fixture.bundle, '"city-1"'));
    const { ensureBundle } = await import("./offline");
    expect((await ensureBundle())?.tag).toBe('"city-1"');

    vi.stubGlobal("fetch", serve(null, null, 304));
    const { ensureBundle: again } = await import("./offline");
    expect((await again())?.tag).toBe('"city-1"');
  });

  test("a format this build does not read plans nothing", async () => {
    vi.stubGlobal("fetch", serve({ ...fixture.bundle, v: 999 }, '"city-2"'));
    const { ensureLocalPlanner, loadBundle } = await import("./offline");
    expect(await ensureLocalPlanner(fixture.catalog, dayOf)).toBeNull();
    expect(await loadBundle()).toBeNull();
  });

  test("no network and no bundle is null, not a failure", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => {
        throw new TypeError("offline");
      }),
    );
    const { ensureBundle, ensureLocalPlanner } = await import("./offline");
    expect(await ensureBundle()).toBeNull();
    expect(await ensureLocalPlanner(fixture.catalog, dayOf)).toBeNull();
  });
});
