import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, test } from "vitest";
import { t } from "../lib/i18n";
import type { Planner } from "../lib/planner";
import type { Catalog } from "../lib/types";
import { JourneyPanel } from "./JourneyPanel";

const CATALOG: Catalog = { routes: [], stops: [] };

const noop = () => {};

type End = { lat: number; lon: number; name?: string } | null;
type Ends = { from: End; to: End };

const panel = (ends: Ends = { from: null, to: null }) =>
  renderToStaticMarkup(
    <JourneyPanel
      inSight
      following={null}
      followingLive={null}
      catalog={CATALOG}
      planner={{ plan: () => Promise.reject(new Error("fake")) } as unknown as Planner}
      from={ends.from}
      to={ends.to}
      picking={null}
      onPick={noop}
      onSwap={noop}
      onHere={noop}
      onStop={noop}
      onPoint={noop}
      onLine={noop}
      places={[]}
      pinned={[]}
      onPinStop={noop}
      onSavePlace={noop}
      onShow={noop}
      onFound={noop}
      onFollow={noop}
      ask={false}
      onAsked={noop}
      folded={false}
      onFold={noop}
    />,
  );

describe("JourneyPanel", () => {
  test("keeps Find named by its label while off, and points to the note that says why", () => {
    const html = panel();
    const find = html.match(new RegExp(`<button[^>]*disabled=""[^>]*>${t.findJourney}</button>`))?.[0] ?? "";
    const why = find.match(/aria-describedby="([^"]+)"/)?.[1];

    expect(find).not.toBe("");
    expect(find).not.toMatch(/aria-label|title=/);
    expect(html).toMatch(new RegExp(`id="${why}"[^>]*>${t.setBothEnds}<`));
  });

  test("says why Find waits when both ends are one place, not a grey button alone (A-5)", () => {
    const here = { lat: 49.84, lon: 24.03 };
    const html = panel({ from: here, to: here });
    const find = html.match(new RegExp(`<button[^>]*disabled=""[^>]*>${t.findJourney}</button>`))?.[0] ?? "";
    const why = find.match(/aria-describedby="([^"]+)"/)?.[1];

    expect(why).toBeDefined();
    expect(html).toMatch(new RegExp(`id="${why}"[^>]*>${t.sameEnds}<`));
    expect(html).not.toMatch(new RegExp(`id="${why}"[^>]*invisible`));
  });

  test("names each end's field with its end, not two buttons read as Stop or place (B-4)", () => {
    const html = panel();

    expect(html).toContain(`aria-label="${t.from}: ${t.findStop}"`);
    expect(html).toContain(`aria-label="${t.to}: ${t.findStop}"`);
  });

  test("wraps an end's name, its time kept whole, never cut (B-3)", () => {
    const name = t.hereAt("08:31");
    const html = panel({ from: { lat: 49.84, lon: 24.03, name }, to: null });
    const field = html.match(new RegExp(`<button[^>]*aria-label="${t.from}: ${name}"[^>]*>.*?</button>`))?.[0] ?? "";

    expect(field).not.toBe("");
    expect(field).not.toContain("truncate");
    expect(field).toMatch(/whitespace-nowrap[^>]*>08:31</);
  });
});
