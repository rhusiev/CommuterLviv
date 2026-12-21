/** The scheduled journey planner from the offline bundle: a TypeScript port of
 * the scheduled half of `commuterlviv/live/journeys.py` (`Planner.journeys`
 * without arrivals, `bundle`, `backup`, `wire`), implementing the app's
 * `Planner` interface. Aboard and live planning stay on the server in this
 * release.
 */

import { BUNDLE_VERSION, checkPlanner, type BundleJson } from "./bundle";
import { backupLegs, makeJourney, type Journey as DomainJourney } from "./journey";
import type { Planner } from "../planner";
import { hurryShare, journeys, USUAL_KMH } from "./search";
import { Stands, Transfers } from "./transfers";
import { DayTimetable, Timetable } from "./timetable";
import type { Catalog, Journey, Plan } from "../types";
import { Walk } from "./walk";
import { HURRIED, wireJourney, type WireContext } from "./wire";

/** How far ahead vehicles are tracked, seconds. Mirrors `replay.py`
 * (`HORIZON`). */
const HORIZON = 45 * 60;

/** The service day a search runs on: the unix seconds its midnight starts at
 * and its yesterday/today/tomorrow as ISO dates. */
export interface ServiceDay {
  midnight: number;
  days: [string, string, string];
}

/** Resolves the service day for a search at `now` (unix seconds). The
 * default is the page's local day; tests pin it to the fixture. */
export type DayResolver = (now: number) => ServiceDay;

const pad2 = (n: number): string => String(n).padStart(2, "0");

const isoOf = (d: Date): string => `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;

/** The page's local day for `now`: local midnight and its ISO dates. */
export function localDay(now: number): ServiceDay {
  const at = new Date(now * 1000);
  const base = new Date(at.getFullYear(), at.getMonth(), at.getDate());
  const midnight = base.getTime() / 1000;
  const days: [string, string, string] = [
    isoOf(new Date(base.getFullYear(), base.getMonth(), base.getDate() - 1)),
    isoOf(base),
    isoOf(new Date(base.getFullYear(), base.getMonth(), base.getDate() + 1)),
  ];
  return { midnight, days };
}

/** A day resolver pinned to a fixture: whole 86400 s steps from the
 * fixture's midnight, ISO dates advanced from its today, so a search days
 * out still lands right whatever zone the runner keeps. */
export function fixtureDayOf(fixtureMidnight: number, fixtureToday: string): DayResolver {
  return (now: number) => {
    const step = Math.floor((now - fixtureMidnight) / 86400);
    const [y, m, d] = fixtureToday.split("-").map(Number) as [number, number, number];
    const at = (n: number): string => {
      const dt = new Date(Date.UTC(y!, m! - 1, d!) + n * 86400 * 1000);
      return `${dt.getUTCFullYear()}-${pad2(dt.getUTCMonth() + 1)}-${pad2(dt.getUTCDate())}`;
    };
    return {
      midnight: fixtureMidnight + step * 86400,
      days: [at(step - 1), at(step), at(step + 1)],
    };
  };
}

export interface LocalOpts {
  /** The clock `plan` reads when `at` is null */
  clock: () => number;
  /** The service day each search runs on; the page's local day by default */
  dayOf?: DayResolver;
}

interface Held {
  journeys: DomainJourney[];
  speed: number;
  hurryKmh: number | null;
  day: ServiceDay;
}

/** The scheduled planner from the offline bundle. Build it with `fromBundle`,
 * which refuses a bundle it does not know by naming the first difference. */
export class LocalPlanner implements Planner {
  private readonly walk: Walk;
  private readonly transfers: Transfers;
  private readonly timetable: Timetable;
  private readonly dayOf: DayResolver;
  private readonly clock: () => number;
  private readonly catStop: Map<string, number>;
  private readonly catRoute: Map<string, number>;
  private readonly routeType: Map<string, string>;
  private readonly held = new WeakMap<Plan, Held>();

  private constructor(
    catalog: Catalog,
    opts: LocalOpts,
    walk: Walk,
    transfers: Transfers,
    timetable: Timetable,
  ) {
    this.walk = walk;
    this.transfers = transfers;
    this.timetable = timetable;
    this.dayOf = opts.dayOf ?? localDay;
    this.clock = opts.clock;
    this.catStop = new Map(catalog.stops.map((s, i) => [s.id, i] as const));
    this.catRoute = new Map(catalog.routes.map((r, i) => [r.id, i] as const));
    this.routeType = new Map(catalog.routes.map((r) => [r.id, r.type] as const));
  }

  static fromBundle(bundle: BundleJson, catalog: Catalog, opts: LocalOpts): LocalPlanner {
    checkPlanner(bundle);
    const walk = Walk.fromBundle(bundle.walk);
    const transfers = new Transfers(
      Stands.fromBundle(bundle.at),
      bundle.transfers.to,
      bundle.transfers.cost,
      bundle.transfers.start,
    );
    return new LocalPlanner(catalog, opts, walk, transfers, Timetable.fromBundle(bundle));
  }

  /** The bundle this planner reads, for tests */
  get bundleVersion(): number {
    return BUNDLE_VERSION;
  }

  private wireContext(day: DayTimetable): WireContext {
    const patternsByRoute = day.byRoute();
    const stopIds = this.timetable.stopIds;
    const catStop = this.catStop;
    const catRoute = this.catRoute;
    return {
      stopOf: (timetable) => (timetable < 0 ? -1 : (catStop.get(stopIds[timetable]!) ?? -1)),
      routeOf: (route) => catRoute.get(route) ?? -1,
      knownRoute: (route) => catRoute.has(route),
      patternsByRoute,
      stopIds,
      catStopOf: (feedId) => catStop.get(feedId) ?? -1,
    };
  }

  async plan(
    from: [number, number] | { veh: number },
    to: [number, number],
    at: number | null,
    speed: number,
    hurry: number | null,
    avoid: readonly string[] = [],
    close = false,
    timetable = true,
  ): Promise<Plan> {
    if (!Array.isArray(from)) throw new Error("planning from on board stays on the server in this release");
    const asked = this.clock();
    const now = at ?? asked;
    // With the timetable off, only departures no vehicle can be tracked for yet
    // are its own, and those only for a journey leaving later than now
    const timetableFrom = timetable ? -Infinity : now > asked ? asked + HORIZON : Infinity;
    // The service day is resolved per search: a tab kept open over midnight
    // plans on the new day, and a departure weeks out on its own.
    const day = this.dayOf(now);
    const pace = USUAL_KMH / speed;
    const view = this.timetable.on(day.midnight, day.days);
    const ctx = this.wireContext(view);
    const found = journeys(
      view,
      day.midnight,
      this.walk.paced(pace),
      this.transfers.paced(pace),
      from,
      to,
      now,
      (route) => this.routeType.get(route),
      { hurry: hurryShare(speed, hurry), avoid: new Set(avoid), close, timetableFrom },
    );
    const options = found.map((j) => wireJourney(j, ctx));
    const plan: Plan = { t: now, options };
    this.held.set(plan, { journeys: found, speed, hurryKmh: hurry, day });
    return plan;
  }

  async backup(held: Plan, option: number, leg: number, n: number): Promise<Journey> {
    const rec = this.held.get(held);
    if (!rec) throw new Error("this search is not one this planner answered");
    const j = rec.journeys[option];
    if (!j) throw new Error(`no option ${option} in this search`);
    // The backups the wire carries: those on routes the catalog has.
    const sent = (j.backups[leg] ?? []).filter((b) => b.rides.every((r) => this.catRoute.has(r.route!)));
    const b = sent[n];
    if (!b) throw new Error(`no backup ${n} behind leg ${leg} of option ${option}`);
    const kept = j.legs.slice(0, leg);
    const hurried = j.hurry && leg > HURRIED;
    const legs =
      j.hurry && !hurried
        ? [
            {
              ...kept[0]!,
              arr: kept[0]!.dep + (kept[0]!.arr - kept[0]!.dep) / hurryShare(rec.speed, rec.hurryKmh),
            },
            ...kept.slice(1),
          ]
        : kept;
    const view = this.timetable.on(rec.day.midnight, rec.day.days);
    return wireJourney(
      makeJourney([...legs, ...backupLegs(b.rides, b.walks)], j.backups.slice(0, leg), hurried),
      this.wireContext(view),
    );
  }
}
