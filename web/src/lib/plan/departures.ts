/** The timetable's departures from the offline bundle, answered exactly the way
 * the service's `Planner.departures` does from the timetable. A TypeScript
 * port of `mobile/lib/src/offline.dart`'s `bundleDepartures`, taking the
 * caller's `midnight` and ISO days instead of guessing the timezone.
 */

import { calendarRuns, type CalendarJson } from "./timetable";

export interface DeparturesBundle {
  services: string[];
  calendar: CalendarJson;
  patterns: { r: string; s: string[]; t: number[][]; v: number[] }[];
}

/** The timetable's departures of `route` from `stop` (feed ids) on the
 * service day `midnight` starts, with yesterday's still running past midnight
 * but none of tomorrow's: unix seconds, soonest first. A pattern that ends at
 * the stop does not leave it. `days` are `[yesterday, today]` as ISO dates. */
export function bundleDepartures(
  bundle: DeparturesBundle,
  route: string,
  stop: string,
  midnight: number,
  days: [string, string],
): number[] {
  const shifts: [string, number][] = [
    [days[0], -86400],
    [days[1], 0],
  ];
  const runs = (service: string, day: string): boolean => calendarRuns(bundle.calendar, service, day);
  const out = new Set<number>();
  for (const pat of bundle.patterns) {
    if (pat.r !== route) continue;
    const last = pat.s.length - 1;
    for (let col = 0; col < last; col++) {
      if (pat.s[col] !== stop) continue;
      for (const [day, shift] of shifts) {
        for (let row = 0; row < pat.t.length; row++) {
          if (!runs(bundle.services[pat.v[row]!]!, day)) continue;
          const at = pat.t[row]![col]! + shift;
          if (at >= 0) out.add(Math.trunc(at + midnight));
        }
      }
    }
  }
  return [...out].sort((a, b) => a - b);
}
