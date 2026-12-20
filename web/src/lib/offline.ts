/** The offline bundle on the web: `GET /api/offline` kept in IndexedDB, and the
 * local planner built from it. A 20 MB JSON string does not fit localStorage,
 * so the bundle lives in IndexedDB as a structured object - no parse on read -
 * under a versioned key, with its ETag. Only private mode reads it: anything
 * else never opens the database, so an online page pays nothing for it. */

import { BASE, catalogTag } from "./api";
import { BUNDLE_VERSION, PLANNER_VERSION, type BundleJson } from "./plan/bundle";
import { LocalPlanner, type DayResolver } from "./plan/local";
import type { Catalog } from "./types";

const DB = "commuterlviv";
const STORE = "offline";
const KEY = "bundle";

type Held = { key: string; tag: string; bundle: BundleJson };

function open(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB, 1);
    req.onupgradeneeded = () => req.result.createObjectStore(STORE);
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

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

/** The bundle this build reads, or null when none was ever held whole. */
function known(bundle: unknown): bundle is BundleJson {
  return (
    typeof bundle === "object" &&
    bundle !== null &&
    (bundle as BundleJson).v === BUNDLE_VERSION &&
    (bundle as BundleJson).planner?.v === PLANNER_VERSION
  );
}

/** The bundle held on the device, without asking the network. */
export async function loadBundle(): Promise<{ tag: string; bundle: BundleJson } | null> {
  try {
    const held = await tx<IDBValidKey | Held | undefined>("readonly", (s) => s.get(KEY));
    if (!held || typeof held !== "object" || !("bundle" in held)) return null;
    const rec = held as Held;
    return known(rec.bundle) ? { tag: rec.tag, bundle: rec.bundle } : null;
  } catch {
    return null;
  }
}

/** The held bundle revalidated against the service: a match is a bodiless 304
 * and the held bundle is the answer. A network failure answers the held
 * bundle too, so a downloaded city keeps working offline; null when none was
 * ever held whole. Never throws. */
export async function ensureBundle(): Promise<{ tag: string; bundle: BundleJson } | null> {
  const held = await loadBundle();
  try {
    const res = await fetch(BASE + "/api/offline", {
      credentials: "include",
      headers: held ? { "If-None-Match": held.tag } : {},
    });
    if (res.status === 304) return held;
    if (!res.ok) return held;
    const bundle = (await res.json()) as BundleJson;
    if (!known(bundle)) return held;
    const tag = res.headers.get("ETag") ?? held?.tag ?? "";
    await tx("readwrite", (s) =>
      s.put({ key: KEY, tag, bundle } satisfies Held, KEY),
    );
    return { tag, bundle };
  } catch {
    return held;
  }
}

/** The planner answering from `bundle` against `catalog`, or null when the
 * bundle is not one this build plans with. The service day is the page's
 * local day, as `LocalPlanner` defaults to. */
export function plannerFor(
  catalog: Catalog,
  bundle: BundleJson,
  dayOf?: DayResolver,
): LocalPlanner | null {
  try {
    return LocalPlanner.fromBundle(bundle, catalog, {
      clock: () => Date.now() / 1000,
      ...(dayOf ? { dayOf } : {}),
    });
  } catch {
    return null;
  }
}

/** The planner for `catalog` from the held bundle, revalidated in passing.
 * The built planner is kept in memory, so a 20 MB bundle is read and wired
 * once per city rather than once per search. */
let kept: { key: string; planner: LocalPlanner } | null = null;

export async function ensureLocalPlanner(
  catalog: Catalog,
  dayOf?: DayResolver,
): Promise<LocalPlanner | null> {
  const held = await ensureBundle();
  if (!held) return null;
  const key = `${catalogTag() ?? "?"}+${held.tag}+${dayOf ? "fixture" : "local"}`;
  if (kept?.key === key) return kept.planner;
  const planner = plannerFor(catalog, held.bundle, dayOf);
  if (planner) kept = { key, planner };
  return planner;
}
