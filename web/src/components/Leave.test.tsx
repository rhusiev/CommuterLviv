/** The leave day and time, mounted for real through `act`: what a rider taps
 *  and types, and what the planner is then given */

import { useState } from "react";
import { act, create, type ReactTestInstance, type ReactTestRenderer } from "react-test-renderer";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { t } from "../lib/i18n";
import { leaveAt, type Leaving } from "../lib/leave";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const { Leave } = await import("./Leave");

/** Mon 21 Dec 2026, 18:30 */
const NOW = new Date(2026, 11, 21, 18, 30, 40);

let set: Leaving = null;
function Planner({ start }: { start: Leaving }) {
  const [leaving, setLeaving] = useState(start);
  return (
    <Leave
      label={null}
      leaving={leaving}
      onLeaving={(v) => {
        set = v;
        setLeaving(v);
      }}
    />
  );
}

let root: ReactTestRenderer;
const mount = (start: Leaving = null) => {
  set = start;
  act(() => {
    root = create(<Planner start={start} />);
  });
};
const texts = (node: ReactTestInstance): string =>
  node.children.map((c) => (typeof c === "string" ? c : texts(c))).join("");
const chip = (text: string) =>
  root.root.find((n) => n.type === "button" && texts(n) === text);
const named = (label: string) => root.root.find((n) => n.type === "button" && n.props["aria-label"] === label);
const field = () => root.root.find((n) => n.type === "input");
const tap = (button: ReactTestInstance) => act(() => button.props.onClick());
const type = (typed: string) => act(() => field().props.onChange({ target: { value: typed } }));
const leave = () => act(() => field().props.onBlur());
/** The field says no search can go by it */
const waits = () => field().props["aria-invalid"] === true;

beforeEach(() => {
  vi.useFakeTimers({ now: NOW, toFake: ["Date"] });
});
afterEach(() => {
  act(() => root.unmount());
  vi.useRealTimers();
});

describe("Leave", () => {
  test("tomorrow at 09:00 is a tap on Tomorrow and the time typed", () => {
    mount();

    tap(chip(t.tomorrow));
    type("0900");

    expect(leaveAt(set, new Date())).toEqual({ kind: "at", at: new Date(2026, 11, 22, 9, 0).getTime() / 1000 });
    expect(chip(t.tomorrow).props["aria-pressed"]).toBe(true);
    leave();
    expect(field().props.value).toBe("09:00");
  });

  test("a short time is taken as the field is left", () => {
    mount();

    tap(chip(t.tomorrow));
    type("9");
    expect(set).toEqual({ day: "2026-12-22", time: null });
    leave();

    expect(set).toEqual({ day: "2026-12-22", time: 9 * 60 });
  });

  test("the time is on the 24 h clock, typed or stepped, never AM or PM", () => {
    mount({ day: "2026-12-22", time: 21 * 60 + 30 });

    expect(field().props.type).toBe("text");
    expect(field().props.value).toBe("21:30");
    tap(named(t.later));
    expect(field().props.value).toBe("21:45");
    type("9:30 PM");
    leave();
    // Not a time: what was set stays set
    expect(set).toEqual({ day: "2026-12-22", time: 21 * 60 + 45 });
    expect(texts(root.root)).not.toMatch(/AM|PM/);
  });

  test("a time typed short is shown on the clock as the field is left", () => {
    mount({ day: "2026-12-22", time: null });

    type("7:5");
    leave();

    expect(set).toEqual({ day: "2026-12-22", time: 7 * 60 + 5 });
    expect(field().props.value).toBe("07:05");
    expect(field().props["aria-invalid"]).toBe(false);
  });

  test("what is not a time stays as typed and is marked, until mended", () => {
    const bad: boolean[] = [];
    act(() => {
      root = create(
        <Leave label={null} leaving={{ day: "2026-12-22", time: 9 * 60 }} onLeaving={(v) => (set = v)} onBad={(b) => bad.push(b)} />,
      );
    });

    type("25:99");
    leave();

    expect(field().props.value).toBe("25:99");
    expect(field().props["aria-invalid"]).toBe(true);
    expect(bad.at(-1)).toBe(true);
    type("07:30");
    expect(field().props["aria-invalid"]).toBe(false);
    expect(bad.at(-1)).toBe(false);
  });

  test("a mistyped time is said under its field, four digits read as a clock", () => {
    mount({ day: "2026-12-22", time: 9 * 60 });
    expect(root.root.findAll((n) => n.props.role === "alert")).toHaveLength(0);

    type("2599");
    leave();

    expect(field().props.value).toBe("25:99");
    const said = root.root.find((n) => n.props.role === "alert");
    expect(texts(said)).toBe(t.badTime);
    // Beside the field, in the same box, and named as what describes it
    expect(said.parent).toBe(field().parent);
    expect(field().props["aria-describedby"]).toBe(said.props.id);
    type("07:30");
    expect(root.root.findAll((n) => n.props.role === "alert")).toHaveLength(0);
  });

  test("empty and typed in, the field shows the format to type", () => {
    mount();

    act(() => field().props.onFocus());
    expect(field().props.placeholder).toBe("07:30");
    leave();
    expect(field().props.placeholder).toBe(t.leaveNow);
  });

  test("empty today, the time reads Now and is now", () => {
    mount();

    expect(field().props.placeholder).toBe(t.leaveNow);
    expect(field().props.value).toBe("");
    expect(leaveAt(set, new Date())).toEqual({ kind: "now" });
    expect(waits()).toBe(false);
  });

  test("picking a day sets no time, and says one is needed", () => {
    mount();

    tap(chip(t.tomorrow));

    expect(set).toEqual({ day: "2026-12-22", time: null });
    expect(field().props.value).toBe("");
    expect(leaveAt(set, new Date())).toEqual({ kind: "needsTime" });
    expect(field().props.placeholder).toBe(t.timeNeeded);
    expect(waits()).toBe(true);
  });

  test("clearing the time keeps the day", () => {
    mount({ day: "2026-12-22", time: 9 * 60 });

    tap(named(t.clearTime));

    expect(set).toEqual({ day: "2026-12-22", time: null });
    expect(chip(t.tomorrow).props["aria-pressed"]).toBe(true);
  });

  test("clearing the time today leaves now, not the time it was cleared at", () => {
    mount({ day: "2026-12-21", time: 20 * 60 });

    tap(named(t.clearTime));

    expect(set).toBeNull();
    vi.setSystemTime(new Date(2026, 11, 21, 19, 45));
    expect(leaveAt(set, new Date())).toEqual({ kind: "now" });
  });

  test("Today keeps a time set", () => {
    mount({ day: "2026-12-22", time: 20 * 60 });

    tap(chip(t.today));

    expect(set).toEqual({ day: "2026-12-21", time: 20 * 60 });
  });

  test("a time well past today says so, and is not moved to tomorrow", () => {
    mount();

    type("07:00");

    expect(set).toEqual({ day: "2026-12-21", time: 7 * 60 });
    expect(leaveAt(set, new Date())).toEqual({ kind: "passed" });
    expect(waits()).toBe(true);
  });
});
