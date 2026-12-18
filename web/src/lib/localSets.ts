/** The account's own lists on this device, for a guest or private mode: the same
 * `Sets` shape the server keeps, under a new key, so nothing is synced. */

import { readJson, writeJson } from "./storage";
import type { Place, RouteSet, Sets } from "./types";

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

/** The same routes, in any order */
const sameRoutes = (a: string[], b: string[]) =>
  a.length === b.length && a.every((r) => b.includes(r));

export type GuestAdoption = { pins: string[]; places: Place[]; create: RouteSet[] };

/** What signing in adopts from the guest lists kept on this device: pins and
 *  places the account does not have (the account's own place of a name wins)
 *  and sets it does not already have under the same name and routes. A guest
 *  set whose name the account already uses for other routes is renamed
 *  ("Work (2)", then "(3)"...): the server rejects every duplicate name, so
 *  uploading it as-is would fail the whole adoption and retry forever.
 *  Null when the guest lists hold nothing, so nothing is sent and the guest
 *  copy is left alone. Adopted lists are uploaded by the caller and the
 *  guest copy then dropped: until then signing in would show empty lists
 *  where the guest's pins and places visibly were a moment before. */
/** The server's set-name limit (`MAX_NAME` in live/prefs.py) */
const MAX_SET_NAME = 40;

/** `name` fitted to the server's limit with `suffix` kept whole, trimmed as
 *  the server trims what it stores - a fit landing on a space would store
 *  one character shorter and never be recognized again on a retry */
const fitName = (name: string, suffix = "") =>
  (name.slice(0, MAX_SET_NAME - suffix.length) + suffix).trim();

/** Whether `serverName` is `guestName` or a renamed copy of it the way
 *  `guestAdoption` uploads one: fitted to the limit, suffixed on a clash */
export function isSetVariant(serverName: string, guestName: string): boolean {
  for (let n = 1; n <= 99; n++) {
    if (serverName === fitName(guestName, n === 1 ? "" : ` (${n})`)) return true;
  }
  return false;
}

export function guestAdoption(server: Sets, guest: Sets): GuestAdoption | null {
  if (guest.pins.length === 0 && guest.places.length === 0 && guest.sets.length === 0) return null;
  const taken = new Set(server.sets.map((s) => s.name));
  const create: RouteSet[] = [];
  for (const g of guest.sets) {
    // Walk the names this set could be uploaded under, in order: one the
    // server already holds with these routes is this set, adopted on an
    // earlier attempt (retries must not mint "Work (3)", "(4)"...); the
    // first untaken one is its new name.
    let name: string | null = null;
    for (let n = 1; n <= 99; n++) {
      const cand = fitName(g.name, n === 1 ? "" : ` (${n})`);
      const clash = server.sets.find((s) => s.name === cand);
      if (clash && sameRoutes(clash.routes, g.routes)) break;
      if (!clash && !taken.has(cand)) {
        name = cand;
        break;
      }
    }
    if (name === null) continue;
    taken.add(name);
    create.push({ ...g, name });
  }
  return {
    pins: [...new Set([...server.pins, ...guest.pins])],
    places: [
      ...server.places,
      ...guest.places.filter((g) => !server.places.some((p) => p.name === g.name)),
    ],
    create,
  };
}

/** Drops the device's saved lists, such as on sign-out. */
export function clearLocalSets(name?: string | null): void {
  try {
    localStorage.removeItem(localSetsKey(name));
  } catch {
    // storage is off
  }
}
