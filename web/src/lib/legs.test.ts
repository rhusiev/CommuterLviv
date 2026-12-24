import { describe, expect, test } from "vitest";
import {
  BETTER_S,
  betterPlan,
  current,
  liveJourney,
  listedAs,
  liveRows,
  partMinutes,
  riddenBy,
  rows,
  samePlan,
  sameRides,
  underWay,
  WAIT_MIN_S,
} from "./legs";
import { spanMins } from "./eta";
import type { Progress } from "./follow";
import type { Arrival, Journey, Leg } from "./types";

const T0 = 1_790_000_000;
const MIN_S = 60;

const walk = (dep: number, arr: number, a: number, b: number): Leg => ({ kind: "walk", dep, arr, a, b });
const ride = (dep: number, arr: number, a: number, b: number, route = 7): Leg => ({
  kind: "ride",
  dep,
  arr,
  a,
  b,
  route,
});

/** Door to stop 1, route 7 to stop 2, change on foot to stop 3, route 9 to
 *  stop 4, walk to the door - `waits` seconds at stop 1 and `change` at 3 */
const journey = (waits: number, change: number): Journey => {
  const r1 = T0 + 5 * MIN_S + waits;
  const w2 = r1 + 10 * MIN_S;
  const r2 = w2 + 2 * MIN_S + change;
  return {
    dep: T0,
    arr: r2 + 15 * MIN_S,
    rides: 2,
    live: true,
    confidence: "live",
    backup: 0,
    legs: [
      walk(T0, T0 + 5 * MIN_S, -1, 1),
      ride(r1, w2, 1, 2),
      walk(w2, w2 + 2 * MIN_S, 2, 3),
      ride(r2, r2 + 10 * MIN_S, 3, 4, 9),
      walk(r2 + 10 * MIN_S, r2 + 15 * MIN_S, 4, -1),
    ],
  };
};

describe("rows", () => {
  test("lists each leg with a wait before a ride a minute or more later", () => {
    const j = journey(3 * MIN_S, WAIT_MIN_S);

    const got = rows(j);

    expect(got.map((r) => [r.kind, r.leg])).toEqual([
      ["walk", 0],
      ["wait", 1],
      ["ride", 1],
      ["walk", 2],
      ["wait", 3],
      ["ride", 3],
      ["walk", 4],
    ]);
    expect(got[1]).toMatchObject({ dep: j.legs[0]!.arr, arr: j.legs[1]!.dep, at: 1 });
    expect(got[5]).toMatchObject({ route: 9, a: 3, b: 4 });
  });

  test("a gap under a minute gets no wait", () => {
    const got = rows(journey(WAIT_MIN_S - 1, 0));
    expect(got.some((r) => r.kind === "wait")).toBe(false);
  });

  test("only the walk between two rides is a change", () => {
    const got = rows(journey(0, 0)).filter((r) => r.kind === "walk");
    expect(got.map((r) => [r.to, r.change])).toEqual([
      [1, false],
      [3, true],
      [-1, false],
    ]);
  });

  test("a journey begun on board has no wait before its first ride", () => {
    const j = journey(0, 0);
    const got = rows({ ...j, aboard: true, legs: j.legs.slice(1) });
    expect(got[0]).toMatchObject({ kind: "ride", leg: 0 });
  });
});

/** `journey(0, 0)` with no walk from the door to stop 1 nor from stop 4 to
 *  the door: both ends are stops */
const stopToStop = (): Journey => {
  const j = journey(3 * MIN_S, 0);
  const legs = j.legs.map((l, i) =>
    i === 0 ? { ...l, arr: l.dep } : i === 4 ? { ...l, dep: l.arr - 5 * MIN_S, arr: l.arr - 5 * MIN_S } : l,
  );
  return { ...j, legs, arr: legs[4]!.arr };
};

describe("rows of empty walks", () => {
  test("a walk the plan gives no time is not listed", () => {
    const got = rows(stopToStop());

    expect(got.map((r) => [r.kind, r.leg])).toEqual([
      ["wait", 1],
      ["ride", 1],
      ["walk", 2],
      ["ride", 3],
    ]);
  });

  test("a planned walk is listed while live times end it now", () => {
    const j = journey(0, 0);
    const end = j.legs[0]!;

    const got = liveRows(j, { now: end.arr, stage: { kind: "walk", leg: 0 }, left: 0, arrivals: {} });

    expect(got[0]).toMatchObject({ kind: "walk", leg: 0 });
  });

  test("on an empty walk the next step is the one under way", () => {
    const list = rows(stopToStop());

    expect(list[current(list, { kind: "walk", leg: 0 })]).toMatchObject({ kind: "wait", leg: 1 });
    expect(current(list, { kind: "walk", leg: 4 })).toBe(list.length);
  });
});

describe("liveRows", () => {
  /** A walk north along a meridian, a point every ~111 m */
  const STEP = 0.001;
  const walking = (): Journey => {
    const j = journey(3 * MIN_S, 0);
    j.legs[0] = {
      ...j.legs[0]!,
      pts: [0, 1, 2, 3, 4].map((i) => [49.8 + i * STEP, 24.0]),
    };
    return j;
  };
  const arrival = (route: number, veh: number, t: number): Arrival => ({ route, veh, t });

  test("the walk under way ends when the metres left take it", () => {
    const j = walking();
    const now = T0 + 4 * MIN_S;
    const got = liveRows(j, {
      now,
      stage: { kind: "walk", leg: 0 },
      left: 222,
      arrivals: {},
    });

    // Half the ~445 m line left at the pace it was planned at: half of 5 min
    expect(got[0]!.kind).toBe("walk");
    expect(got[0]!.arr).toBeCloseTo(now + 150, 0);
  });

  test("a ride's arrival and the walk after it follow its prediction", () => {
    const j = journey(3 * MIN_S, 0);
    const now = T0 + 6 * MIN_S;
    const got = liveRows(j, {
      now,
      stage: { kind: "ride", leg: 1, veh: 42 },
      left: 0,
      arrivals: {
        1: [arrival(7, 42, T0 + 5 * MIN_S)],
        2: [arrival(7, 42, T0 + 20 * MIN_S)],
      },
    });

    expect(got.find((r) => r.kind === "ride" && r.leg === 1)).toMatchObject({
      arr: T0 + 20 * MIN_S,
    });
    expect(got.find((r) => r.kind === "walk" && r.leg === 2)).toMatchObject({
      dep: T0 + 20 * MIN_S,
      arr: T0 + 22 * MIN_S,
    });
    expect(got[got.length - 1]!.arr).toBe(T0 + 37 * MIN_S);
  });

  test("the live journey carries the same times its rows do", () => {
    const j = journey(3 * MIN_S, 0);
    const plan = {
      now: T0 + 6 * MIN_S,
      stage: { kind: "ride", leg: 1, veh: 42 } as const,
      left: 0,
      arrivals: {
        1: [arrival(7, 42, T0 + 5 * MIN_S)],
        2: [arrival(7, 42, T0 + 20 * MIN_S)],
      },
    };
    const got = liveJourney(j, plan);
    const rows = liveRows(j, plan);

    // The ride under way keeps its boarding; its getting in and all after
    // it follow the prediction, exactly as the steps list them
    expect(got.legs[1]).toMatchObject({ dep: j.legs[1]!.dep, arr: T0 + 20 * MIN_S });
    expect(got.legs[1]!.arr).toBe(rows.find((r) => r.kind === "ride" && r.leg === 1)!.arr);
    expect(got.legs[2]).toMatchObject({ dep: T0 + 20 * MIN_S, arr: T0 + 22 * MIN_S });
    expect({ dep: got.dep, arr: got.arr }).toEqual({
      dep: j.legs[0]!.dep,
      arr: rows[rows.length - 1]!.arr,
    });
    // Nothing under way, nothing made live
    expect(liveJourney(j, { now: T0, stage: null, left: 0, arrivals: {} })).toBe(j);
  });

  test("a ride waited for takes its times from the prediction, and the door moves", () => {
    const got = liveRows(journey(3 * MIN_S, 0), {
      now: T0 + 9 * MIN_S,
      stage: { kind: "wait", leg: 1 },
      left: 0,
      arrivals: {
        1: [arrival(7, 42, T0 + 12 * MIN_S)],
        2: [arrival(7, 42, T0 + 22 * MIN_S)],
      },
    });

    expect(got.find((r) => r.kind === "wait" && r.leg === 1)).toMatchObject({
      dep: T0 + 5 * MIN_S,
      arr: T0 + 12 * MIN_S,
    });
    expect(got.find((r) => r.kind === "ride" && r.leg === 1)).toMatchObject({
      dep: T0 + 12 * MIN_S,
      arr: T0 + 22 * MIN_S,
    });
    expect(got[got.length - 1]!.arr).toBe(T0 + 39 * MIN_S);
  });

  test("a journey planned for later and followed now did its first walk just now", () => {
    const tomorrow = 24 * 60 * MIN_S;
    const j = journey(3 * MIN_S, 0);
    const later = { ...j, legs: j.legs.map((l) => ({ ...l, dep: l.dep + tomorrow, arr: l.arr + tomorrow })) };
    const now = T0 + 2 * MIN_S;
    const got = liveRows(later, { now, stage: { kind: "wait", leg: 1 }, left: 0, arrivals: {} });

    expect(got[0]).toMatchObject({ kind: "walk", dep: now - 5 * MIN_S, arr: now });
  });

  test("a ride waited for at a terminus leaves when the bus leaves, not when it gets in", () => {
    // Stop 1 ends the bus's last trip and starts its next: it is listed
    // getting in at 11 (the row that ends the trip) and leaving at 14
    const got = liveRows(journey(3 * MIN_S, 0), {
      now: T0 + 9 * MIN_S,
      stage: { kind: "wait", leg: 1 },
      left: 0,
      arrivals: {
        1: [{ ...arrival(7, 42, T0 + 11 * MIN_S), ends: true }, arrival(7, 42, T0 + 14 * MIN_S)],
        2: [arrival(7, 42, T0 + 22 * MIN_S)],
      },
    });

    expect(got.find((r) => r.kind === "ride" && r.leg === 1)).toMatchObject({
      dep: T0 + 14 * MIN_S,
      arr: T0 + 22 * MIN_S,
    });
  });

  test("a waited ride takes the bus that leaves first, not its planned vehicle's next lap", () => {
    const j = journey(3 * MIN_S, 0);
    j.legs[1] = { ...j.legs[1]!, veh: 42 };
    const got = liveRows(j, {
      now: T0 + 10 * MIN_S,
      stage: { kind: "wait", leg: 1 },
      left: 0,
      arrivals: {
        // The planned vehicle is between the stops: its next lap is all that
        // is left at the boarding stop, while it reaches the alight stop now
        1: [
          { ...arrival(7, 42, T0 + 15 * MIN_S), planned: true },
          arrival(7, 8, T0 + 12 * MIN_S),
        ],
        2: [arrival(7, 42, T0 + 14 * MIN_S), arrival(7, 8, T0 + 22 * MIN_S)],
      },
    });

    expect(got.find((r) => r.kind === "ride" && r.leg === 1)).toMatchObject({
      dep: T0 + 12 * MIN_S,
      arr: T0 + 22 * MIN_S,
    });
  });

  test("the alight arrival is the trip boarded, not an earlier row of its vehicle", () => {
    const j = journey(0, 0);
    j.legs[1] = { ...j.legs[1]!, veh: 42 };
    const got = liveRows(j, {
      now: T0 + 4 * MIN_S,
      stage: { kind: "walk", leg: 0 },
      left: 0,
      arrivals: {
        1: [arrival(7, 42, T0 + 5 * MIN_S)],
        2: [
          arrival(7, 42, T0 + 4.5 * MIN_S),
          arrival(7, 42, T0 + 20 * MIN_S),
          arrival(7, 8, T0 + 14 * MIN_S),
        ],
      },
    });

    expect(got.find((r) => r.kind === "ride" && r.leg === 1)).toMatchObject({
      dep: T0 + 5 * MIN_S,
      arr: T0 + 20 * MIN_S,
    });
  });

  test("a vehicle five seconds before the walk ends is shown at the walk's end", () => {
    const j = journey(0, 0);
    j.legs[1] = { ...j.legs[1]!, veh: 42 };
    const got = liveRows(j, {
      now: T0 + 4 * MIN_S,
      stage: { kind: "walk", leg: 0 },
      left: 0,
      arrivals: {
        1: [arrival(7, 42, T0 + 4 * MIN_S - 5)],
        2: [arrival(7, 42, T0 + 14 * MIN_S)],
      },
    });

    expect(got.find((r) => r.kind === "ride" && r.leg === 1)).toMatchObject({
      dep: T0 + 4 * MIN_S,
      arr: T0 + 14 * MIN_S,
    });
  });

  test("a planned vehicle that is gone is replaced by the route's next one", () => {
    const j = journey(0, 0);
    const now = T0 + 4 * MIN_S;
    const got = liveRows(j, {
      now,
      stage: { kind: "walk", leg: 0 },
      left: 0,
      arrivals: {
        1: [arrival(7, 8, T0 + 8 * MIN_S)],
        2: [arrival(7, 8, T0 + 18 * MIN_S)],
      },
    });

    expect(got.find((r) => r.kind === "ride" && r.leg === 1)).toMatchObject({
      dep: T0 + 8 * MIN_S,
      arr: T0 + 18 * MIN_S,
    });
  });
});

describe("partMinutes", () => {
  test("the parts are read off the shown clock times and sum to the headline", () => {
    const j: Journey = {
      dep: T0,
      arr: T0 + 36 + 816 + 396 + 36,
      rides: 1,
      live: true,
      confidence: "live",
      backup: 0,
      legs: [
        walk(T0, T0 + 36, -1, 1),
        ride(T0 + 36 + 816, T0 + 36 + 816 + 396, 1, 2),
        walk(T0 + 36 + 816 + 396, T0 + 36 + 816 + 396 + 36, 2, -1),
      ],
    };

    const parts = partMinutes(j);

    // 36 s walks inside one clock minute show 0, as their two clock times do;
    // rounded on their own the parts read 1 + 13 + 6 + 1, and the ride's
    // shown time was not the leave time plus the walk and the wait
    expect(parts.map((p) => [p.kind, p.minutes])).toEqual([
      ["walk", 0],
      ["wait", 14],
      ["ride", 7],
      ["walk", 0],
    ]);
    expect(parts.reduce((a, p) => a + p.minutes, 0)).toBe(spanMins(j.dep, j.arr));
    const minute = (s: number) => Math.floor(s / 60);
    expect(minute(j.dep) + parts[0]!.minutes + parts[1]!.minutes).toBe(minute(j.legs[1]!.dep));
  });

  test("a wait too short to list rides on its ride's minutes", () => {
    const j: Journey = {
      dep: T0,
      arr: T0 + 5 * MIN_S + 30 + 10 * MIN_S + 5 * MIN_S,
      rides: 1,
      live: true,
      confidence: "live",
      backup: 0,
      legs: [
        walk(T0, T0 + 5 * MIN_S, -1, 1),
        ride(T0 + 5 * MIN_S + 30, T0 + 5 * MIN_S + 30 + 10 * MIN_S, 1, 2),
        walk(T0 + 5 * MIN_S + 30 + 10 * MIN_S, T0 + 5 * MIN_S + 30 + 15 * MIN_S, 2, -1),
      ],
    };

    const parts = partMinutes(j);

    expect(parts.map((p) => p.kind)).toEqual(["walk", "ride", "walk"]);
    expect(parts.reduce((a, p) => a + p.minutes, 0)).toBe(20);
    // The hidden 30 s wait is in the ride's minutes, from the walk's shown end
    // to the ride's: the parts sum to the displayed span of 20, not 21
    expect(parts[1]!.minutes).toBe(10);
  });
});

describe("betterPlan", () => {
  const option = (arr: number): Journey => ({ ...journey(0, 0), arr });

  test("keeps a plan that still works unless another is clearly sooner", () => {
    expect(betterPlan(1000, [option(1000 - BETTER_S + 1)], false)).toBeNull();
    expect(betterPlan(1000, [option(1000 - BETTER_S)], false)?.arr).toBe(1000 - BETTER_S);
  });

  test("takes the best there is when the plan is broken", () => {
    expect(betterPlan(1000, [option(5000)], true)?.arr).toBe(5000);
    expect(betterPlan(1000, [], true)).toBeNull();
  });
});

describe("samePlan", () => {
  test("is the same legs with the same times", () => {
    expect(samePlan(journey(0, 0), journey(0, 0))).toBe(true);
    expect(samePlan(journey(0, 0), journey(1, 0))).toBe(false);
  });
});

describe("current", () => {
  const list = rows(journey(3 * MIN_S, 0));

  test("waiting is on the wait, riding on the ride", () => {
    expect(list[current(list, { kind: "wait", leg: 1 })]!.kind).toBe("wait");
    expect(list[current(list, { kind: "ride", leg: 1, veh: null })]!.kind).toBe("ride");
  });

  test("waiting for a ride with no wait listed is on the ride", () => {
    expect(list[current(list, { kind: "wait", leg: 3 })]).toMatchObject({ kind: "ride", leg: 3 });
  });

  test("arrived is on no row", () => {
    expect(current(list, { kind: "arrived" })).toBe(-1);
  });
});

describe("riddenBy", () => {
  test("is the vehicles the rides are planned on, and none for a ride on the timetable alone", () => {
    const j = journey(0, 0);
    j.legs[1] = { ...j.legs[1]!, veh: 412 };
    j.legs[3] = { ...j.legs[3]!, veh: null };

    expect([...riddenBy(j)]).toEqual([412]);
  });

  test("is no vehicle while no journey is drawn", () => {
    expect(riddenBy(null).size).toBe(0);
  });
});

describe("underWay", () => {
  /** A walk north along a meridian, a point every ~111 m */
  const STEP = 0.001;
  const walking = (): Journey => {
    const j = journey(0, 0);
    const pts: [number, number][] = [0, 1, 2, 3, 4].map((i) => [49.8 + i * STEP, 24.0]);
    j.legs[0] = { ...j.legs[0]!, pts };
    return j;
  };
  const progress = (stage: Progress["stage"], left: number, astray = false): Progress => ({
    stage,
    left,
    astray,
    passed: false,
    soon: false,
  });
  const HERE = { lat: 49.8015, lon: 24.0002, t: T0 + MIN_S };

  test("draws the walk under way from where I am, along what is left of its line", () => {
    const j = underWay(walking(), progress({ kind: "walk", leg: 0 }, 250), HERE);
    const pts = j.legs[0]!.pts!;

    expect(pts[0]).toEqual([HERE.lat, HERE.lon]);
    expect(pts.slice(1)).toEqual([2, 3, 4].map((i) => [49.8 + i * STEP, 24.0]));
    expect(j.legs[0]!.dep).toBe(HERE.t);
  });

  test("leaves a walk strayed from as planned", () => {
    const plan = walking();

    expect(underWay(plan, progress({ kind: "walk", leg: 0 }, 250, true), HERE).legs).toEqual(plan.legs);
  });

  test("leaves the legs already done off, once waiting or aboard", () => {
    const plan = walking();

    expect(underWay(plan, progress({ kind: "wait", leg: 1 }, 0), HERE).legs).toEqual(plan.legs.slice(1));
    expect(underWay(plan, progress({ kind: "ride", leg: 1, veh: 7 }, 0), HERE).legs).toEqual(plan.legs.slice(1));
  });

  test("leaves an arrived journey whole", () => {
    const plan = walking();

    expect(underWay(plan, progress({ kind: "arrived" }, 0), HERE)).toBe(plan);
  });
});

describe("listedAs", () => {
  const AT = 1_790_000_000;
  const option = (dep: number): Journey => ({
    dep,
    arr: dep + 900,
    rides: 1,
    live: true,
    confidence: "live",
    backup: 0,
    legs: [{ kind: "ride", dep, arr: dep + 900, a: 0, b: 1, route: 0 }],
  });

  test("lists the journey followed with its live times, marked followed", () => {
    const planned = option(AT);
    const live = option(AT + 180);

    expect(listedAs(planned, planned, live)).toEqual({ journey: live, followed: true });
    expect(listedAs(option(AT), planned, live)).toEqual({ journey: live, followed: true });
  });

  test("lists another option as it was found", () => {
    const other = option(AT + 600);

    expect(listedAs(other, option(AT), option(AT + 180))).toEqual({ journey: other, followed: false });
    expect(listedAs(other, null, null)).toEqual({ journey: other, followed: false });
  });
});

describe("sameRides", () => {
  test("is the same routes boarded at the same stops, at any time", () => {
    const j = journey(0, 0);
    const later = { ...j, legs: j.legs.map((l) => ({ ...l, dep: l.dep + 300, arr: l.arr + 300 })) };

    expect(sameRides(j, later)).toBe(true);
  });

  test("is not another route or another stop boarded at", () => {
    const j = journey(0, 0);
    const route = { ...j, legs: j.legs.map((l, i) => (i === 1 ? { ...l, route: 8 } : l)) };
    const stop = { ...j, legs: j.legs.map((l, i) => (i === 3 ? { ...l, a: 2 } : l)) };

    expect(sameRides(j, route)).toBe(false);
    expect(sameRides(j, stop)).toBe(false);
  });
});
