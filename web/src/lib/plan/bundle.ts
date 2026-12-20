/** The offline bundle's shape, and the planner semantics it carries. Split out
 * of `local` so the checks read on their own.
 */

import {
  BACKUP_WINDOW,
  CHANGE_AHEAD,
  CHANGE_SLACK,
  GRACE,
  HURRY_WALK_M,
} from "./scan";
import { CLOSE_S, LONG_TIE, NEAR_TIE, SAME_DOOR } from "./ranking";
import { DETOUR, FIRST_WALK, KEEP, LONGEST_WALK, ROUNDS, USUAL_KMH, WALK_CAPS } from "./search";
import { TRANSFER_CAP } from "./transfers";

/** `BUNDLE_VERSION`, as `bundle()` writes it; bumped when a key changes
 * meaning. Refused when it is not what this build reads. */
export const BUNDLE_VERSION = 2;
/** The planner semantics the bundle's constants describe; a client plans from
 * a bundle only when it knows this version. */
export const PLANNER_VERSION = 2;

export interface BundleJson {
  v: number;
  services: string[];
  calendar: { weekly: Record<string, [number[], string, string]>; changed: Record<string, Record<string, boolean>> };
  stopIds: string[];
  planner: {
    v: number;
    walkKmh: number;
    constants: {
      changeAhead: number[];
      changeSlack: number[];
      backupWindow: number;
      grace: number;
      hurryWalkM: number;
      nearTie: number;
      sameDoor: number;
      longTie: number;
      closeS: number;
      detour: number;
      firstWalk: number;
      longestWalk: number;
      rounds: number;
      walkCaps: number[];
      transferCap: number;
      keep: number;
    };
  };
  patterns: { r: string; s: string[]; t: number[][]; v: number[] }[];
  transfers: { to: number[]; cost: number[]; start: number[] };
  at: { lat: number[]; lon: number[]; u: number[]; v: number[]; t: number[]; edge: number[]; off: number[] };
  walk: { lat: number[]; lon: number[]; to: number[]; secs: number[]; start: number[]; wall: number[][] };
}

const sameNumbers = (a: number[], b: number[]): boolean =>
  a.length === b.length && a.every((x, i) => x === b[i]);

/** Throws naming the first difference between the bundle's planner constants
 * and this build's own, so a server that changes how it plans names a new
 * `PLANNER_VERSION` instead of silently changing what a client computes. */
export function checkPlanner(bundle: BundleJson): void {
  const fail = (what: string, got: unknown, want: unknown): never => {
    throw new Error(`offline bundle ${what} is ${JSON.stringify(got)}, this build plans with ${JSON.stringify(want)}`);
  };
  if (bundle.v !== BUNDLE_VERSION) fail("v", bundle.v, BUNDLE_VERSION);
  if (bundle.planner.v !== PLANNER_VERSION) fail("planner.v", bundle.planner.v, PLANNER_VERSION);
  if (bundle.planner.walkKmh !== USUAL_KMH) fail("planner.walkKmh", bundle.planner.walkKmh, USUAL_KMH);
  const c = bundle.planner.constants;
  // In bundle order, so the first difference named is the bundle's first.
  if (!sameNumbers(c.changeAhead, CHANGE_AHEAD)) fail("constant changeAhead", c.changeAhead, CHANGE_AHEAD);
  if (!sameNumbers(c.changeSlack, CHANGE_SLACK)) fail("constant changeSlack", c.changeSlack, CHANGE_SLACK);
  if (c.backupWindow !== BACKUP_WINDOW) fail("constant backupWindow", c.backupWindow, BACKUP_WINDOW);
  if (c.grace !== GRACE) fail("constant grace", c.grace, GRACE);
  if (c.hurryWalkM !== HURRY_WALK_M) fail("constant hurryWalkM", c.hurryWalkM, HURRY_WALK_M);
  if (c.nearTie !== NEAR_TIE) fail("constant nearTie", c.nearTie, NEAR_TIE);
  if (c.sameDoor !== SAME_DOOR) fail("constant sameDoor", c.sameDoor, SAME_DOOR);
  if (c.longTie !== LONG_TIE) fail("constant longTie", c.longTie, LONG_TIE);
  if (c.closeS !== CLOSE_S) fail("constant closeS", c.closeS, CLOSE_S);
  if (c.detour !== DETOUR) fail("constant detour", c.detour, DETOUR);
  if (c.firstWalk !== FIRST_WALK) fail("constant firstWalk", c.firstWalk, FIRST_WALK);
  if (c.longestWalk !== LONGEST_WALK) fail("constant longestWalk", c.longestWalk, LONGEST_WALK);
  if (c.rounds !== ROUNDS) fail("constant rounds", c.rounds, ROUNDS);
  if (!sameNumbers(c.walkCaps, WALK_CAPS)) fail("constant walkCaps", c.walkCaps, WALK_CAPS);
  if (c.transferCap !== TRANSFER_CAP) fail("constant transferCap", c.transferCap, TRANSFER_CAP);
  if (c.keep !== KEEP) fail("constant keep", c.keep, KEEP);
}
