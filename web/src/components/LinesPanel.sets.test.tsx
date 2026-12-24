/** Saving what is watched as a set, through the popover, mounted for real
 * through `act`. The popover renders in place: there is no DOM to portal into */

import { createElement, type ReactNode } from "react";
import { beforeEach, describe, expect, test, vi } from "vitest";
import { act, create, type ReactTestInstance, type ReactTestRenderer } from "react-test-renderer";
import { t } from "../lib/i18n";
import type { Catalog, RouteSet } from "../lib/types";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("window", {
  matchMedia: () => ({ matches: false, addEventListener() {}, removeEventListener() {} }),
});
vi.stubGlobal("document", { addEventListener() {}, removeEventListener() {} });
vi.mock("./Floating", () => ({
  Floating: ({ children, onAway, role }: { children: ReactNode; onAway: () => void; role: string }) =>
    createElement("div", { role, "data-away": onAway }, children),
}));

const { LinesBrowse } = await import("./LinesPanel");

const CATALOG: Catalog = {
  routes: [
    { id: "r1", short: "1", long: "Вокзал - Сихів", type: "bus" },
    { id: "r2", short: "2", long: "Левандівка - Личаків", type: "tram" },
  ],
  stops: [],
};

const WORK: RouteSet = { id: "w", name: "Work", routes: ["r2"], ord: 0 };

let created: string[];
let updated: string[];

function mount(picked: string[], active: string | null = null) {
  let r: ReactTestRenderer | null = null;
  act(() => {
    r = create(
      <LinesBrowse
        catalog={CATALOG}
        picked={new Set(picked)}
        onToggle={() => {}}
        onPick={() => {}}
        onOpen={() => {}}
        recent={[]}
        sets={[WORK]}
        active={active}
        onActivate={() => {}}
        onCreate={async (name) => void created.push(name)}
        onUpdate={async (s) => void updated.push(s.name)}
      />,
    );
  });
  return r! as ReactTestRenderer;
}

const saver = (r: ReactTestRenderer) => r.root.find((n) => n.props["aria-label"] === t.saveAsSet && n.type === "button");
const popover = (r: ReactTestRenderer) => r.root.findAll((n) => n.props.role === "dialog" && n.type === "div")[0];
const field = (r: ReactTestRenderer) => popover(r)!.findByType("input");
const submit = (r: ReactTestRenderer) => popover(r)!.findByType("form").findByType("button");
const text = (n: ReactTestInstance): string =>
  n.children.map((c) => (typeof c === "string" ? c : text(c))).join("");

const open = (r: ReactTestRenderer) => act(() => saver(r).props.onClick());
const type = (r: ReactTestRenderer, value: string) =>
  act(() => field(r).props.onChange({ target: { value } }));
const save = async (r: ReactTestRenderer) =>
  act(async () => popover(r)!.findByType("form").props.onSubmit({ preventDefault() {} }));

beforeEach(() => {
  created = [];
  updated = [];
});

describe("save-set popover", () => {
  test("with nothing watched, says why and keeps the field and Save in place, off", () => {
    const r = mount([]);
    open(r);

    const why = popover(r)!.find((n) => n.type === "p" && text(n) === t.saveNeedsLine);
    expect(field(r).props.disabled).toBe(true);
    expect(submit(r).props.disabled).toBe(true);
    expect(field(r).props["aria-describedby"]).toBe(why.props.id);
    expect(submit(r).props["aria-describedby"]).toBe(why.props.id);
  });

  test("keeps Update named by its label while off, and points to the note that says why", () => {
    const r = mount([], "w");
    open(r);

    const update = popover(r)!.find((n) => n.type === "button" && text(n) === t.updateSet("Work"));
    const why = popover(r)!.find((n) => n.type === "p" && text(n) === t.saveNeedsLine);
    expect(update.props.disabled).toBe(true);
    expect(update.props.title).toBeUndefined();
    expect(update.props["aria-describedby"]).toBe(why.props.id);
  });

  test("starts from an empty name after being closed with a draft", () => {
    const r = mount(["r1"]);
    open(r);
    type(r, "Empty");
    act(() => popover(r)!.props["data-away"]());
    open(r);

    expect(field(r).props.value).toBe("");
  });

  test("starts from an empty name after a save", async () => {
    const r = mount(["r1"]);
    open(r);
    type(r, "Home");
    await save(r);
    open(r);

    expect(created).toEqual(["Home"]);
    expect(field(r).props.value).toBe("");
  });

  test("saves under a name already taken over that set, and says so on the button", async () => {
    const r = mount(["r1"]);
    open(r);
    type(r, " work ");

    expect(text(submit(r))).toBe(t.updateSet("Work"));
    await save(r);
    expect(updated).toEqual(["Work"]);
    expect(created).toEqual([]);
  });
});

describe("set picker", () => {
  const picker = (r: ReactTestRenderer) =>
    r.root.find((n) => n.type === "button" && n.props["aria-haspopup"] === "menu");

  test("names the set whose lines are exactly the ones watched, though none is active", () => {
    const r = mount(["r2"]);

    expect(text(picker(r))).toBe("Work");
  });

  test("keeps an edited set's name, marks it edited and offers Update in its menu", async () => {
    const r = mount(["r1", "r2"], "w");

    expect(text(picker(r))).toBe(`Work${t.setChanged}`);
    act(() => picker(r).props.onClick());
    const update = r.root.find((n) => n.props.role === "menuitem" && text(n) === t.updateSet("Work"));
    await act(async () => update.props.onClick());
    expect(updated).toEqual(["Work"]);
  });

  test("says in sight why Update is off with nothing watched", () => {
    const r = mount([], "w");

    act(() => picker(r).props.onClick());
    const update = r.root.find((n) => n.props.role === "menuitem");
    expect(update.props.disabled).toBe(true);
    expect(text(update)).toBe(t.updateSet("Work") + t.saveNeedsLine);
  });
});

describe("Lines filter", () => {
  test("a filter nothing passes offers to clear it", () => {
    const r = mount([]);
    const filter = r.root.find((n) => n.type === "input" && n.props.name === "filter");
    act(() => filter.props.onChange({ target: { value: "zzzz" } }));
    const text = (n: ReactTestInstance) => [n.props.children].flat().includes(t.clearFilter);
    const clear = r.root.find((n) => n.type === "button" && text(n));

    act(() => clear.props.onClick());

    expect(r.root.find((n) => n.type === "input" && n.props.name === "filter").props.value).toBe("");
    expect(r.root.findAll((n) => n.type === "button" && text(n))).toHaveLength(0);
  });
});
