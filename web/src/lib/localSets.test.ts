import { describe, expect, test } from "vitest";

import { clearLocalSets, loadLocalSets, localSetsKey, saveLocalSets } from "./localSets";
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

  test("survives the mode switch, under the guest key", () => {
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

  test("a guest and an account keep separate lists", () => {
    const guest = { sets: [], active: null, pins: ["g"], places: [] };
    const rider = { sets: [], active: null, pins: ["r"], places: [] };
    saveLocalSets(guest);
    saveLocalSets(rider, "olena");

    expect(loadLocalSets()).toEqual(guest);
    expect(loadLocalSets("olena")).toEqual(rider);
    expect(localSetsKey()).toBe("commuterlviv.local.sets");
    expect(localSetsKey("olena")).not.toBe(localSetsKey());

    clearLocalSets("olena");
    expect(loadLocalSets("olena")).toEqual({ sets: [], active: null, pins: [], places: [] });
    expect(loadLocalSets()).toEqual(guest);
  });

  test("refuses what an older write left", () => {
    localStorage.setItem("commuterlviv.local.sets", "{broken");
    expect(loadLocalSets()).toEqual({ sets: [], active: null, pins: [], places: [] });
    localStorage.setItem("commuterlviv.local.sets", JSON.stringify({ sets: [] }));
    expect(loadLocalSets()).toEqual({ sets: [], active: null, pins: [], places: [] });
  });
});
