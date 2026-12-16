import { api } from "./api";
import { t } from "./i18n";
import type { Journey, Plan } from "./types";

/** What a screen asks for a journey. One backend sends the search to the
 * server; the other computes it from the offline bundle. The seam is here so
 * the screen does not know which, and so private mode can refuse the server
 * backend in one place. */
export interface Planner {
  plan(
    from: [number, number] | { veh: number },
    to: [number, number],
    at: number | null,
    speed: number,
    hurry: number | null,
    avoid?: readonly string[],
    close?: boolean,
    timetable?: boolean,
  ): Promise<Plan>;

  /** The search `held` with option `option` taking the `n`-th backup of its
   * `leg`-th leg. */
  backup(held: Plan, option: number, leg: number, n: number): Promise<Journey>;
}

/** The server planner, as the page has always asked it. */
export const serverPlanner: Planner = {
  plan: (from, to, at, speed, hurry, avoid = [], close = false, timetable = true) =>
    api.plan(from, to, at, speed, hurry, avoid, close, timetable),
  backup: (held, option, leg, n) => {
    if (!held.report) throw new Error(t.searchAgain);
    return api.backup(held.report, option, leg, n);
  },
};
