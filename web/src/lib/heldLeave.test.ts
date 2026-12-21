import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { AWAY_MS, HeldLeave } from "./heldLeave";

const NOON = new Date(2026, 11, 21, 12).getTime();
const TOMORROW = NOON / 1000 + 86_400;

let held: HeldLeave;
beforeEach(() => {
  vi.useFakeTimers({ now: NOON });
  held = new HeldLeave();
});
afterEach(() => vi.useRealTimers());

test("a leave time outlasts a short look elsewhere", () => {
  held.hold(TOMORROW);
  held.left();
  vi.setSystemTime(NOON + AWAY_MS - 1);
  expect(held.open()).toBe(TOMORROW);
  // the time in sight since is not time away
  vi.setSystemTime(NOON + 3 * AWAY_MS);
  expect(held.back()).toBe(false);
});

test("a leave time is now again after an hour out of sight", () => {
  held.hold(TOMORROW);
  held.left();
  vi.setSystemTime(NOON + AWAY_MS);
  expect(held.open()).toBeNull();
});

test("a planner opened past its leave time leaves now", () => {
  held.hold(NOON / 1000 + 300);
  vi.setSystemTime(NOON + 300_000);
  expect(held.open()).toBeNull();
});
