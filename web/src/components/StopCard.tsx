import { stopTitle } from "../lib/catalog";
import { allEnd, countdown, nextPerRoute } from "../lib/eta";
import { RouteChip } from "./RouteChip";
import { number } from "../lib/sprites";
import type { Arrival, Catalog } from "../lib/types";
import { t } from "../lib/i18n";
import { Icon } from "./Icon";
import { Close } from "./Cross";
import { ScrollCue } from "./ScrollCue";

/** What is due here, then every route that calls here. Every route chip on it,
 * due or not, watches its route or stops watching it, and opens its line from
 * its `›`. What is due covers every route through the stop, watched or not. */
export function StopCard({
  catalog,
  stop,
  arrivals,
  pinned,
  onPin,
  watching,
  onToggle,
  onRoute,
  onFromHere,
  onToHere,
  onClose,
  lowFloor = false,
}: {
  catalog: Catalog;
  stop: number;
  arrivals: Arrival[] | undefined;
  pinned: boolean;
  onPin: () => void;
  /** The routes picked, by id */
  watching: Set<string>;
  onToggle: (id: string) => void;
  /** The line, from a chip's body */
  onRoute: (i: number) => void;
  /** Plan from this stop, or to it */
  onFromHere?: () => void;
  onToHere?: () => void;
  onClose: () => void;
  /** Mark the vehicles the feed calls low floor */
  lowFloor?: boolean;
}) {
  const s = catalog.stops[stop];
  if (!s) return null;
  const { name, code } = stopTitle(s);
  const due = nextPerRoute(arrivals ?? []).filter((a) => catalog.routes[a.route]);

  return (
    <div className="panel pointer-events-auto min-h-0 overflow-y-auto p-3">
      <div className="flex items-center gap-2">
        <div className="min-w-0 flex-1">
          {/* The code named as a code, as every other place names the stop */}
          <div className="flex items-center gap-1.5">
            <h3 className="truncate font-medium text-slate-100">{name}</h3>
            {/* The code as a secondary tag, named as a code to a screen
                reader, as in the app */}
            {code && (
              <span className="shrink-0 rounded-full bg-raised/70 px-2 py-0.5 text-xs text-slate-400">
                <span className="sr-only">{t.stopCode} </span>
                {code}
              </span>
            )}
          </div>
        </div>
        {/* An icon rather than a word, whose length would change on tap and
            shift the close button beside it */}
        <button
          onClick={onPin}
          aria-pressed={pinned}
          aria-label={pinned ? t.unpin : t.pin}
          title={pinned ? t.unpin : t.pin}
          className={`flex size-11 shrink-0 items-center justify-center rounded-control transition-colors ${
            pinned
              ? "bg-accent/15 text-accent"
              : "text-slate-400 hover:bg-raised/70 hover:text-slate-200"
          }`}
        >
          <Icon name="pin" filled={pinned} />
        </button>
        <Close onClick={onClose} />
      </div>

      {(onFromHere || onToHere) && (
        <div className="mt-1 flex flex-wrap gap-1.5">
          {onFromHere && (
            <button onClick={onFromHere} className="btn-quiet flex items-center gap-1 px-2 text-xs">
              <Icon name="origin" className="size-3.5" />
              {t.fromHere}
            </button>
          )}
          {onToHere && (
            <button onClick={onToHere} className="btn-quiet flex items-center gap-1 px-2 text-xs">
              <Icon name="destination" className="size-3.5" />
              {t.toHere}
            </button>
          )}
        </div>
      )}

      {due.length === 0 ? (
        <p className="mt-2 text-xs text-slate-400">
          {allEnd(arrivals ?? []) ? t.lineEnds : t.nothingDue}
        </p>
      ) : (
        <>
          <h4 className="mt-3 text-xs font-medium text-slate-400">{t.dueNext}</h4>
          <ul className="mt-1 flex flex-wrap gap-1">
          {due.map((a) => {
            const r = catalog.routes[a.route]!;
            return (
              <li key={a.route}>
                <RouteChip
                  route={r}
                  watched={watching.has(r.id)}
                  onWatch={() => onToggle(r.id)}
                  onLine={() => onRoute(a.route)}
                >
                  <Due arrival={a} lowFloor={lowFloor} />
                </RouteChip>
              </li>
            );
          })}
          </ul>
        </>
      )}
      <Doubts catalog={catalog} due={due} />

      <h4 className="mt-3 text-xs font-medium text-slate-400">{t.callsHere}</h4>
      <div className="mt-1 flex flex-wrap gap-1">
        {s.routes.map((i) => {
          const r = catalog.routes[i];
          if (!r) return null;
          return (
            <RouteChip
              key={r.id}
              route={r}
              watched={watching.has(r.id)}
              onWatch={() => onToggle(r.id)}
              onLine={() => onRoute(i)}
            />
          );
        })}
      </div>
      <ScrollCue />
    </div>
  );
}

/** The countdown on a route's chip: amber when its vehicle is doubted, italic
 *  on a trip yet to start, and marked when low floor and asked to */
function Due({ arrival: a, lowFloor }: { arrival: Arrival; lowFloor: boolean }) {
  const tone = a.doubt ? "text-amber-300" : "text-slate-400";
  return (
    <span className={`flex items-center gap-1 text-xs ${tone} ${a.planned ? "italic" : ""}`}>
      {a.planned && <Icon name="clock" className="size-3.5 shrink-0" />}
      {countdown(a.t)}
      {lowFloor && a.low_floor && (
        <span title={t.lowFloor} aria-label={t.lowFloor} className="text-accent">
          <Icon name="wheelchair" className="size-3.5" />
        </span>
      )}
    </span>
  );
}

/** Why an amber time is amber, one line a route, only while one is */
function Doubts({ catalog, due }: { catalog: Catalog; due: Arrival[] }) {
  const doubted = due.filter((a) => a.doubt);
  if (doubted.length === 0) return null;
  return (
    <div className="mt-1.5 space-y-0.5 text-xs text-amber-300">
      {doubted.map((a) => (
        <p key={a.route}>{t.doubt[a.doubt!](number(catalog.routes[a.route]!.short))}</p>
      ))}
    </div>
  );
}

