/** The account's own lists on this device, for a guest or private mode: the same
 * `Sets` shape the server keeps, under a new key, so nothing is synced. */

import { readJson, writeJson } from "./storage";
import type { Sets } from "./types";

const KEY = "commuterlviv.local.sets";

/** The key for one identity: the guest keeps the legacy key, an account gets
 * its own suffix, so guests and accounts never adopt each other's lists. */
export function localSetsKey(name?: string | null): string {
  const user = name?.trim();
  return user ? `${KEY}.${encodeURIComponent(user)}` : KEY;
}

export const emptySets = (): Sets => ({ sets: [], active: null, pins: [], places: [] });

export function loadLocalSets(name?: string | null): Sets {
  const held = readJson<Sets>(localSetsKey(name));
  if (
    held &&
    Array.isArray(held.sets) &&
    Array.isArray(held.pins) &&
    Array.isArray(held.places)
  )
    return held;
  return emptySets();
}

export function saveLocalSets(sets: Sets, name?: string | null) {
  writeJson(localSetsKey(name), sets);
}

/** Drops the device's saved lists, such as on sign-out. */
export function clearLocalSets(name?: string | null): void {
  try {
    localStorage.removeItem(localSetsKey(name));
  } catch {
    // storage is off
  }
}
