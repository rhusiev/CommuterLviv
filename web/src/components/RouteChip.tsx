import type { ReactNode } from "react";
import { t } from "../lib/i18n";
import type { Route } from "../lib/types";
import { RouteBadge } from "./RouteBadge";
import { Icon } from "./Icon";

/** A route, the same chip wherever one is shown: its body opens the route's
 *  line, and the segment beside it watches the route on the map or stops
 *  watching it. Opening is what a tap on a line is for, so watching gets its
 *  own explicit target instead of hiding behind the whole chip. Both are
 *  drawn as targets of their own - a split button, two shapes a hair apart -
 *  so a press lights the whole of what it presses and nothing hides behind
 *  a long press. */
export function RouteChip({
  route,
  watched,
  onWatch,
  onLine,
  children,
  className = "",
}: {
  route: Route;
  watched: boolean;
  onWatch: () => void;
  onLine: () => void;
  /** Said in the body after the badge, such as a countdown */
  children?: ReactNode;
  className?: string;
}) {
  return (
    <span className={`inline-flex items-stretch gap-0.5 text-sm ${className}`}>
      <button
        onClick={onLine}
        aria-label={t.lineOf(route.short)}
        title={t.showLine}
        className="flex min-w-0 flex-1 items-center gap-1.5 rounded-l-control rounded-r-sm bg-raised/70 py-1 pl-1 pr-1.5 hover:bg-raised"
      >
        <RouteBadge
          route={route}
          muted={!watched}
          className={`px-1.5 py-0.5 ${watched ? "" : "text-slate-400"}`}
        />
        {/* The watch state as a mark, not only a colour and a hover title */}
        {watched && <Icon name="check" className="size-3.5 shrink-0 text-accent" />}
        {children}
        <Icon name="right" className="size-3.5 shrink-0 text-slate-500" />
      </button>
      <button
        onClick={onWatch}
        aria-pressed={watched}
        aria-label={watched ? t.unwatchRoute(route.short) : t.watchRoute(route.short)}
        title={watched ? t.unwatchRoute(route.short) : t.watchRoute(route.short)}
        className="flex w-11 shrink-0 items-center justify-center rounded-l-sm rounded-r-control bg-raised/70 text-slate-400 hover:bg-raised hover:text-slate-100"
      >
        <Icon
          name="eye"
          className={`size-4 ${watched ? "text-accent" : ""}`}
        />
      </button>
    </span>
  );
}
