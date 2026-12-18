import { describe, expect, test } from "vitest";

import { clearLocalSets, guestAdoption, loadLocalSets, localSetsKey, saveLocalSets } from "./localSets";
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

  test("signing in adopts what the guest lists hold that the account lacks", () => {
    const server = {
      sets: [{ id: "s1", name: "Work", routes: ["r1"], ord: 0 }],
      active: "s1",
      pins: ["p1"],
      places: [{ name: "Home", lat: 49.8, lon: 24.0 }],
    };
    const guest = {
      sets: [
        { id: "local-1", name: "Work", routes: ["r1"], ord: 0 },
        { id: "local-2", name: "Trips", routes: ["r2", "r3"], ord: 1 },
        { id: "local-3", name: "Work", routes: ["r9"], ord: 2 },
      ],
      active: "local-2",
      pins: ["p1", "p2"],
      places: [
        { name: "Home", lat: 49.9, lon: 24.1 },
        { name: "Cabin", lat: 49.7, lon: 23.9 },
      ],
    };

    const adopt = guestAdoption(server, guest);

    expect(adopt?.pins).toEqual(["p1", "p2"]);
    // The account's own "Home" wins over the guest copy of the name
    expect(adopt?.places).toEqual([server.places[0], guest.places[1]]);
    // "Work" with the same routes is already the account's; "Trips" is new,
    // and the other "Work" (different routes) is renamed, since the server
    // rejects duplicate names outright
    expect(adopt?.create).toEqual([guest.sets[1], { ...guest.sets[2], name: "Work (2)" }]);
    expect(guestAdoption(server, { sets: [], active: null, pins: [], places: [] })).toBeNull();

    // A retry after "Work (2)" landed recognizes it instead of minting "(3)"
    const retried = guestAdoption(
      { ...server, sets: [...server.sets, { id: "s9", name: "Work (2)", routes: ["r9"], ord: 1 }] },
      guest,
    );
    expect(retried?.create.map((s) => s.name)).toEqual(["Trips"]);

    // A name past the server's 40-character limit is fitted to it
    const longAdopt = guestAdoption(server, {
      sets: [{ id: "l1", name: "x".repeat(45), routes: ["r1"], ord: 0 }],
      active: null,
      pins: [],
      places: [],
    });
    expect(longAdopt?.create[0]!.name).toHaveLength(40);
    expect(longAdopt?.create[0]!.name).toBe("x".repeat(40));

    // A fit landing on a space is trimmed as the server trims, so a retry
    // recognizes the stored 39-character name instead of resubmitting it
    const spaced = {
      sets: [{ id: "l2", name: `${"x".repeat(39)} zz`, routes: ["r1"], ord: 0 }],
      active: null,
      pins: [],
      places: [],
    };
    expect(guestAdoption(server, spaced)?.create[0]!.name).toBe("x".repeat(39));
    const landed = guestAdoption(
      {
        ...server,
        sets: [...server.sets, { id: "s8", name: "x".repeat(39), routes: ["r1"], ord: 1 }],
      },
      spaced,
    );
    expect(landed?.create).toEqual([]);
  });

  test("refuses what an older write left", () => {
    localStorage.setItem("commuterlviv.local.sets", "{broken");
    expect(loadLocalSets()).toEqual({ sets: [], active: null, pins: [], places: [] });
    localStorage.setItem("commuterlviv.local.sets", JSON.stringify({ sets: [] }));
    expect(loadLocalSets()).toEqual({ sets: [], active: null, pins: [], places: [] });
  });
});
