import { describe, expect, test } from "vitest";

import { loadLocalSets, saveLocalSets } from "./localSets";
import { searchMode, setSearchMode } from "./mode";

/** The device's own copy of the account's lists, in the server's shapes */
describe("local sets", () => {
  test("starts empty", () => {
    expect(loadLocalSets()).toEqual({ sets: [], active: null, pins: [], places: [] });
  });

  test("round-trips sets, pins and places", () => {
    const sets = {
      sets: [{ id: "s1", name: "Work", routes: ["r1", "r2"], ord: 0 }],
      active: "s1",
      pins: ["p1", "p2"],
      places: [{ name: "Home", lat: 49.8, lon: 24.0 }],
    };
    saveLocalSets(sets);
    expect(loadLocalSets()).toEqual(sets);
  });

  test("survives the mode switch, under the same key", () => {
    const sets = {
      sets: [],
      active: null,
      pins: ["p1"],
      places: [{ name: "Home", lat: 49.8, lon: 24.0 }],
    };
    saveLocalSets(sets);
    setSearchMode("private");
    expect(searchMode()).toBe("private");
    expect(loadLocalSets()).toEqual(sets);
    setSearchMode("online");
    expect(loadLocalSets()).toEqual(sets);
  });

  test("refuses what an older write left", () => {
    localStorage.setItem("commuterlviv.local.sets", "{broken");
    expect(loadLocalSets()).toEqual({ sets: [], active: null, pins: [], places: [] });
    localStorage.setItem("commuterlviv.local.sets", JSON.stringify({ sets: [] }));
    expect(loadLocalSets()).toEqual({ sets: [], active: null, pins: [], places: [] });
  });
});
