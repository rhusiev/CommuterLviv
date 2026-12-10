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

export interface LocalOpts {
  /** Unix seconds the bundle's service day starts at */
  midnight: number;
  /** ISO dates `[yesterday, today, tomorrow]` of the city's service day */
  days: [string, string, string];
  /** The clock `plan` reads when `at` is null */
  clock: () => number;
}

interface Held {
  journeys: DomainJourney[];
  speed: number;
  hurryKmh: number | null;
}

/** The scheduled planner from the offline bundle. Build it with `fromBundle`,
 * which refuses a bundle it does not know by naming the first difference. */
export class LocalPlanner implements Planner {
  private readonly walk: Walk;
  private readonly transfers: Transfers;
  private readonly timetable: Timetable;
  private readonly midnight: number;
  private readonly days: [string, string, string];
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
    this.midnight = opts.midnight;
    this.days = opts.days;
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
  ): Promise<Plan> {
    if (!Array.isArray(from)) throw new Error("planning from on board stays on the server in this release");
    const now = at ?? this.clock();
    const pace = USUAL_KMH / speed;
    const day = this.timetable.on(this.midnight, [this.days[0], this.days[1], this.days[2]]);
    const ctx = this.wireContext(day);
    const found = journeys(
      day,
      this.midnight,
      this.walk.paced(pace),
      this.transfers.paced(pace),
      from,
      to,
      now,
      (route) => this.routeType.get(route),
      { hurry: hurryShare(speed, hurry), avoid: new Set(avoid), close },
    );
    const options = found.map((j) => wireJourney(j, ctx));
    const plan: Plan = { t: now, options };
    this.held.set(plan, { journeys: found, speed, hurryKmh: hurry });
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
    const day = this.timetable.on(this.midnight, [this.days[0], this.days[1], this.days[2]]);
    return wireJourney(
      makeJourney([...legs, ...backupLegs(b.rides, b.walks)], j.backups.slice(0, leg), hurried),
      this.wireContext(day),
    );
  }
}
