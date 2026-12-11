/** The whole basemap in one download: `GET /api/tiles/pack` answers with every
 * vector tile the styles draw in the held bbox, the eight style JSONs, the
 * one sprite set and the glyph ranges MapLibre renders labels from, so one
 * fetch replaces every later per-tile request. A 16 MB body does not fit
 * localStorage, so it lives in IndexedDB (database `commuterlviv-mappack`,
 * store `pack`) with its ETag; a 304 keeps the held bytes. Only private mode
 * reads it: anything else never opens the database, so an online page pays
 * nothing for it. */

import { BASE } from "./api";
import { searchMode } from "./mode";

export const PACK_URL = "/api/tiles/pack";
const DB = "commuterlviv-mappack";
const STORE = "pack";
const KEY = "pack";
const MAGIC = "CLVMP1\n";
const VERSION = 1;

export type PackManifest = {
  v: number;
  built: number;
  entries: Record<string, [number, number]>;
  [k: string]: unknown;
};

/** One pack parsed and ready: `bytes` is the whole file, entries are views of
 * it, so reading never copies until a protocol handler answers MapLibre. */
export class Pack {
  constructor(
    readonly bytes: Uint8Array,
    readonly manifest: PackManifest,
    readonly tag: string,
  ) {}

  get built(): number {
    return this.manifest.built;
  }

  get size(): number {
    return this.bytes.length;
  }

  has(key: string): boolean {
    return key in this.manifest.entries;
  }

  /** The entry's bytes, or null when the pack never held them. A view of the
   * pack: copy before handing out across a boundary that keeps it. */
  entry(key: string): Uint8Array | null {
    const found = this.manifest.entries[key];
    if (!found) return null;
    const [offset, length] = found;
    if (offset < 0 || length < 0 || offset + length > this.bytes.length) return null;
    return this.bytes.subarray(offset, offset + length);
  }

  /** The tile of the `osm-vector` or `landcover-vector` source at `z/x/y`. */
  tile(source: string, z: number, x: number, y: number): Uint8Array | null {
    return this.entry(`tiles/${source}/${z}/${x}/${y}`);
  }

  /** The style JSON of `id`, parsed, or null when missing or garbled. */
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  style(id: string): any | null {
    const raw = this.entry(`assets/styles/${id}/style.json`);
    if (!raw) return null;
    try {
      return JSON.parse(new TextDecoder().decode(raw));
    } catch {
      return null;
    }
  }

  /** A sprite file: `base.json`, `base.png` or `base@2x.png`. */
  sprite(name: string): Uint8Array | null {
    return this.entry(`assets/sprites/${name}`);
  }

  /** One glyph range, e.g. `noto_sans_regular` and `0-255`. */
  glyph(fontstack: string, range: string): Uint8Array | null {
    return this.entry(`assets/glyphs/${fontstack}/${range}.pbf`);
  }
}

/** The buffer as a pack: magic, manifest length and entries checked, the
 * manifest's version read. Throws when it is no pack this build reads. */
export function parsePackBuffer(buf: ArrayBuffer, tag = ""): Pack {
  const bytes = new Uint8Array(buf);
  if (bytes.length < MAGIC.length + 4) throw new Error("not a map pack");
  if (new TextDecoder().decode(bytes.subarray(0, MAGIC.length)) !== MAGIC) {
    throw new Error("not a map pack");
  }
  const size = new DataView(bytes.buffer, bytes.byteOffset + MAGIC.length, 4).getUint32(0);
  const raw = bytes.subarray(MAGIC.length + 4, MAGIC.length + 4 + size);
  if (raw.length !== size) throw new Error("not a map pack");
  let manifest: PackManifest;
  try {
    manifest = JSON.parse(new TextDecoder().decode(raw));
  } catch {
    throw new Error("not a map pack");
  }
  if (manifest.v !== VERSION || typeof manifest.built !== "number" || !manifest.entries) {
    throw new Error(`pack v${manifest.v} is not v${VERSION}`);
  }
  return new Pack(bytes, manifest, tag);
}

/** The entry a `pack://` URL names, or null when it names none. Tiles arrive
 * as `pack://tiles/<source>/<z>/<x>/<y>` and sprites as
 * `pack://sprites/base.json` or `base.png`, which is what MapLibre asks of a
 * `pack://sprites/base` sprite URL. The pack holds no `@2x` sprite JSON, so
 * one asked on a dense screen reads as the plain one. */
export function routePackUrl(url: string, pack: Pack): Uint8Array | null {
  const match = /^pack:\/\/([^?#]*)/.exec(url);
  if (!match) return null;
  const rest = match[1]!.replace(/\/+$/, "");
  if (rest.startsWith("tiles/")) return pack.entry(rest);
  if (rest.startsWith("sprites/")) {
    const name = rest.slice("sprites/".length);
    if (name === "base@2x.json") return pack.sprite("base.json");
    if (name === "base" || name === "") return null;
    return pack.sprite(name);
  }
  return null;
}

/** The entry a `packglyphs://<fontstack>/<range>[.pbf]` URL names, or null. */
export function routeGlyphUrl(url: string, pack: Pack): Uint8Array | null {
  const match = /^packglyphs:\/\/([^?#]*)/.exec(url);
  if (!match) return null;
  let rest = match[1]!.replace(/^\/+/, "");
  if (rest === "") return null;
  if (!rest.endsWith(".pbf")) rest += ".pbf";
  return pack.entry(`assets/glyphs/${rest}`);
}

/** The pack held in memory on this page, or null when none was loaded yet. */
let held: Pack | null = null;

export const heldPack = (): Pack | null => held;

/** For tests, which build their own packs and never touch the device. */
export const setHeldForTests = (pack: Pack | null): void => {
  held = pack;
};

export const has = (): boolean => held !== null;
export const built = (): number | null => held?.built ?? null;
export const size = (): number => held?.size ?? 0;
export const entry = (key: string): Uint8Array | null => held?.entry(key) ?? null;

function open(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB, 1);
    req.onupgradeneeded = () => req.result.createObjectStore(STORE);
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

type Stored = { key: string; tag: string; bytes: ArrayBuffer };

function tx<T>(mode: IDBTransactionMode, fn: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  return open().then(
    (db) =>
      new Promise<T>((resolve, reject) => {
        const done = () => db.close();
        try {
          const req = fn(db.transaction(STORE, mode).objectStore(STORE));
          req.onsuccess = () => {
            resolve(req.result);
            done();
          };
          req.onerror = () => {
            reject(req.error);
            done();
          };
        } catch (err) {
          done();
          reject(err);
        }
      }),
  );
}

/** The pack held on the device, without asking the network. Null when none
 * was ever held whole, or what is held is no pack this build reads. */
export async function loadPack(): Promise<Pack | null> {
  if (held) return held;
  try {
    const stored = await tx<Stored | undefined>("readonly", (s) => s.get(KEY));
    if (!stored || !(stored.bytes instanceof ArrayBuffer)) return null;
    held = parsePackBuffer(stored.bytes, stored.tag);
    return held;
  } catch {
    return held;
  }
}

export type PackProgress = (loaded: number, total: number | null) => void;

/** The held pack revalidated against the service, or downloaded whole when
 * the device holds none: a match is a bodiless 304 and the held bytes are the
 * answer. Only private mode downloads; anything else is null. A network
 * failure answers the held pack too, so a downloaded map keeps drawing
 * offline; null when none was ever held whole. Concurrent calls share the one
 * fetch. Never throws. */
let flight: Promise<Pack | null> | null = null;

export function ensureMapPack(onProgress?: PackProgress): Promise<Pack | null> {
  if (flight) return flight;
  flight = (async () => {
    if (held) return held;
    if (searchMode() !== "private") return null;
    let stored: Stored | null = null;
    try {
      stored = (await tx<Stored | undefined>("readonly", (s) => s.get(KEY))) ?? null;
    } catch {
      // Nothing held: the fetch below downloads whole
    }
    const keep = (bytes: ArrayBuffer, tag: string): Pack | null => {
      try {
        held = parsePackBuffer(bytes, tag);
        return held;
      } catch {
        return held;
      }
    };
    try {
      const res = await fetch(BASE + PACK_URL, {
        credentials: "include",
        headers: stored?.tag ? { "If-None-Match": stored.tag } : {},
      });
      if (res.status === 304 && stored) return keep(stored.bytes, stored.tag);
      if (!res.ok) return stored ? keep(stored.bytes, stored.tag) : null;
      const tag = res.headers.get("ETag") ?? stored?.tag ?? "";
      const total = Number(res.headers.get("Content-Length")) || null;
      let buf: ArrayBuffer;
      if (res.body && typeof res.body.getReader === "function") {
        const reader = res.body.getReader();
        const chunks: Uint8Array[] = [];
        let loaded = 0;
        for (;;) {
          const { done, value } = await reader.read();
          if (done) break;
          if (value) {
            chunks.push(value);
            loaded += value.length;
            onProgress?.(loaded, total);
          }
        }
        const out = new Uint8Array(loaded);
        let at = 0;
        for (const chunk of chunks) {
          out.set(chunk, at);
          at += chunk.length;
        }
        buf = out.buffer;
      } else {
        buf = await res.arrayBuffer();
        onProgress?.(buf.byteLength, total ?? buf.byteLength);
      }
      const pack = parsePackBuffer(buf, tag);
      try {
        await tx("readwrite", (s) => s.put({ key: KEY, tag, bytes: buf } satisfies Stored));
      } catch {
        // Held in memory for this page; the next load downloads again
      }
      held = pack;
      return pack;
    } catch {
      if (stored) return keep(stored.bytes, stored.tag);
      return held;
    }
  })().finally(() => {
    flight = null;
  });
  return flight;
}
