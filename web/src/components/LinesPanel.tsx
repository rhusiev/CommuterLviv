import { useEffect, useId, useMemo, useRef, useState } from "react";
import { api } from "../lib/api";
import { clock, countdown, mins } from "../lib/eta";
import { lastNextDay, lineHours, lineRows, recentRoutes, routeKept, routesNear, shownSet, withoutCode, type Direction } from "../lib/lines";
import { hereOnce, ONE_FIX, type NoFix } from "../lib/position";
import { usePhone } from "../lib/screen";
import type { Arrival, Catalog, Route, RouteSet } from "../lib/types";
import { t } from "../lib/i18n";
import { ModeIcon, RouteBadge } from "./RouteBadge";
import { RouteChip } from "./RouteChip";
import { Floating } from "./Floating";
import { Icon, type IconName } from "./Icon";
import { Why } from "./Why";

/** The routes, to watch or to open one line of; and the one line open.
 *
 * A set is the selection at the moment it was saved: editing the selection
 * does not touch it until it is saved again, under its name or a new one.
 * Renaming and deleting sets is in the Mine tab. */

/** Around a five-minute walk. Chosen, not derived */
export const NEAR_LINES_M = 500;
/** A fix this old still says where you are for picking nearby routes */
const NEAR_FIX_AGE_MS = 60_000;
const TICK_MS = 15_000;

type BrowseProps = {
  catalog: Catalog;
  picked: Set<string>;
  onToggle: (id: string) => void;
  /** Watches every route in the catalog, or none, as no saved set */
  onPick: (all: boolean) => void;
  /** The line, from a chip's body or a recently opened row */
  onOpen: (i: number) => void;
  /** Route ids, latest first */
  recent: string[];
  sets: RouteSet[];
  active: string | null;
  onActivate: (set: RouteSet) => void;
  onCreate: (name: string) => Promise<void>;
  onUpdate: (set: RouteSet) => Promise<void>;
};

/** Two things, kept apart: what the map watches, in one toolbar - a box that
 *  watches every route or none, the saved sets, and saving the ticks as one -
 *  and the list of routes, which its own filters only narrow. On a phone the
 *  toolbar is last, at the foot; on a wider page first, at the top */
export function LinesBrowse(p: BrowseProps) {
  const [onlyWatched, setOnlyWatched] = useState(false);
  const [near, setNear] = useState<Set<number> | null>(null);
  const [why, setWhy] = useState("");
  const [query, setQuery] = useState("");

  const toggleNear = () => {
    setWhy("");
    if (near) return setNear(null);
    hereOnce({ ...ONE_FIX, maximumAge: NEAR_FIX_AGE_MS }).then(
      (pos) => {
        const at = { lat: pos.coords.latitude, lon: pos.coords.longitude };
        const found = routesNear(p.catalog, at, NEAR_LINES_M);
        setNear(found);
        if (found.size === 0) setWhy(t.nothingNearLines(NEAR_LINES_M));
      },
      (no: NoFix) => setWhy(t.noFix[no]),
    );
  };

  const groups = useMemo(() => {
    const keep = (r: Route, i: number) => routeKept(r, i, p.picked, onlyWatched, near, query);
    return byKind(p.catalog, keep);
  }, [p.catalog, p.picked, onlyWatched, near, query]);

  const recent = recentRoutes(p.catalog, p.recent, p.picked, onlyWatched, near, query);
  // Clear hands focus back to the field it emptied, not to the page
  const filterAt = useRef<HTMLInputElement>(null);

  // On a phone the filter and what the map watches stand at the foot, in
  // thumb's reach and over the keyboard, with the list above them, as in the app
  const phone = usePhone();
  const filters = (
    <>
      <div className="relative">
        <Icon name="search" className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" />
        <input
          ref={filterAt}
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onKeyDown={(e) => e.key === "Escape" && setQuery("")}
          placeholder={t.filter}
          aria-label={t.filter}
          name="filter"
          autoComplete="off"
          className="field w-full py-1.5 pl-9 pr-11 max-sm:text-base"
        />
        {query !== "" && (
          <button
            onClick={() => {
              setQuery("");
              filterAt.current?.focus();
            }}
            title={t.clear}
            aria-label={t.clear}
            className="absolute right-0 top-1/2 grid size-11 -translate-y-1/2 place-items-center rounded-full text-slate-400 hover:text-slate-200"
          >
            <Icon name="clear" className="size-4" />
          </button>
        )}
      </div>
      <div className="flex flex-wrap gap-1">
        <Narrow on={near !== null} onClick={toggleNear} icon={near !== null ? "check" : "near"}>
          {t.nearLines}
        </Narrow>
        {/* The tick is the on state, so it is there only while on */}
        <Narrow on={onlyWatched} onClick={() => setOnlyWatched((on) => !on)} icon={onlyWatched ? "check" : null}>
          {t.onlyWatched}
        </Narrow>
      </div>
    </>
  );

  return (
    <div className="flex min-h-0 flex-col gap-2">
      {!phone && <Toolbar {...p} />}
      {!phone && filters}
      {why && <p className="text-xs text-slate-400">{why}</p>}
      {onlyWatched && p.picked.size === 0 && <p className="text-xs text-slate-400">{t.noneWatchedFiltered}</p>}
      {query.trim() !== "" &&
        recent.length === 0 &&
        groups.every(([, routes]) => routes.length === 0) && (
          <>
            <p className="text-xs text-slate-400">{t.noLinesMatch}</p>
            {/* Nothing passes: the way back is one tap, not three */}
            <button
              onClick={() => {
                setQuery("");
                setOnlyWatched(false);
                setNear(null);
              }}
              className="btn-quiet flex items-center gap-1.5 self-start text-xs"
            >
              <Icon name="clear" className="size-4" />
              {t.clearFilter}
            </button>
          </>
        )}
      {recent.length > 0 && (
        <section>
          <h2 className="text-xs text-slate-400">{t.recentLines}</h2>
          <div className="mt-1 flex flex-wrap gap-1">
            {recent.map((i) => {
              const r = p.catalog.routes[i]!;
              return (
                <RouteChip
                  key={r.id}
                  route={r}
                  watched={p.picked.has(r.id)}
                  onWatch={() => p.onToggle(r.id)}
                  onLine={() => p.onOpen(i)}
                />
              );
            })}
          </div>
        </section>
      )}
      <section className="flex min-h-0 flex-1 flex-col">
        <RouteGrid groups={groups} picked={p.picked} onToggle={p.onToggle} onOpen={p.onOpen} />
      </section>
      {phone && filters}
      {phone && <Toolbar {...p} />}
    </div>
  );
}

/** Grouped by vehicle type, in catalog order: tram 1 and bus 1 are different
 * lines that would otherwise sit in one undivided grid */
function byKind(cat: Catalog, keep: (r: Route, i: number) => boolean) {
  const out = new Map<string, (readonly [Route, number])[]>();
  cat.routes.forEach((r, i) => {
    if (keep(r, i)) out.set(r.type, [...(out.get(r.type) ?? []), [r, i] as const]);
  });
  return [...out];
}

/** A filter on the list alone, on or off: outlined, with its icon, so it does
 *  not read as one of the choices of what the map watches. In the one chip
 *  style of both clients, the options' `Choice`'s */
function Narrow({
  on,
  onClick,
  icon,
  children,
}: {
  on: boolean;
  onClick: () => void;
  icon: IconName | null;
  children: React.ReactNode;
}) {
  return (
    <button
      aria-pressed={on}
      onClick={onClick}
      className={`flex h-11 items-center gap-1 rounded-full px-3 text-sm ring-1 transition-colors ${
        on ? "bg-accent/15 text-accent ring-accent/60" : "text-slate-300 ring-white/15 hover:bg-white/5"
      }`}
    >
      {icon && <Icon name={icon} className="size-4" />}
      {children}
    </button>
  );
}

/** What the map watches, in one row: a box that, as a mail client's select-all,
 *  watches every route when none is and none otherwise, how many are watched,
 *  the saved sets, and saving these as one */
function Toolbar(p: BrowseProps) {
  const [naming, setNaming] = useState(false);
  const [name, setName] = useState("");
  const [error, setError] = useState("");
  const saver = useRef<HTMLButtonElement>(null);
  const why = useId();
  const needs = useId();
  // A draft left behind would join the next name typed
  const done = () => {
    setNaming(false);
    setName("");
    setError("");
    saver.current?.focus();
  };
  const total = p.catalog.routes.length;
  const n = p.picked.size;
  const { set: current, edited: changed } = shownSet(p.sets, p.active, p.picked);
  // A name already taken saves over that set, not beside it as a twin
  const typed = name.trim();
  const same = p.sets.find((s) => s.name.trim().toLocaleLowerCase() === typed.toLocaleLowerCase());

  const guard = (fn: () => Promise<void>) => async () => {
    setError("");
    try {
      await fn();
    } catch (err) {
      setError(err instanceof Error ? err.message : t.failed);
    }
  };

  return (
    <section>
      <div className="flex items-center gap-2">
        <button
          role="checkbox"
          aria-checked={n === 0 ? false : n === total ? true : "mixed"}
          // Named by what a tap does now, as the app's box is: a ticked box
          // called "Watch every line" would read as not yet done
          aria-label={n === 0 ? t.watchAll : t.watchNone}
          title={n === 0 ? t.watchAll : t.watchNone}
          onClick={() => p.onPick(n === 0)}
          className="flex size-11 shrink-0 items-center justify-center"
        >
          <span
            className={`flex size-5 items-center justify-center rounded border-2 ${
              n === 0 ? "border-slate-500 hover:border-slate-300" : "border-accent bg-accent text-plate"
            }`}
          >
            {n > 0 && <Icon name={n === total ? "check" : "minus"} className="size-3.5" />}
          </span>
        </button>
        {/* The count is a fact and stays whole; the set's name gives way */}
        <span className="shrink-0 text-sm whitespace-nowrap text-slate-200">{t.onMapOf(n, total)}</span>
        <span className="min-w-0 flex-1">
          {p.sets.length > 0 && (
            <SetPicker
              sets={p.sets}
              current={current}
              changed={changed}
              canUpdate={n > 0}
              onActivate={p.onActivate}
              onUpdate={(s) => void guard(() => p.onUpdate(s))()}
            />
          )}
        </span>
        <button
          ref={saver}
          aria-haspopup="dialog"
          aria-expanded={naming}
          onClick={() => setNaming(true)}
          // With nothing watched, it says what saving needs first: in the
          // pointer's hint and, keeping its name, to a screen reader
          title={n === 0 ? t.saveNeedsLine : t.saveAsSet}
          aria-label={t.saveAsSet}
          aria-describedby={n === 0 ? needs : undefined}
          className="grid size-11 shrink-0 place-items-center rounded-full text-slate-300 enabled:hover:bg-raised disabled:text-slate-600"
        >
          <Icon name="bookmarkPlus" className="size-5" />
        </button>
        <span id={needs} hidden>
          {t.saveNeedsLine}
        </span>
      </div>
      {/* It floats, as the list of sets does: naming moves nothing */}
      {naming && (
        <Floating
          anchor={saver}
          onAway={done}
          align="right"
          up
          // With nothing watched it is a note: the first tap on an eye
          // watches that line, not only closes the note
          through={n === 0}
          trap={n > 0}
          role="dialog"
          aria-label={t.saveAsSet}
          className="panel w-80 max-w-[calc(100vw-1rem)] bg-panel p-3"
        >
          {/* Opened with nothing watched: it says what to watch first, and
              the field and Save stay in place, off */}
          {n === 0 && (
            <p id={why} className="mb-2 text-xs text-slate-400">
              {t.saveNeedsLine}
            </p>
          )}
          {/* Over the set shown, by its name: nothing is overwritten unnamed */}
          {changed && current && (
            <button
              autoFocus
              disabled={n === 0}
              // The label stays its name; the note above says why it is off
              aria-describedby={n === 0 ? why : undefined}
              onClick={() =>
                void guard(async () => {
                  await p.onUpdate(current);
                  done();
                })()
              }
              onKeyDown={(e) => e.key === "Escape" && done()}
              className="btn-quiet mb-2 h-11 w-full truncate"
            >
              {t.updateSet(current.name)}
            </button>
          )}
          <form
            className="flex gap-2"
            onSubmit={(e) => {
              e.preventDefault();
              if (n === 0 || !typed) return;
              void guard(async () => {
                await (same ? p.onUpdate(same) : p.onCreate(typed));
                done();
              })();
            }}
          >
            <input
              autoFocus={!changed}
              disabled={n === 0}
              aria-describedby={n === 0 ? why : undefined}
              value={name}
              maxLength={SET_NAME_MAX}
              onChange={(e) => setName(e.target.value)}
              onKeyDown={(e) => e.key === "Escape" && done()}
              placeholder={t.nameSet}
              aria-label={t.nameSet}
              className="field min-w-0 flex-1 py-1.5 disabled:opacity-60"
            />
            <button
              disabled={n === 0 || !typed}
              aria-describedby={n === 0 ? why : undefined}
              className="btn min-h-11 max-w-[60%] truncate disabled:bg-raised/70 disabled:text-slate-400"
            >
              {same ? t.updateSet(same.name) : t.save}
            </button>
          </form>
          {error && (
            <p role="alert" className="mt-2 text-xs text-rose-400">
              {error}
            </p>
          )}
        </Floating>
      )}
      {!naming && error && (
        <p role="alert" className="mt-1 text-xs text-rose-400">
          {error}
        </p>
      )}
    </section>
  );
}

/** The server's limit on a set's name, characters */
export const SET_NAME_MAX = 40;

/** The saved sets as one pill - the shown set's name, or "Sets" - opening a
 *  floating list, the phone's menu chip: a native select drew the browser's
 *  own box and cut the name short */
function SetPicker({
  sets,
  current,
  changed,
  canUpdate,
  onActivate,
  onUpdate,
}: {
  sets: RouteSet[];
  current: RouteSet | undefined;
  /** What is watched no longer matches `current`: its name alone would claim
   *  the map shows it, so it is marked edited and the menu offers Update */
  changed: boolean;
  /** Something is watched to save into it */
  canUpdate: boolean;
  onActivate: (s: RouteSet) => void;
  onUpdate: (s: RouteSet) => void;
}) {
  const [open, setOpen] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    list.current?.querySelector<HTMLElement>("[aria-checked=true], [role=menuitemradio]")?.focus();
    const off = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setOpen(false);
        button.current?.focus();
      }
    };
    document.addEventListener("keydown", off);
    return () => document.removeEventListener("keydown", off);
  }, [open]);
  const pick = (s: RouteSet) => {
    setOpen(false);
    button.current?.focus();
    onActivate(s);
  };
  return (
    <>
      <button
        ref={button}
        aria-haspopup="menu"
        aria-expanded={open}
        title={current ? (changed ? `${current.name}, ${t.setChanged}` : current.name) : t.setsMenu}
        onClick={() => setOpen(!open)}
        className={`flex min-h-11 max-w-full items-center gap-1 rounded-full pr-2 pl-3 text-base ring-1 ring-hair hover:bg-white/5 sm:text-sm ${current ? "text-slate-100" : "text-slate-300"}`}
      >
        {/* The name takes the row's free width; the edited mark is an icon,
            so the name stays readable beside it */}
        <span className="truncate">{current?.name ?? t.setsMenu}</span>
        {current && changed && (
          <span className="flex shrink-0 items-center text-slate-400">
            <Icon name="edit" className="size-4" />
            <span className="sr-only">{t.setChanged}</span>
          </span>
        )}
        <Icon name="down" className="size-4 shrink-0" />
      </button>
      {open && (
        <Floating
          anchor={button}
          onAway={() => setOpen(false)}
          up
          role="menu"
          aria-label={t.setsMenu}
          className="panel w-64 max-w-[calc(100vw-1rem)] overflow-y-auto bg-panel p-1"
        >
          <div ref={list}>
            {/* Edited: saving into the set shown, by its name, comes first */}
            {current && changed && (
              <button
                role="menuitem"
                disabled={!canUpdate}
                onClick={() => {
                  setOpen(false);
                  button.current?.focus();
                  onUpdate(current);
                }}
                className="mb-1 flex min-h-11 w-full items-center gap-2 rounded-lg border-b border-hair px-3 text-left text-base enabled:hover:bg-white/5 focus-visible:bg-white/5 disabled:text-slate-500 sm:text-sm"
              >
                <Icon name="bookmarkPlus" className="size-4 shrink-0" />
                <span className="min-w-0 flex-1 break-words py-1.5">
                  {t.updateSet(current.name)}
                  {/* Off with nothing watched: why, in sight, not only on hover */}
                  {!canUpdate && <span className="block text-xs text-slate-400">{t.saveNeedsLine}</span>}
                </span>
              </button>
            )}
            {sets.map((s) => (
              <button
                key={s.id}
                role="menuitemradio"
                aria-checked={s.id === current?.id}
                onClick={() => pick(s)}
                className="flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-base hover:bg-white/5 focus-visible:bg-white/5 sm:text-sm"
              >
                <span className="min-w-0 flex-1 break-words">{s.name}</span>
                {s.id === current?.id && <Icon name="check" className="size-4 shrink-0 text-accent" />}
              </button>
            ))}
          </div>
        </Floating>
      )}
    </>
  );
}

function RouteGrid({
  groups,
  picked,
  onToggle,
  onOpen,
}: {
  groups: [string, (readonly [Route, number])[]][];
  picked: Set<string>;
  onToggle: (id: string) => void;
  onOpen: (i: number) => void;
}) {
  return (
    <div data-chips className="mt-2 min-h-0 space-y-2 overflow-y-auto">
      {groups.map(([type, routes]) => (
        <div key={type}>
          <h3 className="mb-1 text-xs text-slate-400">{t.kinds[type] ?? type}</h3>
          {/* Columns, so a chip wider than the rest does not shift the ones after it */}
          <div className="grid grid-cols-[repeat(auto-fill,minmax(8.25rem,1fr))] gap-1">
            {routes.map(([r, i]) => (
              <RouteChip
                key={r.id}
                route={r}
                watched={picked.has(r.id)}
                onWatch={() => onToggle(r.id)}
                onLine={() => onOpen(i)}
              />
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}

type LineProps = {
  catalog: Catalog;
  route: number;
  /** Each way the line runs; empty until the shapes are in */
  ways: Direction[];
  way: number;
  onWay: (way: number) => void;
  arrivals: Record<string, Arrival[]>;
  onStop: (i: number) => void;
  onBack: () => void;
  /** Down to its title alone, so the map shows the line */
  folded: boolean;
  onFold: (folded: boolean) => void;
};

/** One line: its stops one way, with what this route has due at each and
 * where its vehicles are */
export function LineView(p: LineProps) {
  const [now, setNow] = useState(() => Date.now() / 1000);
  useEffect(() => {
    const id = setInterval(() => setNow(Date.now() / 1000), TICK_MS);
    return () => clearInterval(id);
  }, []);
  const r = p.catalog.routes[p.route]!;
  const shown = p.ways[p.way];
  const rows = shown ? lineRows(shown.stops, p.arrivals, p.route) : [];
  const last = shown?.stops.at(-1);
  const dep = useDepartures(p.route, shown?.stops[0]);
  const phone = usePhone();

  return (
    <div className="flex min-h-0 flex-col gap-2">
      <div className="flex items-center gap-0">
        <button onClick={p.onBack} title={t.back} aria-label={t.back} className="-mx-2 flex size-11 shrink-0 items-center justify-center rounded-control text-slate-400 hover:bg-raised/70 hover:text-slate-200">
          <Icon name="left" />
        </button>
        {/* Folded, the title opens it again, as a folded journey's strip does */}
        <button
          onClick={() => p.folded && p.onFold(false)}
          disabled={!p.folded}
          title={p.folded ? t.showStops : undefined}
          className="flex min-h-11 min-w-0 flex-1 items-center gap-2 text-left"
        >
          <RouteBadge route={r} className="px-1.5 py-0.5 text-xs" />
          <span className="min-w-0 flex-1 truncate text-sm text-slate-300">{r.long}</span>
        </button>
        {/* It folds to the edge it stands on, like the journey: a phone's foot */}
        <button
          onClick={() => p.onFold(!p.folded)}
          title={p.folded ? t.showStops : t.hideStops}
          aria-label={p.folded ? t.showStops : t.hideStops}
          aria-expanded={!p.folded}
          className="flex size-11 shrink-0 items-center justify-center rounded-control text-slate-400 hover:bg-raised/70 hover:text-slate-200"
        >
          <Icon name={p.folded === phone ? "up" : "down"} className="size-4" />
        </button>
      </div>
      {!p.folded && <LineBody {...p} rows={rows} last={last} now={now} dep={dep} />}
    </div>
  );
}

/** The route's departures today from the stop a way starts at; empty until
 * known, and when the timetable cannot say */
function useDepartures(route: number, stop: number | undefined) {
  const key = `${route}:${stop}`;
  const [held, setHeld] = useState<{ key: string; dep: number[] } | null>(null);
  useEffect(() => {
    if (stop === undefined) return;
    let dropped = false;
    const load = async () => {
      try {
        const answer = await api.departures(route, stop);
        if (!dropped) setHeld({ key, dep: answer.dep });
      } catch {
        // without them the line is shown as before, its hours left out
      }
    };
    void load();
    return () => {
      dropped = true;
    };
  }, [key, route, stop]);
  return held?.key === key ? held.dep : [];
}

/** When the line runs and how often, as plain chips: nothing to tap */
export function LineHours({ dep, now }: { dep: number[]; now: number }) {
  const h = lineHours(dep, now);
  if (!h) return null;
  const chips = [t.firstDeparture(clock(h.first)), t.lastDeparture(clock(h.last), lastNextDay(h))];
  if (h.every !== null) chips.push(t.everyMinutes(mins(h.every)));
  return (
    <div title={t.lineHoursHint} className="flex flex-wrap gap-1 text-xs tabular-nums text-slate-400">
      {chips.map((c) => (
        <span key={c} className="rounded-full border border-slate-700 px-2 py-0.5">
          {c}
        </span>
      ))}
    </div>
  );
}

/** Below the line's title: when it runs, its way, and its stops in order */
function LineBody(
  p: LineProps & { rows: ReturnType<typeof lineRows>; last: number | undefined; now: number; dep: number[] },
) {
  const { rows, last, now } = p;
  const r = p.catalog.routes[p.route]!;
  return (
    <>
      <LineHours dep={p.dep} now={now} />
      <div className="flex items-center gap-1">
        {last !== undefined && (
          <button
            onClick={() => p.onWay((p.way + 1) % p.ways.length)}
            disabled={p.ways.length < 2}
            title={t.otherWay}
            aria-label={t.otherWay}
            className="flex h-11 min-w-0 flex-1 items-center truncate rounded-full bg-raised/70 px-3 text-left text-sm text-slate-200 enabled:hover:bg-raised"
          >
            <span className="flex min-w-0 items-center gap-1.5">
              <Icon name="swap" className="size-4 shrink-0" />
              <span className="min-w-0 truncate">{t.towards(withoutCode(p.catalog.stops[last]!.name))}</span>
            </span>
          </button>
        )}
      </div>
      {p.ways.length > 0 && rows.length === 0 && <p className="text-xs text-slate-400">{t.noLineStops}</p>}
      {rows.length > 0 && (
        <Why why={t.nextAtStopWhy} pill="px-1 text-xs text-slate-400">
          {t.nextAtStop}
        </Why>
      )}
      {rows.length > 0 && rows.every((r) => !r.next) && (
        <p className="px-1 text-xs text-slate-400">{t.noMoreToday}</p>
      )}
      <ol className="min-h-0 flex-1 overflow-y-auto">
        {rows.map(({ stop, next, vehs, ends }) => (
          <li key={stop}>
            <button
              onClick={() => p.onStop(stop)}
              className="flex w-full items-center gap-2 rounded-md px-1 py-1.5 text-left hover:bg-raised/70"
            >
              <span className="flex w-5 shrink-0 justify-center">
                {/* The vehicle's own icon, as the app draws it; the hint over
                    the list says what it and the clock mean */}
                {vehs.length > 0 ? (
                  <span role="img" title={t.vehicleHere} aria-label={t.vehicleHere} className="text-accent">
                    <ModeIcon type={r.type} />
                  </span>
                ) : (
                  <span className="size-1.5 rounded-full bg-slate-600" />
                )}
              </span>
              <span className="min-w-0 flex-1 truncate text-sm text-slate-300">{p.catalog.stops[stop]!.name}</span>
              {!next && ends && <span className="text-xs text-slate-400">{t.lineEnds}</span>}
              {next && (
                <span
                  title={next.planned ? t.planned : undefined}
                  className={`flex items-center gap-1 text-xs tabular-nums ${next.planned ? "text-slate-400" : "text-slate-300"}`}
                >
                  {/* A timetable time is greyer, and the clock says why, as in the app */}
                  {next.planned && <Icon name="clock" className="size-3.5" />}
                  {next.planned && <span className="sr-only">{t.planned}</span>}
                  {countdown(next.t, now)}
                </span>
              )}
            </button>
          </li>
        ))}
      </ol>
    </>
  );
}
