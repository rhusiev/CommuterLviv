/** The account's own lists on this device, for a guest or private mode: the same
 * `Sets` shape the server keeps, under a new key, so nothing is synced. */

import { readJson, writeJson } from "./storage";
import type { Sets } from "./types";

const KEY = "commuterlviv.local.sets";

export const emptySets = (): Sets => ({ sets: [], active: null, pins: [], places: [] });

export function loadLocalSets(): Sets {
  const held = readJson<Sets>(KEY);
  if (
    held &&
    Array.isArray(held.sets) &&
    Array.isArray(held.pins) &&
    Array.isArray(held.places)
  )
    return held;
  return emptySets();
}

export function saveLocalSets(sets: Sets) {
  writeJson(KEY, sets);
}

/** Drops the device's saved lists, such as on sign-out. */
export function clearLocalSets(): void {
  try {
    localStorage.removeItem(KEY);
  } catch {
    // storage is off
  }
}
