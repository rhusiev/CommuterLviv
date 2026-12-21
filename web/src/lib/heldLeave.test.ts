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
  vi.setSystemTime(NOON + 3 * AWAY_MS);
  held.left();
  vi.setSystemTime(NOON + 4 * AWAY_MS - 1);
  expect(held.at()).toBe(TOMORROW);
});

test("a leave time is now again after an hour out of sight", () => {
  held.hold(TOMORROW);
  vi.setSystemTime(NOON + AWAY_MS);
  expect(held.at()).toBeNull();
});

test("a leave time that has passed is now", () => {
  held.hold(NOON / 1000 + 300);
  vi.setSystemTime(NOON + 300_000);
  expect(held.at()).toBeNull();
});
