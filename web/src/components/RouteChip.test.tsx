import type { ReactElement, ReactNode } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, test, vi } from "vitest";
import { t } from "../lib/i18n";
import { number } from "../lib/sprites";
import type { Route } from "../lib/types";
import { RouteChip } from "./RouteChip";

const ROUTE: Route = { id: "r1", short: "1A", long: "Stop 0 - Stop 4", type: "bus" };

type Props = {
  "aria-label"?: string;
  "aria-pressed"?: boolean;
  children?: ReactNode;
  onClick?: () => void;
  onContextMenu?: () => void;
};

function elements(node: ReactNode): ReactElement<Props>[] {
  if (Array.isArray(node)) return node.flatMap(elements);
  if (!node || typeof node !== "object" || !("props" in node)) return [];
  const el = node as ReactElement<Props>;
  return [el, ...elements(el.props.children)];
}

const chip = (watched: boolean) => {
  const on = { watch: vi.fn(), line: vi.fn() };
  const props = { route: ROUTE, watched, onWatch: on.watch, onLine: on.line };
  const buttons = elements(RouteChip(props)).filter((el) => el.type === "button");
  return { on, buttons, html: renderToStaticMarkup(<RouteChip {...props} />) };
};

describe("RouteChip", () => {
  test("opens the line from its body and watches from its other part", () => {
    const { on, buttons } = chip(false);

    const [body, watch] = buttons;
    body!.props.onClick!();
    expect(on.line).toHaveBeenCalledOnce();
    expect(on.watch).not.toHaveBeenCalled();
    watch!.props.onClick!();
    expect(on.line).toHaveBeenCalledOnce();
    expect(on.watch).toHaveBeenCalledOnce();
  });

  test("names the line part after the route, so either part can be found", () => {
    const { buttons } = chip(false);

    expect(buttons[0]!.props["aria-label"]).toBe(t.lineOf(ROUTE.type, number(ROUTE.short)));
  });

  test("says whether the route is watched", () => {
    expect(chip(true).buttons[1]!.props["aria-pressed"]).toBe(true);
    expect(chip(false).buttons[1]!.props["aria-pressed"]).toBe(false);
    expect(chip(true).html).toContain(t.unwatchRoute(ROUTE.type, number(ROUTE.short)));
    expect(chip(false).html).toContain(t.watchRoute(ROUTE.type, number(ROUTE.short)));
  });

  test("has no hidden gesture", () => {
    for (const el of elements(RouteChip({ route: ROUTE, watched: true, onWatch() {}, onLine() {} }))) {
      expect(el.props.onContextMenu).toBeUndefined();
    }
  });
});

test("names a route as a rider says it, without the city's letter", () => {
  expect(t.lineOf("bus", number("А48"))).toMatch(/^(Bus|Автобус) 48$/);
  expect(t.watchRoute("tram", number("Т07"))).toMatch(/^(Watch Tram 7 on the map|Стежити за трамваєм 7 на мапі)$/);
});
