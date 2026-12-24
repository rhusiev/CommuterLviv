import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { AWAY_MS, HeldLeave } from "./heldLeave";

const NOON = new Date(2026, 11, 21, 12).getTime();
const TOMORROW_NINE = { day: "2026-12-22", time: 9 * 60 };

let held: HeldLeave;
beforeEach(() => {
  vi.useFakeTimers({ now: NOON });
  held = new HeldLeave();
});
afterEach(() => vi.useRealTimers());

test("a leave time outlasts a short look elsewhere", () => {
  held.hold(TOMORROW_NINE);
  held.left();
  vi.setSystemTime(NOON + AWAY_MS - 1);
  expect(held.open()).toEqual(TOMORROW_NINE);
  // the time in sight since is not time away
  vi.setSystemTime(NOON + 3 * AWAY_MS);
  expect(held.back()).toBe(false);
});

test("a leave time is now again after an hour out of sight", () => {
  held.hold(TOMORROW_NINE);
  held.left();
  vi.setSystemTime(NOON + AWAY_MS);
  expect(held.open()).toBeNull();
});

test("a planner opened past its leave time leaves now", () => {
  held.hold({ day: "2026-12-21", time: 12 * 60 + 5 });
  vi.setSystemTime(NOON + 300_000);
  expect(held.open()).toBeNull();
});

test("a later day still waiting for its time is kept", () => {
  held.hold({ day: "2026-12-22", time: null });
  expect(held.open()).toEqual({ day: "2026-12-22", time: null });
});

test("the time out of sight counts from leaving to now, and none once back", () => {
  expect(held.gone()).toBe(0);
  held.left();
  vi.setSystemTime(NOON + 61_000);
  expect(held.gone()).toBe(61_000);
  held.back();
  expect(held.gone()).toBe(0);
});
