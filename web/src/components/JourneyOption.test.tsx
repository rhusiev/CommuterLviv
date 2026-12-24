import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, test } from "vitest";
import { t } from "../lib/i18n";
import type { Catalog, Journey } from "../lib/types";
import { JourneyOption } from "./JourneyOption";

const MINUTE_S = 60;
const AT = 8 * 60 * MINUTE_S;

const CATALOG: Catalog = {
  routes: [{ id: "r8", short: "8", long: "Eight", type: "tram" }],
  stops: ["Home stop", "Work stop"].map((name, i) => ({
    id: `s${i}`,
    name,
    code: `${i}`,
    lat: 49.84,
    lon: 24.03,
    routes: [0],
  })),
};

/** A stretch along any leg, so the journey can be followed */
const PTS: [number, number][] = [
  [49.84, 24.03],
  [49.841, 24.031],
];

/** Walk to a stop, a ride no vehicle has been seen on, a walk to the door; caught
 *  only by hurrying, with a backup */
const JOURNEY: Journey = {
  dep: AT,
  arr: AT + 29 * MINUTE_S,
  rides: 1,
  live: false,
  confidence: "quiet",
  backup: 2,
  hurry: true,
  legs: [
    { kind: "walk", dep: AT, arr: AT + 5 * MINUTE_S, a: -1, b: 0, pts: PTS },
    {
      kind: "ride",
      dep: AT + 6 * MINUTE_S,
      arr: AT + 25 * MINUTE_S,
      a: 0,
      b: 1,
      route: 0,
      confidence: "quiet",
      pts: PTS,
    },
    { kind: "walk", dep: AT + 25 * MINUTE_S, arr: AT + 29 * MINUTE_S, a: 1, b: -1, pts: PTS },
  ],
};

/** The info glyph an explain chip carried */
const INFO_GLYPH = "M12 11v5";

const card = (shown: boolean, journey = JOURNEY, followed = false, destination?: string) =>
  renderToStaticMarkup(
    <JourneyOption
      journey={journey}
      destination={destination}
      followed={followed}
      shown={shown}
      onShow={() => {}}
      onFollow={() => {}}
      onWay={async () => {}}
      prefer="fastest"
      place={() => 1}
      catalog={CATALOG}
      onStop={() => {}}
      onLine={() => {}}
    />,
  );

const buttons = (html: string) => html.match(/<button[^>]*>/g) ?? [];

/** The buttons titled so, matched as the markup escapes the title */
const titled = (all: string[], title: string) => {
  const attr = renderToStaticMarkup(<b title={title} />).match(/title="[^"]*"/)![0];
  return all.filter((b) => b.includes(attr));
};

describe("JourneyOption", () => {
  test("is one button while unpicked, which still names its hurry, note and backups", () => {
    const html = card(false);

    expect(buttons(html)).toEqual([expect.stringContaining('aria-expanded="false"')]);
    expect(html).toContain(t.hurry);
    expect(html).toContain(t.quietPart);
    expect(html).toContain(t.backupCount(2));
    expect(html).not.toContain(t.hurryHint);
    expect(html).not.toContain("Work stop");
  });

  test("once picked, leaves the strip of legs out, as its rows say them", () => {
    const times = (html: string) => html.split(`title="${t.rideLeg(19)}"`).length - 1;

    expect(times(card(false))).toBe(1);
    expect(times(card(true))).toBe(1);
  });

  test("a quiet ride is said in red and a timetable ride in amber", () => {
    const quiet = card(false);
    const scheduled = {
      ...JOURNEY,
      confidence: "schedule" as const,
      legs: JOURNEY.legs.map((l) => (l.kind === "ride" ? { ...l, confidence: "schedule" as const } : l)),
    };
    const amber = card(false, scheduled);

    expect(quiet).toContain("text-red-400");
    expect(quiet).toContain(t.quietPart);
    expect(amber).toContain("text-amber-400");
    expect(amber).toContain(t.schedulePart);
  });

  test("once picked, keeps its hint and notes behind marked words, not in paragraphs", () => {
    const html = card(true);

    // as text, that is: the summary's dot keeps the note as its hover title
    expect(html).not.toContain(t.hurryHint);
    expect(html).not.toContain(`>${t.quietWhy}<`);
    expect(html).not.toContain(t.followHint);
    expect(html).toContain(t.toDoor);
    // the hurry, the ride's note and following each say why on a tap
    expect(html.split(INFO_GLYPH)).toHaveLength(4);
    expect(html).toContain(`aria-label="${t.followAbout}"`);
  });

  test("once picked, the last walk names where it ends", () => {
    const html = card(true, JOURNEY, false, "Stop 4");

    expect(html).toContain("Stop 4");
    expect(html).not.toContain(t.toDoor);
  });

  test("a note is drawn as the hurry pill is, filled and outlined", () => {
    expect(card(false)).toMatch(/class="[^"]*bg-current\/15[^"]*ring-current\/50/);
  });

  test("once picked, makes every stop, the line, the backups and following their own button", () => {
    const html = card(true);
    const all = buttons(html);

    expect(all[0]).toContain('aria-expanded="true"');
    expect(titled(all, t.showLine)).toHaveLength(1);
    expect(titled(all, t.backupHint)).toHaveLength(1);
    // The summary, the hurry and the note, the two stops, the line, the
    // backups, following and what following sends
    expect(all).toHaveLength(9);
    expect(html).toContain("Work stop");
    expect(html).toContain("Home stop");
  });

  test("tells the minute waited at the stop apart from the 19 ridden, closed and open", () => {
    const closed = card(false);
    const open = card(true);

    expect(closed).toContain(`title="${t.waitLeg(1)}"`);
    expect(closed).toContain(`title="${t.rideLeg(19)}"`);
    expect(open).toContain(`>${t.wait}<`);
    expect(open).toContain(t.minutes(1));
    expect(open).toContain(t.rideLeg(19));
  });

  test("says no wait for a ride boarded as the walk reaches the stop", () => {
    const ride = { ...JOURNEY.legs[1]!, dep: JOURNEY.legs[0]!.arr };
    const html = card(true, { ...JOURNEY, legs: [JOURNEY.legs[0]!, ride, JOURNEY.legs[2]!] });

    expect(html).not.toContain(t.waitLeg(1));
    expect(html).not.toContain(`>${t.wait}<`);
  });

  test("leaves out a walk of no minutes, closed and open, but keeps its stop", () => {
    const fromStop = {
      ...JOURNEY,
      legs: JOURNEY.legs.map((l, i) => (i === 0 ? { ...l, arr: l.dep } : l)),
    };
    const closed = card(false, fromStop);
    const open = card(true, fromStop);

    for (const html of [closed, open]) {
      expect(html).not.toContain(`>${t.minutes(0)}<`);
      expect(html).not.toContain(t.walkLeg(0));
      expect(html).toContain(t.walkLeg(4));
    }
    expect(open).toContain("Home stop");
  });

  test("lists no walk of no minutes to the door: the ride's stop is where it ends", () => {
    const ride = JOURNEY.legs[1]!;
    const toStop = {
      ...JOURNEY,
      arr: ride.arr,
      legs: [JOURNEY.legs[0]!, ride, { ...JOURNEY.legs[2]!, dep: ride.arr, arr: ride.arr }],
    };

    const open = card(true, toStop);

    expect(open).not.toContain(t.toDoor);
    expect(open).toContain("Work stop");
  });

  test("followed, is marked so, closed and open, and offers no Follow", () => {
    const followable = { ...JOURNEY, legs: JOURNEY.legs.map((l) => ({ ...l, pts: PTS })) };
    const closed = card(false, followable, true);
    const open = card(true, followable, true);

    expect(closed).toContain(t.followingIt);
    expect(open).toContain(t.followingIt);
    expect(open).not.toContain(`>${t.follow}<`);
    expect(card(true, followable)).toContain(`>${t.follow}<`);
  });
});
