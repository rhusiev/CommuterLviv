/** Renaming and deleting sets in Mine, mounted for real through `act` */

import { describe, expect, test, vi } from "vitest";
import { act, create, type ReactTestRenderer } from "react-test-renderer";
import { t } from "../lib/i18n";
import type { Catalog, RouteSet } from "../lib/types";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("window", {
  matchMedia: () => ({ matches: false, addEventListener() {}, removeEventListener() {} }),
});

const { MinePanel } = await import("./MinePanel");

const CATALOG: Catalog = { routes: [{ id: "r1", short: "1", long: "Вокзал - Сихів", type: "bus" }], stops: [] };
const SETS: RouteSet[] = [
  { id: "w", name: "Work", routes: ["r1"], ord: 0 },
  { id: "h", name: "Home", routes: [], ord: 1 },
];

function mount(onRename: (s: RouteSet, name: string) => Promise<void>, watching = new Set<string>(["r1"])) {
  let r: ReactTestRenderer | null = null;
  act(() => {
    r = create(
      <MinePanel
        catalog={CATALOG}
        arrivals={{}}
        pins={[]}
        onPins={() => {}}
        onStop={() => {}}
        watching={watching}
        onToggle={() => {}}
        onRoute={() => {}}
        places={[]}
        onPlaces={() => {}}
        onPlace={() => {}}
        sets={SETS}
        active="w"
        onActivate={() => {}}
        onRename={onRename}
        onDelete={() => Promise.resolve()}
        username="tester"
        account={null}
        section="sets"
        onSection={() => {}}
      />,
    );
  });
  return r! as ReactTestRenderer;
}

const labelled = (r: ReactTestRenderer, label: string) =>
  r.root.find((n) => (n.type === "button" || n.type === "input") && n.props["aria-label"] === label);

describe("Mine > Sets", () => {
  test("marks the active set edited once the lines watched differ, as Lines does", () => {
    const same = mount(() => Promise.resolve());
    expect(labelled(same, `Work, 1, ${t.activeSet}`)).toBeDefined();

    const changed = mount(() => Promise.resolve(), new Set());
    expect(labelled(changed, `Work, 1, ${t.setChanged}`)).toBeDefined();
    expect(JSON.stringify(changed.toJSON())).not.toContain(t.activeSet);
  });

  test("names each delete button by its set", () => {
    const r = mount(() => Promise.resolve());

    expect(labelled(r, t.deleteSetNamed("Work"))).toBeDefined();
    expect(labelled(r, t.deleteSetNamed("Home"))).toBeDefined();
  });

  test("renames from an icon, never a bare word", () => {
    const r = mount(() => Promise.resolve());

    const rename = labelled(r, t.renameSetNamed("Work"));
    expect(rename.findAll((n) => n.type === "svg")).toHaveLength(1);
    expect(r.root.findAll((n) => n.type === "button" && n.props.children === t.rename)).toHaveLength(0);
  });

  test("renames a set, keeping its routes to the caller", async () => {
    const renamed: [RouteSet, string][] = [];
    const r = mount(async (s, name) => void renamed.push([s, name]));

    act(() => labelled(r, t.renameSetNamed("Work")).props.onClick());
    const field = r.root.findByType("input");
    act(() => field.props.onChange({ target: { value: " Office " } }));
    await act(async () => r.root.findByType("form").props.onSubmit({ preventDefault() {} }));

    expect(renamed).toEqual([[SETS[0], "Office"]]);
    expect(r.root.findAllByType("input")).toHaveLength(0);
  });

  test("leaves the name as it was on Escape", () => {
    const renamed: string[] = [];
    const r = mount(async (_, name) => void renamed.push(name));

    act(() => labelled(r, t.renameSetNamed("Home")).props.onClick());
    act(() => r.root.findByType("input").props.onKeyDown({ key: "Escape" }));

    expect(renamed).toEqual([]);
    expect(r.root.findAllByType("input")).toHaveLength(0);
  });
});
