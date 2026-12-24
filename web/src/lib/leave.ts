import { clock } from "./eta";
import { t } from "./i18n";

/** How far behind the clock a time set for today still means now: typed as
 *  the minute it is, it may pass before Find is pressed */
const NOW_SLACK_MS = 5 * 60_000;
const DAY_MS = 86_400_000;
/** The last day, counted from today, any time of which the server still
 *  plans: it plans 30 days ahead */
export const LAST_DAY = 29;
/** What the time's − and + move it by, minutes */
export const STEP_MIN = 15;
const DAY_MIN = 24 * 60;

const pad = (n: number) => String(n).padStart(2, "0");

/** The local day, no zone: "2026-12-23" */
export const dayValue = (d: Date) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;

/** `day` as a local midnight */
export const dayDate = (day: string) => {
  const [y, m, d] = day.split("-").map(Number);
  return new Date(y!, m! - 1, d!);
};

/** The day `ahead` days after `now`'s */
export const dayAhead = (now: Date, ahead: number) =>
  dayValue(new Date(now.getFullYear(), now.getMonth(), now.getDate() + ahead));

/** Days from `now`'s day to `d`'s, by the calendar: a day the clocks change is
 *  23 or 25 hours long */
export const daysAhead = (d: Date, now: Date) =>
  Math.round(
    (Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) -
      Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())) /
      DAY_MS,
  );

/** When to leave as the rider set it: a day, and a time of day in minutes or
 *  none. Null is today with no time, which is now and stays the present. The
 *  two parts are set apart, so a day picked never brings a time with it and a
 *  time cleared keeps its day */
export type Leaving = { day: string; time: number | null } | null;

/** What a `Leaving` comes to at a moment: now, unix seconds, or not yet a time
 *  to search by - a later day without its time, or a time today long passed */
export type LeaveAt = { kind: "now" } | { kind: "at"; at: number } | { kind: "needsTime" } | { kind: "passed" };

/** A day gone by is today: tomorrow picked at 23:50 is meant still at 00:10 */
const dayOf = (leaving: Leaving, now: Date) =>
  leaving === null || daysAhead(dayDate(leaving.day), now) <= 0 ? dayValue(now) : leaving.day;

/** `leaving` as it reads at `now`, with today and no time as null */
export function settled(leaving: Leaving, now: Date): Leaving {
  const day = dayOf(leaving, now);
  return leaving === null || (leaving.time === null && day === dayValue(now)) ? null : { day, time: leaving.time };
}

/** What `leaving` comes to at `now`. The current minute, and one just past,
 *  are now */
export function leaveAt(leaving: Leaving, now: Date): LeaveAt {
  const day = dayOf(leaving, now);
  const time = leaving?.time ?? null;
  if (time === null) return day === dayValue(now) ? { kind: "now" } : { kind: "needsTime" };
  const at = dayDate(day);
  at.setHours(Math.floor(time / 60), time % 60);
  const minute = new Date(now);
  minute.setSeconds(0, 0);
  const behind = minute.getTime() - at.getTime();
  if (behind < 0) return { kind: "at", at: Math.round(at.getTime() / 1000) };
  return behind < NOW_SLACK_MS ? { kind: "now" } : { kind: "passed" };
}

/** A time of day typed as "9", "09", "930", "0930", "9:30", "9.30" or "7:5":
 *  minutes after midnight, or null for anything else. Read on the 24 h clock
 *  only. One digit after a colon is the minutes, "7:5" 07:05 */
export function parseClock(typed: string): number | null {
  const s = typed.trim();
  const parts = /^(\d{1,2})[:.](\d{1,2})$/.exec(s) ?? /^(\d{1,2}?)(\d{2})?$/.exec(s);
  if (!parts || parts[1] === "") return null;
  const h = Number(parts[1]);
  const m = parts[2] === undefined ? 0 : Number(parts[2]);
  return h < 24 && m < 60 ? h * 60 + m : null;
}

/** Whether `typed` is a whole time, taken as it is typed; anything shorter
 *  waits for the field to be left, so "1" is not taken for 01:00 on the way
 *  to "13:00" */
export const wholeClock = (typed: string) => /^(\d{1,2}[:.]\d{2}|\d{4})$/.test(typed.trim()) && parseClock(typed) !== null;

/** Minutes after midnight on the 24 h clock, "09:05" */
export const clockOf = (time: number) => `${pad(Math.floor(time / 60))}:${pad(time % 60)}`;

/** The time a step of the − or + takes `time` to: exactly `STEP_MIN` on, or
 *  back, as the buttons say; from no time, from the present. "now" where a
 *  step back reaches the present of today, null where there is no step */
export function stepped(time: number | null, delta: 1 | -1, today: boolean, now: Date): number | "now" | null {
  const present = now.getHours() * 60 + now.getMinutes();
  if (time === null && delta < 0 && today) return null;
  const next = (time ?? present) + delta * STEP_MIN;
  if (next < 0 || next >= DAY_MIN) return null;
  return today && next <= present ? "now" : next;
}

/** `d`'s day in the rider's words: "Today", "Tomorrow", "Wed 23 Dec" */
export const dayName = (d: Date, now: Date) => {
  const ahead = daysAhead(d, now);
  return ahead <= 0 ? t.today : ahead === 1 ? t.tomorrow : t.shortDay(d);
};

/** Asked before following a journey that leaves at `at`, mid-sentence:
 *  "This journey leaves tomorrow at 09:00" */
export const followLaterTitle = (at: number, now: Date) => {
  const day = new Date(at * 1000);
  return t.followLaterTitle(daysAhead(day, now), t.shortDay(day), clock(at));
};

/** A leave time whole, "Wed 23 Dec 18:03" */
export const leaveName = (at: number, now: Date) => `${dayName(new Date(at * 1000), now)} ${clock(at)}`;
