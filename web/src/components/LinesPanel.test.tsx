import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, test } from "vitest";
import { clock } from "../lib/eta";
import { t } from "../lib/i18n";
import type { Catalog } from "../lib/types";
import { LineHours, LineView, LinesBrowse } from "./LinesPanel";

const CATALOG: Catalog = {
  routes: [
    { id: "r1", short: "1", long: "Вокзал - Сихів", type: "bus" },
    { id: "r2", short: "2", long: "Левандівка - Личаків", type: "tram" },
  ],
  stops: [
    { id: "s0", name: "Вокзал", code: "1", lat: 49.84, lon: 24.0, routes: [0] },
    { id: "s1", name: "Площа Ринок", code: "2", lat: 49.84, lon: 24.03, routes: [0] },
    { id: "s2", name: "Сихів", code: "3", lat: 49.8, lon: 24.06, routes: [0] },
  ],
};

const SOON_S = 300;

const browse = (over: Partial<Parameters<typeof LinesBrowse>[0]> = {}) =>
  renderToStaticMarkup(
    <LinesBrowse
      catalog={CATALOG}
      picked={new Set(["r1"])}
      onToggle={() => {}}
      onPick={() => {}}
      onOpen={() => {}}
      recent={["r2", "gone"]}
      sets={[{ id: "a", name: "Commute", routes: ["r1"], ord: 0 }]}
      active="a"
      onActivate={() => {}}
      onCreate={() => Promise.resolve()}
      onUpdate={() => Promise.resolve()}
      {...over}
    />,
  );

const line = (over: Partial<Parameters<typeof LineView>[0]> = {}) =>
  renderToStaticMarkup(
    <LineView
      catalog={CATALOG}
      route={0}
      ways={[
        { dir: 0, stops: [0, 1, 2] },
        { dir: 1, stops: [2, 1, 0] },
      ]}
      way={0}
      onWay={() => {}}
      arrivals={{ "1": [{ route: 0, veh: 7, t: Date.now() / 1000 + SOON_S }] }}
      onStop={() => {}}
      onBack={() => {}}
      folded={false}
      onFold={() => {}}
      {...over}
    />,
  );

describe("LinesBrowse", () => {
  test("offers what the map watches, then the filters, the lines opened lately and the routes, in that order", () => {
    const html = browse();
    const at = [t.onMapOf(1, 2), "Commute", t.nearLines, t.onlyWatched, t.recentLines, t.kinds.bus!].map((s) =>
      html.indexOf(s),
    );

    expect(at.every((i) => i >= 0)).toBe(true);
    expect(at).toEqual([...at].sort((a, b) => a - b));
  });

  /** The select-all box: whether it is ticked, part-ticked ("mixed") or not */
  const box = (html: string) => html.match(/role="checkbox" aria-checked="(true|false|mixed)"/)?.[1];

  test("part-ticks the box while some routes are watched", () => {
    expect(box(browse())).toBe("mixed");
  });

  test("names the box by what a tap does, in every state, as the app does", () => {
    const named = (picked: Set<string>, name: string) =>
      expect(browse({ picked, active: null })).toMatch(new RegExp(`role="checkbox"[^>]*aria-label="${name}"`));
    named(new Set(), t.watchAll);
    named(new Set(["r1"]), t.watchNone);
    named(new Set(["r1", "r2"]), t.watchNone);
  });

  test("ticks the box once every route is watched, and empties it with none", () => {
    expect(box(browse({ picked: new Set(["r1", "r2"]), active: null }))).toBe("true");
    expect(box(browse({ picked: new Set(), active: null }))).toBe("false");
  });

  test("shows the set the map watches in the set picker", () => {
    // A pill naming the shown set, opening a menu, not the browser's select
    const html = browse();
    expect(html).toMatch(/aria-haspopup="menu"[^>]*title="Commute"/);
    expect(html).not.toContain("<select");
    expect(html).not.toContain(t.setChanged);
  });

  test("says in words when what is watched no longer matches the set shown", () => {
    const html = browse({ picked: new Set(["r1", "r2"]) });
    expect(html).toMatch(new RegExp(`title="Commute, ${t.setChanged}"`));
    expect(html).toContain(`>${t.setChanged}</span>`);
  });

  test("filters the list with toggles, which are no choice of what the map watches", () => {
    const html = browse();
    const toggle = (label: string) =>
      new RegExp(`<button aria-pressed="false"[^>]*>(?:(?!</button>).)*${label}</button>`).test(html);

    expect(toggle(t.nearLines)).toBe(true);
    expect(toggle(t.onlyWatched)).toBe(true);
    expect(html).not.toContain('role="radio"');
  });

  test("says why saving needs a line first to a screen reader, keeping the button's name", () => {
    const html = browse({ picked: new Set(), active: null });
    const id = html.match(new RegExp(`aria-label="${t.saveAsSet}" aria-describedby="([^"]+)"`))?.[1];

    expect(id).toBeDefined();
    expect(html).toContain(`id="${id}" hidden="">${t.saveNeedsLine}<`);
    expect(browse()).not.toMatch(new RegExp(`aria-label="${t.saveAsSet}" aria-describedby`));
  });

  test("leaves out the lines opened lately once none of them is in the catalog", () => {
    expect(browse({ recent: ["gone"] })).not.toContain(t.recentLines);
  });
});

describe("LineView", () => {
  test("lists the stops of the way shown, towards its last stop", () => {
    const html = line();
    // The stop list alone: the line's title names both ends too
    const list = html.slice(html.indexOf("<ol"));
    const at = ["Вокзал</span>", "Площа Ринок", "Сихів</span>"].map((s) => list.indexOf(s));

    expect(html).toContain(t.towards("Сихів"));
    expect(at.every((i) => i >= 0)).toBe(true);
    expect(at).toEqual([...at].sort((a, b) => a - b));
  });

  test("turns the other way round", () => {
    const html = line({ way: 1 });
    const list = html.slice(html.indexOf("<ol"));

    expect(html).toContain(t.towards("Вокзал"));
    expect(list.indexOf("Сихів</span>")).toBeLessThan(list.indexOf("Площа Ринок"));
  });

  test("puts the vehicle and the countdown at the stop it is heading for", () => {
    const html = line();
    const row = html.slice(html.indexOf("Площа Ринок") - 700, html.indexOf("Площа Ринок") + 300);

    expect(html.split(t.vehicleHere)).toHaveLength(3); // title and label, once
    expect(row).toContain(t.vehicleHere);
    expect(row).toContain(t.minutes(SOON_S / 60));
  });

  test("marks a timetable time by the clock, as the app does, and says so to a screen reader", () => {
    const html = line({
      arrivals: { "1": [{ route: 0, veh: 7, t: Date.now() / 1000 + SOON_S, planned: true }] },
    });
    const row = html.slice(html.indexOf("Площа Ринок"), html.indexOf("Площа Ринок") + 900);

    expect(row).toContain(`<span class="sr-only">${t.planned}</span>`);
    expect(row).toContain("<svg");
  });

  test("folds down to its title, keeping the stops off the map's way", () => {
    const html = line({ folded: true });

    expect(html).toContain("Вокзал - Сихів");
    expect(html).toContain(`title="${t.showStops}"`);
    expect(html).not.toContain("Площа Ринок");
  });

  test("leaves watching the line to the Lines tab: nothing on it is a toggle", () => {
    expect(line()).not.toContain("aria-pressed");
  });

  test("says when the shapes hold no stops for the line", () => {
    expect(line({ ways: [{ dir: 0, stops: [] }] })).toContain(t.noLineStops);
  });

  test("skips a row that ends its trip, and says the line ends at a stop of only such rows", () => {
    const soon = Date.now() / 1000 + SOON_S;
    const html = line({
      arrivals: {
        "1": [
          { route: 0, veh: 7, t: soon, ends: true },
          { route: 0, veh: 8, t: soon + SOON_S },
        ],
        "2": [{ route: 0, veh: 7, t: soon + SOON_S, ends: true }],
      },
    });

    expect(html).not.toMatch(/(^|\D)5 min/);
    expect(html).toContain(t.minutes(10));
    expect(html.split(t.lineEnds)).toHaveLength(2); // the last stop only
  });

  test("says no vehicle is due today when no stop has one coming", () => {
    expect(line({ arrivals: {} })).toContain(t.noMoreToday);
    expect(line()).not.toContain(t.noMoreToday);
  });
});

describe("LineHours", () => {
  const MIN = 60;
  const dep = [0, 8, 16, 24].map((m) => 1_000_000 + m * MIN);

  test("says when the line runs and how often it leaves now", () => {
    const html = renderToStaticMarkup(<LineHours dep={dep} now={dep[1]!} />);

    expect(html).toContain(t.firstDeparture(clock(dep[0]!)));
    expect(html).toContain(t.lastDeparture(clock(dep[3]!)));
    expect(html).toContain(t.everyMinutes(8));
  });

  test("shows nothing before the departures are known", () => {
    expect(renderToStaticMarkup(<LineHours dep={[]} now={0} />)).toBe("");
  });
});
