import { useLayoutEffect, useRef, useState } from "react";
import type { UrlState } from "../lib/url";
import { TABS } from "../lib/url";
import { t } from "../lib/i18n";
import { Icon, type IconName } from "./Icon";

type Tab = UrlState["tab"];

/** Each tab's glyph, the app's (`_Tabs` in `home.dart`) */
const GLYPHS: Record<Tab, IconName> = { map: "map", lines: "timeline", plan: "directions", mine: "account" };

/** The bar's inset and a tab's own padding each side, the glyph and its gap,
 *  px: what a label needs around it to stand beside its glyph */
const BESIDE_PX = 2 * 4 + 2 * 6 + 18 + 4;

/** The four tabs, each an icon and its label, as in the app: the label beside
 *  its icon while every label fits so, under it on every tab otherwise, so the
 *  four stay alike. One font weight throughout, so choosing a tab does not
 *  resize its label. The bar's inset is each tab's own padding, so a tap
 *  anywhere on the bar lands on a tab */
export function TabBar({ tab, onTab, hidden }: { tab: Tab; onTab: (tab: Tab) => void; hidden: boolean }) {
  const bar = useRef<HTMLElement>(null);
  const [stacked, setStacked] = useState(false);
  useLayoutEffect(() => {
    const nav = bar.current;
    if (!nav) return;
    // A label's own width does not depend on the layout, so this settles
    const measure = () =>
      setStacked(
        [...nav.querySelectorAll<HTMLElement>("[data-tab]")].some(
          (b) => b.querySelector<HTMLElement>("[data-label]")!.scrollWidth + BESIDE_PX > b.clientWidth,
        ),
      );
    measure();
    const seen = new ResizeObserver(measure);
    seen.observe(nav);
    return () => seen.disconnect();
  }, []);
  return (
    <nav
      ref={bar}
      className={`bar absolute inset-x-3 bottom-3 z-30 grid h-13 grid-cols-4 text-sm sm:right-auto sm:left-1/2 sm:w-[28rem] sm:-translate-x-1/2 ${
        hidden ? "max-sm:hidden" : ""
      }`}
    >
      {TABS.map((v) => (
        <button
          key={v}
          data-tab
          aria-current={tab === v ? "page" : undefined}
          onClick={() => onTab(v)}
          className="group min-w-0 rounded-full p-1 font-medium"
        >
          <span
            className={`flex h-full items-center justify-center rounded-full px-1.5 transition-colors ${
              stacked ? "flex-col" : "gap-1"
            } ${tab === v ? "bg-accent/15 text-accent" : "text-slate-400 group-hover:text-slate-200"}`}
          >
            <Icon name={GLYPHS[v]} className="size-[18px] shrink-0" />
            <span data-label className="max-w-full truncate whitespace-nowrap">
              {{ map: t.map, lines: t.lines, plan: t.plan, mine: t.mine }[v]}
            </span>
          </span>
        </button>
      ))}
    </nav>
  );
}
