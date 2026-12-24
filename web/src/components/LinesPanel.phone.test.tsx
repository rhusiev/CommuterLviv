import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, test, vi } from "vitest";
import { t } from "../lib/i18n";
import type { Catalog } from "../lib/types";
import { LinesBrowse } from "./LinesPanel";

vi.mock("../lib/screen", async (actual) => ({
  ...(await actual<typeof import("../lib/screen")>()),
  usePhone: () => true,
}));

const CATALOG: Catalog = {
  routes: [{ id: "r1", short: "1", long: "Вокзал - Сихів", type: "bus" }],
  stops: [],
};

describe("LinesBrowse on a phone", () => {
  test("reads the routes at the top and puts the filter, then what the map watches, at the foot", () => {
    const html = renderToStaticMarkup(
      <LinesBrowse
        catalog={CATALOG}
        picked={new Set(["r1"])}
        onToggle={() => {}}
        onPick={() => {}}
        onOpen={() => {}}
        recent={[]}
        sets={[{ id: "a", name: "Commute", routes: ["r1"], ord: 0 }]}
        active="a"
        onActivate={() => {}}
        onCreate={() => Promise.resolve()}
        onUpdate={() => Promise.resolve()}
      />,
    );
    const at = [t.kinds.bus!, `placeholder="${t.filter}"`, t.onlyWatched, 'role="checkbox"', "Commute", `aria-label="${t.saveAsSet}"`].map(
      (s) => html.indexOf(s),
    );

    expect(at.every((i) => i >= 0)).toBe(true);
    expect(at).toEqual([...at].sort((a, b) => a - b));
  });
});
