import { useEffect, useEffectEvent, useRef, useState } from "react";
import { api, ApiError } from "../lib/api";
import { PrivateRequest, searchMode } from "../lib/mode";
import { pointLabel } from "../lib/catalog";
import { spanMins } from "../lib/eta";
import { heldLeave } from "../lib/heldLeave";
import { t } from "../lib/i18n";
import { samePlace } from "../lib/places";
import {
  heldAvoid,
  heldClose,
  heldTimetable,
  heldPrefer,
  holdAvoid,
  holdPrefer,
  holdTimetable,
  MODES,
  type Mode,
  PREFERS,
  ranked,
  type Prefer,
} from "../lib/prefer";
import { heldHurry, heldSpeed, holdSpeed } from "../lib/walking";
import type { WayPick } from "./Backups";
import { Prompt } from "./Confirm";
import { Icon, type IconName } from "./Icon";
import { JourneyOption } from "./JourneyOption";
import { RouteBadge } from "./RouteBadge";
import { Speed } from "./Speed";
import { StopSearch } from "./StopSearch";
import type { Aboard, Catalog, Journey, Place } from "../lib/types";
import type { Plan } from "../lib/types";
import type { Planner } from "../lib/planner";

/** How far ahead a tracked vehicle is predicted (`replay.HORIZON`) */
const TRACKED_MS = 45 * 60_000;

/** `name` is what it was called where it was chosen, outside the planner */
export type Point = { lat: number; lon: number; name?: string };
/** Where a journey starts: a point, or on board a vehicle */
export type Origin = Point | Aboard;

type End = "from" | "to";

/** A key per journey that follows it through re-ranking: an option keeps its
 *  own state when a backup taken is ranked in above it */
const keys = new WeakMap<Journey, number>();
let nextKey = 0;
function keyOf(j: Journey) {
  let k = keys.get(j);
  if (k === undefined) keys.set(j, (k = nextKey++));
  return k;
}

const key = (p: Point) => `${p.lat},${p.lon}`;

/** What the panel keeps of a search beyond its options: the answer itself,
 *  which names its backups while the server or the bundle still holds it; the
 *  backups fetched as options of their own, by the option, leg and backup they
 *  came from; and the option of the search's each was built from */
type Held = { plan: Plan | null; built: Map<string, Journey>; from: Map<Journey, number> };

const fresh = (plan: Plan | null): Held => ({ plan, built: new Map(), from: new Map() });

export function JourneyPanel({
  catalog,
  planner,
  from,
  to,
  picking,
  onPick,
  onSwap,
  onHere,
  onStop,
  onPoint,
  onLine,
  places,
  pinned,
  onPinStop,
  onSavePlace,
  onShow,
  onFollow,
  ask,
  onAsked,
  folded,
  onFold,
}: {
  catalog: Catalog;
  /** Answers the searches, from the server or from the offline bundle */
  planner: Planner;
  from: Origin | null;
  to: Point | null;
  /** The end waiting on a click on the map; the panel folds out of its way */
  picking: End | null;
  onPick: (which: End | null) => void;
  onSwap: () => void;
  onHere: (which: End) => void;
  onStop: (i: number) => void;
  onPoint: (which: End, at: Point) => void;
  onLine: (i: number) => void;
  places: Place[];
  /** Stops pinned already, for the fields' search rows */
  pinned: number[];
  onPinStop: (stop: number) => void;
  onSavePlace: (name: string, lat: number, lon: number) => void;
  /** The option picked to be drawn on the map, or null once none is */
  onShow: (j: Journey | null) => void;
  onFollow: (j: Journey) => void;
  /** Search as soon as both ends are set, which `onAsked` then says is done */
  ask: boolean;
  onAsked: () => void;
  /** Folded down to a strip, the map and the option on it in view */
  folded: boolean;
  onFold: (folded: boolean) => void;
}) {
  /** The ends of the last search: what it found is shown only while they are
   *  still these ends */
  const [searched, setSearched] = useState<{ from: Origin; to: Point } | null>(null);
  const current = searched?.from === from && searched?.to === to;
  const [found, setFound] = useState<Journey[] | null>(null);
  const options = current ? found : null;
  const [picked, setPicked] = useState<Journey | null>(null);
  const shown = current ? picked : null;
  const show = (j: Journey | null) => {
    setPicked(j);
    onShow(j);
  };
  // Leaving the planner takes its journey off the map
  useEffect(() => () => onShow(null), [onShow]);
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  const failed = current ? failure : null;
  /** The search's name for reporting it, until it is reported */
  const [reportable, setReportable] = useState<string | null>(null);
  const report = current ? reportable : null;
  /** How reporting it went */
  const [reported, setReported] = useState<string | null>(null);
  const reportSaid = current ? reported : null;
  const [askingNote, setAskingNote] = useState(false);
  const held = useRef(fresh(null));
  /** Newest search asked for: an older answer landing later is dropped, so
   * turning the timetable off mid-search cannot be overwritten by it */
  const askSeq = useRef(0);
  /** Unix seconds, or null for now - which is what the service assumes */
  const [at, setAt] = useState<number | null>(() => heldLeave.open());
  /** The last search left later than any vehicle is tracked */
  const [tooFar, setTooFar] = useState(false);
  /** The last search was asked for by the warning's button */
  const [askedByNote, setAskedByNote] = useState(false);
  /** Where what was found is said in words */
  const said = useRef<HTMLDivElement>(null);
  const [prefer, setPrefer] = useState<Prefer>(heldPrefer);
  /** Whether this search may rest rides on the timetable alone */
  const [timetable, setTimetable] = useState(heldTimetable);
  const [avoid, setAvoid] = useState<Mode[]>(heldAvoid);
  /** km/h, starting at the one kept as the default */
  const [speed, setSpeed] = useState(heldSpeed);
  /** The order panel, shown in the sheet under its row: an overlay below the
   * row is clipped by the sheet's own scroll, under the map on a phone */
  const [orderOpen, setOrderOpen] = useState(false);
  const [filtersOpen, setFiltersOpen] = useState(false);
  useEffect(() => {
    if (!orderOpen && !filtersOpen) return;
    const off = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setOrderOpen(false);
        setFiltersOpen(false);
      }
    };
    document.addEventListener("keydown", off);
    return () => document.removeEventListener("keydown", off);
  }, [orderOpen, filtersOpen]);
  /** What the points picked by name were called, so they keep reading so */
  const [names, setNames] = useState(() => new Map<string, string>());
  /** Options found for other ends or settings are not these ones: an answer
   *  for them is dropped, and with it any search still running, so nothing
   *  may stay "searching" for a search that can no longer land */
  const forget = () => {
    askSeq.current++;
    setBusy(false);
    setFound(null);
    setSearched(null);
    held.current = fresh(null);
    onShow(null);
  };
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    forget();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [from, to, onShow]);
  const aboard = from && "veh" in from ? from : null;
  const start = from && !("veh" in from) ? from : null;
  /** Both ends the same place: a journey from a place to itself is not one */
  const sameEnd =
    start !== null &&
    to !== null &&
    Math.abs(start.lat - to.lat) < 0.0001 &&
    Math.abs(start.lon - to.lon) < 0.0001;

  /** The types left out, which may be why nothing was found */
  const without = avoid.length ? `. ${t.leftOut(avoid.map((m) => t.kinds[m]!).join(", "))}` : "";
  /** Answered with nothing to ride */
  const bare = options !== null && !sameEnd && options.every((j) => j.rides === 0);

  /** `leaving` out these types, the ones held unless just changed */
  const search = async (leaving: Mode[] = avoid, useTimetable: boolean = timetable, byNote = false) => {
    if (!from || !to) return;
    if (sameEnd) {
      setSearched({ from, to });
      setFound([]);
      return;
    }
    const mine = ++askSeq.current;
    setSearched({ from, to });
    // Set before it passed, it is no time to leave at any more
    const leave = at !== null && at * 1000 > Date.now() ? at : null;
    if (leave !== at) {
      setAt(null);
      heldLeave.hold(null);
    }
    setTooFar(!aboard && leave !== null && leave * 1000 - Date.now() > TRACKED_MS);
    setAskedByNote(byNote);
    setBusy(true);
    setFailure(null);
    setReportable(null);
    setReported(null);
    show(null);
    try {
      // On board is now: the vehicle is tracked only as it goes
      const got = await planner.plan(
        "veh" in from ? { veh: from.veh } : [from.lat, from.lon],
        [to.lat, to.lon],
        aboard ? null : leave,
        speed,
        heldHurry(),
        leaving,
        heldClose(),
        useTimetable,
      );
      if (mine !== askSeq.current) return;
      setFound(got.options);
      setReportable(got.report ?? null);
      held.current = fresh(got);
    } catch (err) {
      if (mine !== askSeq.current) return;
      setFailure(
        err instanceof PrivateRequest
          ? t.offlineCity
          : err instanceof ApiError && err.preparing
            ? t.plannerPreparing
            : err instanceof Error
              ? err.message
              : t.failed,
      );
      setFound(null);
    } finally {
      if (mine === askSeq.current) setBusy(false);
    }
  };

  const allowTimetable = (next: boolean, byNote = false) => {
    setTimetable(next);
    // The same switch as in Settings: one state, kept in both
    holdTimetable(next);
    // Shown options may rest on what is now left out: ask again, and
    // supersede a search still in flight that was asked with it on. The
    // filters stay open, as they do for a vehicle type, so the change can be
    // taken back without reopening them
    if (found !== null || busy) void search(avoid, next, byNote);
  };

  // Long out of sight, the leave time is now again, and what was found, for it
  // or for a now long gone, goes with it
  const looked = useEffectEvent(() => {
    if (document.hidden) heldLeave.left();
    else if (heldLeave.back()) {
      setAt(null);
      heldLeave.hold(null);
      forget();
    }
  });
  useEffect(() => {
    document.addEventListener("visibilitychange", looked);
    return () => {
      document.removeEventListener("visibilitychange", looked);
      heldLeave.left();
    };
  }, []);

  // Only a new ask or new ends search; `search` reads the rest as it is
  const searchAsked = useEffectEvent(() => {
    onAsked();
    void search();
  });
  useEffect(() => {
    // A search is what the parent asked for, and the panel may only now have
    // mounted to hear it, so it cannot be started from the parent's handler
    // eslint-disable-next-line react-hooks/set-state-in-effect
    if (ask && from && to) searchAsked();
  }, [ask, from, to]);

  const sendReport = async (note: string) => {
    setAskingNote(false);
    const id = report;
    if (!id) return;
    try {
      await api.report(id, note);
      setReportable((r) => (r === id ? null : r));
      setReported(t.reported);
    } catch (err) {
      setReported(err instanceof Error ? err.message : t.failed);
    }
  };

  /** Shows `j`, folding the panel out of the way of it on the map */
  const draw = (j: Journey) => {
    show(j);
    onFold(true);
  };
  /** Draws `pick` of option `j`: the journey itself, the option riding the
   *  same, or else that way fetched and listed as an option of its own */
  const takeWay = async (j: Journey, pick: WayPick) => {
    if (pick === null) return draw(j);
    const riding = options?.[j.legs[pick.leg]?.backups?.[pick.n]?.option ?? -1];
    if (riding) return draw(riding);
    const kept = held.current;
    const option = kept.from.get(j) ?? options?.indexOf(j) ?? -1;
    const way = `${option} ${pick.leg} ${pick.n}`;
    let got = kept.built.get(way);
    if (!got) {
      if (!kept.plan) throw new Error(t.searchAgain);
      try {
        got = await planner.backup(kept.plan, option, pick.leg, pick.n);
      } catch (err) {
        setFailure(
          err instanceof PrivateRequest
            ? t.offlineCity
            : err instanceof Error
              ? err.message
              : t.failed,
        );
        return;
      }
      // a search made meanwhile has options of its own
      if (held.current !== kept) return;
      kept.built.set(way, got);
      kept.from.set(got, option);
      setFound((o) => o && [...o, got!]);
    }
    draw(got);
  };

  if (picking)
    return (
      <div className="flex items-center gap-2 text-sm">
        <Label text={END[picking].label} icon={END[picking].icon} />
        <span className="flex-1">{t.tapMap}</span>
        <button onClick={() => onPick(null)} className="btn-quiet px-2">
          <Icon name="clear" className="size-4" />
        </button>
      </div>
    );

  if (folded)
    return (
      <button
        onClick={() => onFold(false)}
        title={t.showPanel}
        className="flex w-full items-center gap-2 text-left"
      >
        {shown ? (
          <>
            <span className="font-medium text-slate-100">
              {t.minutes(spanMins(shown.dep, shown.arr))}
            </span>
            <span className="flex min-w-0 flex-1 gap-1 overflow-hidden">
              {shown.legs.map(
                (leg, i) =>
                  leg.route !== undefined &&
                  catalog.routes[leg.route] && (
                    <RouteBadge
                      key={i}
                      route={catalog.routes[leg.route]!}
                      className="px-1.5 text-xs"
                    />
                  ),
              )}
            </span>
          </>
        ) : (
          <span className="flex-1 font-medium">{t.plan}</span>
        )}
        {/* Folded up under the search bar: it opens downwards. Drawn as the
            fold button it was, though the whole strip is the target */}
        <span className="btn-quiet px-2">
          <Icon name="down" className="size-4" />
        </span>
      </button>
    );

  const order = options ? ranked(options, prefer) : [];
  /** Where the plan's `i`-th option is listed, counting from 1 */
  const place = (i: number) => order.indexOf(options![i]!) + 1;

  const field = (which: End, point: Point | null, on: Aboard | null = null) => (
    <Field
      end={which}
      point={point}
      aboard={on}
      name={point && (names.get(key(point)) ?? point.name)}
      catalog={catalog}
      onPick={() => onPick(which)}
      onHere={() => onHere(which)}
      places={places}
      pinned={pinned}
      onPinStop={onPinStop}
      onPlace={(p, name) => {
        if (name) setNames((n) => new Map(n).set(key(p), name));
        onPoint(which, p);
      }}
      onSave={(name, p) => onSavePlace(name, p.lat, p.lon)}
    />
  );

  return (
    <div className="flex h-full flex-col gap-2 overflow-y-auto">
      <div className="flex items-center">
        <span className="flex-1 font-medium">{t.plan}</span>
        <button
          onClick={() => onFold(true)}
          title={t.hidePanel}
          aria-label={t.hidePanel}
          className="btn-quiet px-2"
        >
          <Icon name="up" className="size-4" />
        </button>
      </div>
      {field("from", start, aboard)}
      {field("to", to)}

      {/* A new leave time makes the shown options another time's: drop them,
          as a change of ends does */}
      {!aboard && (
        <Departure
          at={at}
          onAt={(v) => {
            setAt(v);
            heldLeave.hold(v);
            forget();
          }}
        />
      )}

      <div className="relative flex flex-col gap-2">
        <div className="flex gap-2">
          <button
            onClick={() => {
              setOrderOpen(false);
              setFiltersOpen(false);
              void search();
            }}
            disabled={!from || !to || busy || sameEnd}
            className="btn flex-1 disabled:bg-raised/70 disabled:text-slate-400"
          >
            {busy ? t.searching : t.findJourney}
          </button>
          <FiltersButton
            avoid={avoid}
            timetable={timetable}
            open={filtersOpen}
            onToggle={() => {
              setFiltersOpen(!filtersOpen);
              setOrderOpen(false);
            }}
          />
          <OrderButton
            prefer={prefer}
            open={orderOpen}
            onToggle={() => {
              setOrderOpen(!orderOpen);
              setFiltersOpen(false);
            }}
          />
          <button
            onClick={onSwap}
            disabled={aboard !== null}
            title={t.swap}
            aria-label={t.swap}
            className="btn-quiet px-2 disabled:text-slate-600"
          >
            <Icon name="swap" />
          </button>
        </div>
        {orderOpen && (
          <OrderPanel
            prefer={prefer}
            onPrefer={(p) => {
              setPrefer(p);
              holdPrefer(p);
              setOrderOpen(false);
            }}
          />
        )}
        {filtersOpen && (
          <div className="absolute right-0 top-full z-30 mt-2">
          <FiltersPanel
            avoid={avoid}
            timetable={timetable}
            speed={speed}
            onSpeed={(v) => {
              setSpeed(v);
              // The planner's pace is the setting's pace: kept, not per search
              holdSpeed(v);
              // At another pace the shown options are another search's
              forget();
            }}
            onTimetable={(next) => allowTimetable(next)}
            onAvoid={(next) => {
              setAvoid(next);
              holdAvoid(next);
              // Shown options rode what is now left out: ask again
              if (found !== null) void search(next);
            }}
          />
          </div>
        )}
      </div>

      {failed !== null && (
        <p role="alert" className="text-sm text-rose-300">
          {failed}
        </p>
      )}
      {/* Why nothing to ride was found; with the timetable off also the way
          out, as it is never turned on unasked. Nothing is known to be missing
          until the search running answers, so the warning hides meanwhile, and
          keeps its room for the options not to jump. Always there, to be read
          out */}
      <div ref={said} role="status" tabIndex={-1} className="text-sm outline-none empty:-mt-2">
        {options !== null && sameEnd && <p className="text-slate-400">{t.alreadyThere}</p>}
        {bare && (!timetable || (busy && askedByNote)) && (
          <div className={`flex flex-col gap-1 pr-0.5 pb-0.5 text-amber-300 ${busy ? "invisible" : ""}`}>
            <div className="flex items-center gap-2">
              <Icon name="warning" className="size-5 shrink-0" />
              <span>
                {tooFar ? t.offTooFar : t.offNoRide}
                {without}
              </span>
            </div>
            <button
              onClick={() => {
                // The button goes, so focus stays where the answer will be said
                said.current?.focus();
                allowTimetable(true, true);
              }}
              className="btn h-11 self-end"
            >
              {t.useTimetable}
            </button>
          </div>
        )}
        {bare && !busy && timetable && (askedByNote || options.length === 0) && (
          <p className="text-slate-400">{askedByNote ? t.onNoRide + without : t.noJourney}</p>
        )}
      </div>

      {options &&
        order.map((j) => (
          <JourneyOption
            key={keyOf(j)}
            journey={j}
            shown={j === shown}
            onShow={() => show(j === shown ? null : j)}
            onFollow={() => onFollow(j)}
            onWay={(pick) => takeWay(j, pick)}
            prefer={prefer}
            place={place}
            catalog={catalog}
            onStop={onStop}
            onLine={onLine}
          />
        ))}

      {options !== null && (report || reportSaid) && (
        <p className="flex gap-2 text-xs text-slate-400">
          {reportSaid}
          {report && (
            <button
              onClick={() => setAskingNote(true)}
              className="underline decoration-dotted underline-offset-2 hover:text-slate-300"
            >
              {t.report}
            </button>
          )}
        </p>
      )}
      {options !== null && searchMode() === "private" && (
        <p className="text-xs text-slate-400">{t.reportingOff}</p>
      )}
      {askingNote && (
        <Prompt
          text={t.reportNote}
          action={t.send}
          optional
          onAnswer={(note) => void sendReport(note)}
          onCancel={() => setAskingNote(false)}
        />
      )}
    </div>
  );
}

const END: Record<End, { label: string; icon: IconName }> = {
  from: { label: t.from, icon: "origin" },
  to: { label: t.to, icon: "destination" },
};

/** How the options are ordered - and nothing else. What may be ridden (the
 *  timetable, the vehicle types) lives in the filters menu beside it: mixing
 *  the two made the sort button a grab-bag nobody could predict. The panels
 *  are shown in the sheet under the row, not over it: an overlay below the
 *  row is clipped by the sheet's own scrollport, under the map on a phone. */
function OrderButton({
  prefer,
  open,
  onToggle,
}: {
  prefer: Prefer;
  open: boolean;
  onToggle: () => void;
}) {
  return (
    <button
      onClick={onToggle}
      aria-expanded={open}
      aria-label={`${t.preferBy}: ${t.prefer[prefer]}`}
      title={`${t.preferBy}: ${t.prefer[prefer]}`}
      className={`btn-quiet relative flex h-full items-center px-2 ${open ? "text-accent" : ""}`}
    >
      <Icon name="sort" />
      <span className="ml-1 max-w-24 truncate text-xs">{t.prefer[prefer]}</span>
      {/* A dot while ordered other than fastest: the active order must read
          without a hover, not only in the tooltip */}
      {prefer !== "fastest" && (
        <span className="absolute top-1 right-1 size-1.5 rounded-full bg-amber-400" />
      )}
    </button>
  );
}

/** What may be ridden: the timetable (a data source, under the setting's own
 *  name, not a vehicle type) and the vehicle types, with a dot on the button
 *  while anything is left out or the timetable is off. */
function FiltersButton({
  avoid,
  timetable,
  open,
  onToggle,
}: {
  avoid: Mode[];
  timetable: boolean;
  open: boolean;
  onToggle: () => void;
}) {
  // One word for what is left out, so the state reads without opening the
  // panel; the full sentence stays in the tooltip and aria-label
  const word = !timetable
    ? t.noTimetable
    : avoid.length === 0
      ? t.filtersAll
      : avoid.length === 1
        ? t.kinds[avoid[0]!]
        : t.leftOutCount(avoid.length);
  return (
    <button
      onClick={onToggle}
      aria-expanded={open}
      aria-label={`${t.modesHeading}: ${t.useTimetable}: ${timetable ? t.on : t.off}${avoid.length ? `. ${t.leftOut(avoid.map((m) => t.kinds[m]!).join(", "))}` : ""}`}
      title={`${t.useTimetable}: ${timetable ? t.on : t.off}${avoid.length ? `. ${t.leftOut(avoid.map((m) => t.kinds[m]!).join(", "))}` : ""}`}
      className={`btn-quiet relative flex h-full items-center px-2 ${open ? "text-accent" : ""}`}
    >
      <Icon name="tune" />
      <span className="ml-1 max-w-24 truncate text-xs">{word}</span>
      {(avoid.length > 0 || !timetable) && (
        <span className="absolute top-1 right-1 size-1.5 rounded-full bg-amber-400" />
      )}
    </button>
  );
}

function OrderPanel({
  prefer,
  onPrefer,
}: {
  prefer: Prefer;
  onPrefer: (p: Prefer) => void;
}) {
  return (
    <div className="panel ml-auto w-52 p-1 text-sm">
      <p className="px-2 pb-0.5 pt-1.5 text-xs uppercase tracking-wide text-slate-400">
        {t.preferBy}
      </p>
      {PREFERS.map((p) => (
        <button
          key={p}
          onClick={() => onPrefer(p)}
          title={p === "reliable" ? t.backupHint : undefined}
          className={`w-full rounded-md px-2 py-1 text-left hover:bg-raised ${p === prefer ? "text-accent" : ""}`}
        >
          {t.prefer[p]}
        </button>
      ))}
    </div>
  );
}

function FiltersPanel({
  avoid,
  onAvoid,
  timetable,
  onTimetable,
  speed,
  onSpeed,
}: {
  avoid: Mode[];
  onAvoid: (avoid: Mode[]) => void;
  timetable: boolean;
  onTimetable: (on: boolean) => void;
  speed: number;
  onSpeed: (kmh: number) => void;
}) {
  const toggle = (m: Mode) =>
    onAvoid(avoid.includes(m) ? avoid.filter((x) => x !== m) : [...avoid, m]);
  return (
    <div className="panel ml-auto w-52 p-1 text-sm">
      <div className="px-2 py-1">
        <Label text={t.walkSpeed} icon="walk" />
        <div className="mt-1 flex justify-end">
          <Speed kmh={speed} onKmh={onSpeed} />
        </div>
      </div>
      <div className="my-1 border-t border-hair" />
      <button
        role="menuitemcheckbox"
        aria-checked={timetable}
        onClick={() => onTimetable(!timetable)}
        className="flex w-full items-center gap-2 rounded-md px-2 py-1 text-left hover:bg-raised"
      >
        <span className="w-4">{timetable && <Icon name="check" className="size-4" />}</span>
        {t.useTimetable}
      </button>
      <div className="my-1 border-t border-hair" />
      <p className="px-2 pb-0.5 pt-1 text-xs uppercase tracking-wide text-slate-400">
        {t.modesHeading}
      </p>
      {MODES.map((m) => {
        const riding = !avoid.includes(m);
        // The last type left cannot go: there would be nothing to ride
        const last = riding && avoid.length === MODES.length - 1;
        return (
          <button
            key={m}
            role="menuitemcheckbox"
            aria-checked={riding}
            disabled={last}
            onClick={() => toggle(m)}
            className={`flex w-full items-center gap-2 rounded-md px-2 py-1 text-left hover:bg-raised disabled:opacity-50 ${riding ? "" : "text-slate-400"}`}
          >
            <span className="w-4">{riding && <Icon name="check" className="size-4" />}</span>
            {t.kinds[m]}
          </button>
        );
      })}
      <p className="px-2 pb-1 pt-1 text-xs text-slate-400">{t.savedForNextTime}</p>
    </div>
  );
}

/** As far ahead as the server plans */
const AHEAD_S = 30 * 86400;

const MINUTE_MS = 60_000;

/** What `<input type="datetime-local">` wants: local wall clock, no zone */
const onClock = (at: number) => {
  const d = new Date(at * 1000);
  return new Date(d.getTime() - d.getTimezoneOffset() * MINUTE_MS).toISOString().slice(0, 16);
};

/** When to leave: unix seconds, or null for now */
function Departure({ at, onAt }: { at: number | null; onAt: (at: number | null) => void }) {
  /** Unix seconds the picker counts from, renewed as it is opened */
  const [now, setNow] = useState(() => Date.now() / 1000);
  const [editing, setEditing] = useState(false);
  // An empty picker shows the locale's blank pattern (`mm/dd/yyyy, --:--`),
  // so until it is opened it reads "leaving now" instead
  const blank = at === null && !editing;
  return (
    <div className="flex items-center gap-2">
      <Label text={t.leaveAt} icon="clock" className="w-20" />
      <div className="relative min-w-0 flex-1">
        <input
          type="datetime-local"
          aria-label={t.leaveAt}
          value={at === null ? "" : onClock(at)}
          min={onClock(now)}
          max={onClock(now + AHEAD_S)}
          onFocus={() => {
            setNow(Date.now() / 1000);
            setEditing(true);
          }}
          onBlur={() => setEditing(false)}
          onChange={(e) =>
            onAt(e.target.value === "" ? null : Math.round(new Date(e.target.value).getTime() / 1000))
          }
          className={`field py-1.5 ${blank ? "text-transparent" : ""}`}
        />
        {blank && (
          <span className="pointer-events-none absolute inset-y-0 left-3.5 flex items-center text-sm text-slate-300">
            {t.leavingNow}
          </span>
        )}
      </div>
      {at !== null && (
        <button onClick={() => onAt(null)} className="btn-quiet shrink-0 px-2 text-xs">
          {t.leaveNow}
        </button>
      )}
    </div>
  );
}

/** A row's name beside its icon, said in words: an icon alone leaves the
 *  rider guessing which end is the start, or that the stepper is walking pace */
function Label({
  text,
  icon,
  className = "",
}: {
  text: string;
  icon: IconName;
  className?: string;
}) {
  return (
    <span className={`flex shrink-0 items-center gap-1.5 text-slate-400 ${className}`}>
      <Icon name={icon} />
      <span className="text-sm">{text}</span>
    </span>
  );
}

/** One end: a search that, before anything is typed, offers where I am, the
 *  map and the saved places */
function Field({
  end,
  point,
  aboard,
  name,
  catalog,
  onPick,
  onHere,
  places,
  pinned,
  onPinStop,
  onPlace,
  onSave,
}: {
  end: End;
  point: Point | null;
  /** The vehicle it is on board of, in place of a point */
  aboard: Aboard | null;
  /** What it was called when picked by name */
  name: string | null | undefined;
  catalog: Catalog;
  onPick: () => void;
  onHere: () => void;
  places: Place[];
  pinned: number[];
  onPinStop: (stop: number) => void;
  onPlace: (at: Point, name?: string) => void;
  onSave: (name: string, at: Point) => void;
}) {
  const [open, setOpen] = useState(false);
  const [naming, setNaming] = useState(false);
  const known = point && places.find((p) => samePlace(point, p));
  const then = (act: () => void) => () => {
    setOpen(false);
    act();
  };
  const row =
    "flex w-full items-center gap-2 rounded-md px-2 py-1.5 text-left hover:bg-raised";
  return (
    <div className="flex items-center gap-2">
      <Label text={END[end].label} icon={END[end].icon} className="w-20" />
      <div className="relative min-w-0 flex-1">
        {open ? (
          <StopSearch
            catalog={catalog}
            onGo={(i) => {
              const s = catalog.stops[i]!;
              onPlace({ lat: s.lat, lon: s.lon }, s.name);
            }}
            onPlace={(p) => onPlace({ lat: p.lat, lon: p.lon }, p.name)}
            onSave={(n, lat, lon) => onSave(n, { lat, lon })}
            places={places}
            pinned={pinned}
            onPinStop={onPinStop}
            inline={{
              placeholder: t.findStop,
              onDismiss: () => setOpen(false),
              idle: (
                <>
                  <button onClick={then(onHere)} className={row}>
                    <Icon name="locate" className="size-4" />
                    {t.useHere}
                  </button>
                  <button onClick={then(onPick)} className={row}>
                    <Icon name="map" className="size-4" />
                    {t.chooseOnMap}
                  </button>
                  {point && !known && (
                    <button
                      onClick={then(() => setNaming(true))}
                      className={row}
                    >
                      <span className="w-4 text-center">☆</span>
                      {t.savePlace}
                    </button>
                  )}
                  <p className="px-2 pb-0.5 pt-1.5 text-xs uppercase tracking-wide text-slate-400">
                    {t.places}
                  </p>
                  {places.length === 0 && (
                    <p className="px-2 py-1 text-xs text-slate-400">
                      {t.noPlaces}
                    </p>
                  )}
                  {places.map((p) => (
                    <button
                      key={p.name}
                      onClick={then(() => onPlace({ lat: p.lat, lon: p.lon }))}
                      className={row}
                    >
                      <span className="w-4 text-center text-accent">★</span>
                      <span className="truncate">{p.name}</span>
                    </button>
                  ))}
                </>
              ),
            }}
          />
        ) : (
          <button
            onClick={() => setOpen(true)}
            // A field, as the search it opens into and the time below are
            className="field flex min-w-0 items-center gap-2 py-1.5 text-left hover:bg-raised"
          >
            <Icon name="search" className="size-4 shrink-0 text-slate-400" />
            {aboard && catalog.routes[aboard.route ?? -1] && (
              <RouteBadge route={catalog.routes[aboard.route!]!} className="shrink-0 px-1.5 text-xs" />
            )}
            <span className="truncate">
              {aboard
                ? t.aboard
                : (known?.name ??
                  name ??
                  // The row's label already says which end this is: the
                  // field says what tapping it does, not the same word twice
                  (point ? pointLabel(catalog, point) : t.findStop))}
            </span>
          </button>
        )}
      </div>
      <button
        onClick={onHere}
        title={t.useHere}
        aria-label={t.useHere}
        className="btn-quiet shrink-0 px-2"
      >
        <Icon name="locate" className="size-4" />
      </button>
      {naming && point && (
        <Prompt
          text={t.namePlace}
          action={t.save}
          onAnswer={(n) => {
            setNaming(false);
            onSave(n, point);
          }}
          onCancel={() => setNaming(false)}
        />
      )}
    </div>
  );
}
