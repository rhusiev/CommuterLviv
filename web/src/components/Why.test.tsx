/** A hint opened by a tap stays open: a browser follows a tap with a made-up
 *  mouse leaving, which closed it at once on a phone (U5-4) */

import type { ReactNode } from "react";
import { act, create, type ReactTestRenderer } from "react-test-renderer";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("window", globalThis);
// The bubble's own layer needs a page; only whether it is drawn matters here
vi.mock("./Floating", () => ({
  Floating: ({ children }: { children: ReactNode }) => <span role="tooltip">{children}</span>,
}));

const { Why } = await import("./Why");

let root: ReactTestRenderer;
beforeEach(() => {
  vi.useFakeTimers();
  act(() => {
    root = create(<Why why="Because" label="About" />);
  });
});
afterEach(() => {
  act(() => root.unmount());
  vi.useRealTimers();
});

const shown = () => root.root.findAll((n) => n.props.role === "tooltip").length > 0;
const outer = () => root.root.findByType("span");
const pointer = (name: "onPointerEnter" | "onPointerLeave", pointerType: string) =>
  act(() => {
    outer().props[name]({ pointerType });
    vi.advanceTimersByTime(500);
  });

describe("Why", () => {
  test("a tap opens it, and the mouse leaving that follows a tap leaves it open", () => {
    pointer("onPointerEnter", "touch");
    act(() => root.root.findByType("button").props.onClick({ stopPropagation: () => {} }));
    pointer("onPointerLeave", "touch");

    expect(shown()).toBe(true);
  });

  test("a mouse opens it on hover and closes it on leaving", () => {
    pointer("onPointerEnter", "mouse");
    expect(shown()).toBe(true);

    pointer("onPointerLeave", "mouse");
    expect(shown()).toBe(false);
  });
});
