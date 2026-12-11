/** The pack kept in IndexedDB, with the real out-of-line-key contract: a put
 * without a key rejects, as a browser store without a keyPath does. */
import { beforeEach, describe, expect, test, vi } from "vitest";

import { setSearchMode } from "./mode";

type Handler = (() => void) | null;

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
  rows = new Map<string, unknown>();
  get = (key: string): Req<unknown> => new Req(() => this.rows.get(key));
  put = (value: unknown, key?: string): Req<undefined> =>
    new Req(() => {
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

const dbs = new Map<string, Db>();

function installIDB() {
  dbs.clear();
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
      } = {
        result: undefined,
        error: undefined,
        onsuccess: null,
        onerror: null,
        onupgradeneeded: null,
      };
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

/** A minimal valid pack: a v1 manifest with no entries. */
function packBytes(): ArrayBuffer {
  const manifest = new TextEncoder().encode(
    JSON.stringify({ v: 1, built: 1723, entries: {} }),
  );
  const head = 7 + 4;
  const at = head + manifest.length + (8 - ((head + manifest.length) % 8)) % 8;
  const out = new Uint8Array(at);
  out.set(new TextEncoder().encode("CLVMP1\n"), 0);
  new DataView(out.buffer).setUint32(7, manifest.length, false);
  out.set(manifest, head);
  return out.buffer;
}

beforeEach(() => {
  vi.resetModules();
  installIDB();
  setSearchMode("private");
});

describe("map pack store", () => {
  test("writes the pack with its key, and reads it after a reload", async () => {
    const body = packBytes();
    vi.stubGlobal(
      "fetch",
      vi.fn(
        async () =>
          new Response(body, {
            status: 200,
            headers: { ETag: '"p1"', "Content-Length": String(body.byteLength) },
          }),
      ),
    );
    const first = await import("./mapPack");
    const pack = await first.ensureMapPack();
    expect(pack?.tag).toBe('"p1"');
    expect((await first.loadPack())?.size).toBe(body.byteLength);

    // A new page has no memory of the pack; IndexedDB must answer
    vi.resetModules();
    const second = await import("./mapPack");
    expect((await second.loadPack())?.size).toBe(body.byteLength);
  });
});
