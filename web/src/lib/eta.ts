import type { Arrival } from "./types";
import { t } from "./i18n";

/** The soonest departure per route: a row that ends its vehicle's trip here is
 * not one. Relies on the service sorting a stop's arrivals soonest first. */
export function nextPerRoute(list: Arrival[]): Arrival[] {
  const seen = new Set<number>();
  const out: Arrival[] = [];
  for (const a of list) {
    if (a.ends || seen.has(a.route)) continue;
    seen.add(a.route);
    out.push(a);
  }
  return out;
}

/** Whether every row says its trip ends here: the stop is the last of the
 * line, and nothing leaves it */
export const allEnd = (list: Arrival[]) => list.length > 0 && list.every((a) => a.ends);

export function countdown(at: number, now = Date.now() / 1000): string {
  const s = at - now;
  if (s < 30) return t.now;
  if (s < 90) return t.oneMinute;
  return t.minutes(Math.round(s / 60));
}

/** Unix seconds now, as a call rather than a read in the middle of a render */
export const nowS = () => Date.now() / 1000;

/** `HH:MM`, local time */
export const clock = (t: number) =>
  new Date(t * 1000).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

/** Whole minutes a span takes, never less than one */
export const mins = (s: number) => Math.max(1, Math.round(s / 60));

/** Whole minutes between the clock times as shown: the span a reader counts
 *  from the two times on the line, so a headline duration matches them */
export const spanMins = (from: number, to: number) =>
  Math.max(1, Math.floor(to / 60) - Math.floor(from / 60));
