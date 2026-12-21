/** The offline planner against the made-up city both the Dart and the
 * TypeScript ports are checked with: every search in `tests/plan_cases.json`
 * must answer exactly as the server does - same options, order, legs, stops,
 * backups and times. `pts` is left out: where a leg is drawn is a rendering
 * concern. See `tests/plan_cases_test.py`, which writes the fixture; this
 * test never regenerates it.
 */
import { readFileSync } from "node:fs";
import { describe, expect, test } from "vitest";

import { bundleDepartures } from "./departures";
import { fixtureDayOf, LocalPlanner } from "./local";
import type { Catalog, Journey, Plan } from "../types";

interface FixtureCase {
  name: string;
  from: [number, number];
  to: [number, number];
  at: number;
  speed: number;
  hurry: number | null;
  avoid: string[];
  close: boolean;
  answer: Plan;
}

interface Fixture {
  now: number;
  midnight: number;
  days: [string, string, string];
  bundle: Parameters<typeof LocalPlanner.fromBundle>[0];
  catalog?: Catalog;
  cases: FixtureCase[];
  departures: { route: string; stop: string; now: number; dep: number[] }[];
}

/** `CLV_PLAN_CASES` points the same test at a real-city parity file from
 *  `python -m commuterlviv plan --parity`; nothing in the test changes. */
const casesPath =
  process.env.CLV_PLAN_CASES ??
  new URL("../../../../tests/plan_cases.json", import.meta.url).pathname;

const fixture = JSON.parse(readFileSync(casesPath, "utf-8")) as Fixture;

/** The fixture carries the catalog the server answered with, so wire indexes
 * match; a hand-built one keeps older fixture files readable. */
function fixtureCatalog(): Catalog {
  if (fixture.catalog) return fixture.catalog;
  const routes = [...new Set(fixture.bundle.patterns.map((p) => p.r))].map((id) => ({
    id,
    short: id,
    long: id,
    type: "bus",
  }));
  return {
    routes,
    stops: fixture.bundle.stopIds.map((id, i) => ({
      id,
      name: id,
      code: "",
      lat: fixture.bundle.at.lat[i]!,
      lon: fixture.bundle.at.lon[i]!,
      routes: [],
    })),
  };
}

/** The service day pinned to the fixture: whole days from its midnight, ISO
 * dates from its today, so the test passes in any runner zone. */
const dayOf = fixtureDayOf(fixture.midnight, fixture.days[1]!);

const planner = () =>
  LocalPlanner.fromBundle(fixture.bundle, fixtureCatalog(), {
    clock: () => fixture.now,
    dayOf,
  });

const stripPts = (plan: Plan): Plan => ({
  ...plan,
  options: plan.options.map((o) => ({
    ...o,
    legs: o.legs.map(({ pts: _pts, ...leg }) => leg),
  })),
});

describe("plan cases", () => {
  for (const c of fixture.cases) {
    test(c.name, async () => {
      const got = stripPts(
        await planner().plan(c.from, c.to, c.at, c.speed, c.hurry, c.avoid, c.close),
      );
      expect(got).toEqual(c.answer);
    });
  }

  test("departures match the bundle", () => {
    for (const d of fixture.departures) {
      expect(bundleDepartures(fixture.bundle, d.route, d.stop, fixture.midnight, [fixture.days[0]!, fixture.days[1]!])).toEqual(
        d.dep,
      );
    }
  });

  test("a v: 1 bundle is refused by name", () => {
    expect(() => planner().bundleVersion).not.toThrow();
    expect(() =>
      LocalPlanner.fromBundle({ ...fixture.bundle, v: 1 }, fixtureCatalog(), {
        clock: () => fixture.now,
        dayOf,
      }),
    ).toThrow(/bundle v is 1/);
  });

  test("a changed constant is refused by name", () => {
    expect(() =>
      LocalPlanner.fromBundle(
        {
          ...fixture.bundle,
          planner: {
            ...fixture.bundle.planner,
            constants: { ...fixture.bundle.planner.constants, backupWindow: 2700.5 },
          },
        },
        fixtureCatalog(),
        { clock: () => fixture.now, dayOf },
      ),
    ).toThrow(/constant backupWindow/);
  });

  test("a second backup returns the shape the wire serves", async () => {
    const p = planner();
    // The first option with a backup behind any of its legs
    let held: Plan | null = null;
    let option = -1;
    let leg = -1;
    for (const c of fixture.cases) {
      const plan = await p.plan(c.from, c.to, c.at, c.speed, c.hurry, c.avoid, c.close);
      const i = plan.options.findIndex((o) => o.legs.some((l) => (l.backups?.length ?? 0) > 0));
      if (i >= 0) {
        held = plan;
        option = i;
        leg = plan.options[i]!.legs.findIndex((l) => (l.backups?.length ?? 0) > 0);
        break;
      }
    }
    expect(held, "no case has backups").not.toBeNull();
    const chosen = held!.options[option]!.legs[leg]!;
    expect(chosen.kind).toBe("ride");
    const back = (chosen.backups ?? [])[0]!;
    const built = await p.backup(held!, option, leg, 0);
    // The shape the wire serves: legs up to the boarding stop, then the
    // backup's own legs
    expect(built.legs.length).toBeGreaterThan(0);
    const rides = built.legs.filter((l) => l.kind === "ride");
    expect(rides.length).toBeGreaterThan(0);
    for (const r of rides) {
      expect(r.dep).toBeGreaterThanOrEqual(chosen.dep);
      expect(r.live).toBe(false);
      expect(r.confidence).toBe("schedule");
    }
    expect(built.arr).toBe(back.arr);
    expect(built.dep).toBe(held!.options[option]!.dep);
    if (back.option !== undefined && back.option >= 0) {
      const other: Journey = held!.options[back.option]!;
      expect(rides.map((r) => [r.route, r.dep, r.arr, r.a, r.b])).toEqual(
        other.legs.filter((l) => l.kind === "ride").map((r) => [r.route, r.dep, r.arr, r.a, r.b]),
      );
    }
  });
});

describe("with the timetable off", () => {
  const c = fixture.cases.find((x) => x.answer.options.some((o) => o.rides > 0))!;
  const rides = async (clock: number, at: number | null) => {
    const local = LocalPlanner.fromBundle(fixture.bundle, fixtureCatalog(), { clock: () => clock, dayOf });
    const { options } = await local.plan(c.from, c.to, at, c.speed, c.hurry, c.avoid, c.close, false);
    return options.flatMap((o) => o.legs.filter((leg) => leg.kind === "ride"));
  };

  test("a journey leaving now rides nothing, as no vehicle is tracked here", async () => {
    expect(await rides(c.at, null)).toEqual([]);
  });

  test("a later one rides what leaves after vehicles could be tracked", async () => {
    const got = await rides(c.at - 40 * 60, c.at);
    expect(got.length).toBeGreaterThan(0);
    expect(got.every((leg) => leg.dep >= c.at + 5 * 60)).toBe(true);
  });

  test("one on another day answers as with the timetable on", async () => {
    const local = LocalPlanner.fromBundle(fixture.bundle, fixtureCatalog(), {
      clock: () => c.at - 86400,
      dayOf,
    });
    const got = await local.plan(c.from, c.to, c.at, c.speed, c.hurry, c.avoid, c.close, false);
    expect(stripPts(got)).toEqual(stripPts(c.answer));
  });
});
