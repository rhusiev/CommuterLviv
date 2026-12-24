import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { clock } from "../lib/eta";
import type { Progress } from "../lib/follow";
import { t } from "../lib/i18n";
import { Live } from "../lib/live";
import type { Arrival, Catalog, Journey } from "../lib/types";
import { FollowCard } from "./FollowCard";

const MINUTE_S = 60;
/** Unix seconds the card is read at: fake, any time of day */
const NOW = 1_790_000_000;
const VEH = 41;

const CATALOG: Catalog = {
  routes: [{ id: "r1", short: "1", long: "One", type: "bus" }],
  stops: ["Stop 0", "Stop 4"].map((name, i) => ({
    id: `s${i}`,
    name,
    code: `${i}`,
    lat: 49.84,
    lon: 24.03,
    routes: [0],
  })),
};

/** Planned to wait at stop 0 for bus 1 leaving at NOW + 5 min */
const JOURNEY: Journey = {
  dep: NOW,
  arr: NOW + 20 * MINUTE_S,
  rides: 1,
  live: true,
  confidence: "live",
  backup: 0,
  legs: [
    { kind: "ride", dep: NOW + 5 * MINUTE_S, arr: NOW + 20 * MINUTE_S, a: 0, b: 1, route: 0, veh: VEH },
  ],
};

const WAITING: Progress = { stage: { kind: "wait", leg: 0 }, left: 0, astray: false, passed: false, soon: false };

/** The card with bus 1 predicted at stop 0 `late` seconds after the plan */
function card(late: number) {
  const live = new Live(() => {});
  const leaves = NOW + 5 * MINUTE_S + late;
  const at: Arrival[] = [{ route: 0, veh: VEH, t: leaves }];
  live.arrivals = { "0": at, "1": [{ route: 0, veh: VEH, t: leaves + 15 * MINUTE_S }] };
  const html = renderToStaticMarkup(
    <FollowCard
      catalog={CATALOG}
      journey={JOURNEY}
      live={live}
      progress={WAITING}
      caught={{ kind: "ok" }}
      updatedAt={null}
      onSearch={() => {}}
      onRebuild={() => {}}
      onEnd={() => {}}
    />,
  );
  return { html, leaves };
}

describe("FollowCard", () => {
  beforeEach(() => vi.useFakeTimers({ now: NOW * 1000 }));
  afterEach(() => vi.useRealTimers());

  test("says the ride leaves later than planned once it is 2 min late", () => {
    const { html, leaves } = card(2 * MINUTE_S);

    expect(html).toContain(t.laterThanPlanned(clock(leaves)));
  });

  test("says nothing of a ride under 2 min late", () => {
    const { html } = card(2 * MINUTE_S - 1);

    expect(html).not.toContain(t.laterThanPlanned("").trim());
  });

  test("its step is a button that opens the steps, and the wait reads by a clock, not as Due:", () => {
    const { html } = card(0);

    expect(html).toMatch(/<button[^>]*aria-expanded="false"[^>]*>[^]*Stop 0/);
    expect(html).not.toContain('role="button"');
    expect(html).not.toContain(t.dueIn("").trim());
    expect(html).toContain(">5 min<");
  });

  test("End is a button of its own, with no confirm row", () => {
    const { html } = card(0);

    expect(html).toContain(`>${t.endFollow}</button>`);
    expect(html).not.toContain(t.endFollowing);
  });
});
