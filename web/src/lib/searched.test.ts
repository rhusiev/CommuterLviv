import { beforeEach, describe, expect, test } from "vitest";
import { heldSearched, holdSearched, SEARCHED_KEPT, SEARCHED_SHOWN } from "./searched";

describe("the recent picks of a search", () => {
  beforeEach(() => localStorage.removeItem("commuterlviv.searched"));

  test("are the latest first, a pick again moved up rather than listed twice", () => {
    holdSearched({ stop: "s1" });
    holdSearched({ name: "Park", lat: 49.82, lon: 24.02 });
    holdSearched({ stop: "s1" });

    expect(heldSearched()).toEqual([{ stop: "s1" }, { name: "Park", lat: 49.82, lon: 24.02 }]);
  });

  test("keep more than are offered at a glance, for the Recent list", () => {
    expect(SEARCHED_KEPT).toBeGreaterThan(SEARCHED_SHOWN);
  });

  test("keep only the last few", () => {
    for (let i = 0; i < SEARCHED_KEPT + 2; i++) holdSearched({ stop: `s${i}` });

    const latest = Array.from({ length: SEARCHED_KEPT }, (_, i) => `s${SEARCHED_KEPT + 1 - i}`);
    expect(heldSearched().map((s) => ("stop" in s ? s.stop : ""))).toEqual(latest);
  });

  test("start over from anything unreadable", () => {
    localStorage.setItem("commuterlviv.searched", "{not json");

    expect(heldSearched()).toEqual([]);
  });
});
