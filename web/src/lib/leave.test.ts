import { describe, expect, test } from "vitest";
import { clockOf, daysAhead, dayValue, leaveAt, parseClock, settled, stepped, wholeClock } from "./leave";

const NOW = new Date(2026, 11, 21, 18, 30, 40);
const TODAY = dayValue(NOW);
const TOMORROW = "2026-12-22";
const at = (...parts: [number, number, number, number, number]) => new Date(...parts).getTime() / 1000;

describe("leaving", () => {
  test("today with no time is now, and a later day with none waits for one", () => {
    expect(leaveAt(null, NOW)).toEqual({ kind: "now" });
    expect(leaveAt({ day: TODAY, time: null }, NOW)).toEqual({ kind: "now" });
    expect(leaveAt({ day: TOMORROW, time: null }, NOW)).toEqual({ kind: "needsTime" });
  });

  test("a time is on its own day, the one picked", () => {
    expect(leaveAt({ day: TOMORROW, time: 9 * 60 }, NOW)).toEqual({ kind: "at", at: at(2026, 11, 22, 9, 0) });
    expect(leaveAt({ day: TODAY, time: 18 * 60 + 31 }, NOW)).toEqual({ kind: "at", at: at(2026, 11, 21, 18, 31) });
  });

  test("the current minute, or one just past, is now; a time well past today is not tomorrow", () => {
    expect(leaveAt({ day: TODAY, time: 18 * 60 + 30 }, NOW)).toEqual({ kind: "now" });
    expect(leaveAt({ day: TODAY, time: 18 * 60 + 26 }, NOW)).toEqual({ kind: "now" });
    expect(leaveAt({ day: TODAY, time: 18 * 60 + 25 }, NOW)).toEqual({ kind: "passed" });
  });

  test("a day gone by is today", () => {
    const later = new Date(2026, 11, 22, 0, 10);
    expect(settled({ day: TODAY, time: null }, later)).toBeNull();
    expect(settled({ day: TODAY, time: 60 }, later)).toEqual({ day: TOMORROW, time: 60 });
  });

  test("a time is read on the 24 h clock only", () => {
    expect(parseClock("9")).toBe(540);
    expect(parseClock("0900")).toBe(540);
    expect(parseClock("930")).toBe(570);
    expect(parseClock("21:30")).toBe(21 * 60 + 30);
    expect(parseClock("21.30")).toBe(21 * 60 + 30);
    expect(parseClock("24:00")).toBeNull();
    expect(parseClock("9:30 PM")).toBeNull();
    expect(parseClock("9am")).toBeNull();
    // One digit after the colon is the minutes; four digits are the clock
    expect(parseClock("7:5")).toBe(7 * 60 + 5);
    expect(parseClock("730")).toBe(7 * 60 + 30);
    expect(parseClock("0730")).toBe(7 * 60 + 30);
    expect(parseClock("25:99")).toBeNull();
    expect(parseClock("7:")).toBeNull();
    expect(clockOf(21 * 60 + 5)).toBe("21:05");
  });

  test("a time typed digit by digit is taken only once whole", () => {
    expect(wholeClock("1")).toBe(false);
    expect(wholeClock("13")).toBe(false);
    expect(wholeClock("130")).toBe(false);
    expect(wholeClock("1300")).toBe(true);
    expect(wholeClock("9:05")).toBe(true);
    expect(wholeClock("2500")).toBe(false);
  });

  test("a step moves by exactly 15 min, and back past the present today is now", () => {
    expect(stepped(null, 1, true, NOW)).toBe(18 * 60 + 45);
    expect(stepped(null, -1, true, NOW)).toBeNull();
    expect(stepped(18 * 60 + 45, -1, true, NOW)).toBe("now");
    expect(stepped(9 * 60, -1, false, NOW)).toBe(8 * 60 + 45);
    expect(stepped(9 * 60 + 5, 1, false, NOW)).toBe(9 * 60 + 20);
    expect(stepped(9 * 60 + 5, -1, false, NOW)).toBe(8 * 60 + 50);
    // From now at 18:34, +15 is 18:49, not the next quarter
    expect(stepped(null, 1, true, new Date(2026, 11, 21, 18, 34))).toBe(18 * 60 + 49);
    expect(stepped(23 * 60 + 45, 1, false, NOW)).toBeNull();
    expect(stepped(0, -1, false, NOW)).toBeNull();
  });

  test("days are counted by the calendar, not by 24 hours", () => {
    expect(daysAhead(new Date(2026, 11, 22, 0, 5), NOW)).toBe(1);
    expect(daysAhead(new Date(2026, 11, 21, 23, 59), NOW)).toBe(0);
  });
});
