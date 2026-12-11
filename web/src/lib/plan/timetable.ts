/** The scheduled city as trips grouped into patterns, and the day of it a
 * search runs on. A TypeScript port of `commuterlviv/plan/timetable.py`.
 *
 * A search supplies `midnight` (unix seconds) and three ISO dates
 * `[yesterday, today, tomorrow]`, so this never guesses a timezone: it reads
 * the weekly rows and date exceptions the way `Calendar.runs` does.
 */

export interface CalendarJson {
  weekly: Record<string, [number[], string, string]>;
  changed: Record<string, Record<string, boolean>>;
}

const isoKey = (iso: string): string => iso.replace(/-/g, "");

/** Monday 0 .. Sunday 6 for an ISO date, whatever zone the caller keeps */
function weekdayMon0(iso: string): number {
  return (new Date(`${iso}T00:00:00Z`).getUTCDay() + 6) % 7;
}

/** Which services run on an ISO date: `calendar.txt`'s weekdays within its
 * date range, overridden by `calendar_dates.txt`. A feed with neither runs
 * every service every day. Mirrors `Calendar.runs`. */
export function calendarRuns(cal: CalendarJson, service: string, iso: string): boolean {
  const key = isoKey(iso);
  const added = cal.changed[key]?.[service];
  if (added !== undefined) return added;
  const weekly = cal.weekly;
  if (Object.keys(weekly).length === 0 && Object.keys(cal.changed).length === 0) return true;
  const row = weekly[service];
  if (!row) return false;
  const [days, first, last] = row;
  return days.includes(weekdayMon0(iso)) && String(first) <= key && key <= String(last);
}

/** Every trip that calls at the same stops in the same order. `times` is one
 * row per trip, one column per stop, in seconds since the service day's
 * midnight, rows sorted by departure. `service` indexes each row's service
 * into the timetable's `services`; a pattern of a single day (`on`) has none.
 */
export class Pattern {
  constructor(
    readonly route: string,
    readonly stops: Int32Array,
    readonly times: number[][],
    readonly service: Int32Array | null,
  ) {}

  /** The trips running on the day before, the day and the day after -
   * `runs` holding each day's services - as one day's pattern in seconds
   * since its midnight. The day before's count only past that midnight. */
  running(runs: boolean[][]): Pattern {
    const before: number[][] = [];
    const today: number[][] = [];
    const after: number[][] = [];
    for (let r = 0; r < this.times.length; r++) {
      if (runs[0]![this.service![r]!]) before.push(this.times[r]!);
      if (runs[1]![this.service![r]!] ) today.push(this.times[r]!);
      if (runs[2]![this.service![r]!]) after.push(this.times[r]!);
    }
    const day = 86400;
    const rows = [
      ...before.filter((row) => row[row.length - 1]! >= day).map((row) => row.map((t) => t - day)),
      ...today,
      ...after.map((row) => row.map((t) => t + day)),
    ];
    // Stable by first departure; the tie-break is explicit (JS sort is
    // stable since ES2019, but the port must not lean on it).
    const order = rows.map((_, i) => i);
    order.sort((a, b) => (rows[a]![0] === rows[b]![0] ? a - b : rows[a]![0]! - rows[b]![0]!));
    return new Pattern(this.route, this.stops, order.map((i) => rows[i]!), null);
  }
}

/** The scheduled city, as trips grouped into patterns. Stops are timetable
 * indexes into `stopIds`; services index into `services`. */
export class Timetable {
  constructor(
    readonly stopIds: string[],
    readonly services: string[],
    readonly calendar: CalendarJson,
    readonly patterns: Pattern[],
  ) {}

  static fromBundle(bundle: {
    stopIds: string[];
    services: string[];
    calendar: CalendarJson;
    patterns: { r: string; s: string[]; t: number[][]; v: number[] }[];
  }): Timetable {
    const stopIndex = new Map(bundle.stopIds.map((s, i) => [s, i] as const));
    const patterns = bundle.patterns.map(
      (p) =>
        new Pattern(
          p.r,
          Int32Array.from(p.s.map((s) => stopIndex.get(s) ?? -1)),
          p.t.map((row) => [...row]),
          Int32Array.from(p.v),
        ),
    );
    return new Timetable(bundle.stopIds, [...bundle.services], bundle.calendar, patterns);
  }

  /** The timetable as it runs on the day starting at `midnight`, whose
   * yesterday/today/tomorrow are `days`. See `Pattern.running`. */
  on(midnight: number, days: [string, string, string]): DayTimetable {
    void midnight;
    const runs = days.map((day) => this.services.map((s) => calendarRuns(this.calendar, s, day)));
    return new DayTimetable(this.patterns.map((pat) => pat.running(runs as boolean[][])));
  }
}

/** One service day of patterns, in seconds since its midnight */
export class DayTimetable {
  constructor(readonly patterns: Pattern[]) {}

  byRoute(): Map<string, Pattern[]> {
    const out = new Map<string, Pattern[]>();
    for (const pat of this.patterns) {
      const got = out.get(pat.route);
      if (got) got.push(pat);
      else out.set(pat.route, [pat]);
    }
    return out;
  }
}
