import { useEffect, useEffectEvent, useId, useRef, useState } from "react";
import { api, ApiError } from "../lib/api";
import { PrivateRequest, searchMode } from "../lib/mode";
import { placeLabel, stopNameAt } from "../lib/catalog";
import { spanMins } from "../lib/eta";
import { heldLeave } from "../lib/heldLeave";
import { t } from "../lib/i18n";
import { leaveAt, leaveName, type Leaving } from "../lib/leave";
import { listedAs, sameRides } from "../lib/legs";
import { samePlace } from "../lib/places";
import {
  heldAvoid,
  heldClose,
  heldTimetable,
  heldPrefer,
  holdAvoid,
  holdPrefer,
  type Mode,
  ranked,
  type Prefer,
} from "../lib/prefer";
import { usePhone } from "../lib/screen";
import { heldHurry, heldSpeed } from "../lib/walking";
import type { WayPick } from "./Backups";
import { Prompt } from "./Confirm";
import { Icon, type IconName } from "./Icon";
import { JourneyOption } from "./JourneyOption";
import { JourneyOptionsButton } from "./JourneyOptions";
import { Leave } from "./Leave";
import { RouteBadge } from "./RouteBadge";
import { StopSearch } from "./StopSearch";
import { NamePlace } from "./NamePlace";
import { useBackCloses } from "../lib/back";
import { ScrollCue } from "./ScrollCue";
import type { Aboard, Catalog, Journey, Place } from "../lib/types";
import type { Plan } from "../lib/types";
import type { Planner } from "../lib/planner";

/** How far ahead a tracked vehicle is predicted (`replay.HORIZON`) */
const TRACKED_MS = 45 * 60_000;
/** How long the panel may be out of sight before options found to leave now
 *  are asked for again: chosen, not derived - a wait read off them is a
 *  minute out by then */
const RENEW_MS = 60_000;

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
  inSight,
  following,
  followingLive,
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
  onFound,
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
  /** The options found for the ends as they are, or null while there are
   *  none: the map frames them all until one is picked */
  onFound: (options: Journey[] | null) => void;
  /** `kmh` is the pace it was planned at and `timetable` whether it may ride
   *  the timetable alone, each when not as the settings say */
  onFollow: (j: Journey, kmh: number | undefined, timetable: boolean | undefined) => void;
  /** Search as soon as both ends are set, which `onAsked` then says is done */
  ask: boolean;
  onAsked: () => void;
  /** Whether its tab is up: it stays mounted under another tab, and an hour
   *  out of sight there makes the leave time now again, as a closed page does */
  inSight: boolean;
  /** The journey followed, if any: what is found is kept as it was chosen
   *  from, and its option is marked */
  following: Journey | null;
  /** `following` with its times made live, as the follow card says them */
  followingLive: Journey | null;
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
  useEffect(() => onFound(options), [options, onFound]);
  const [picked, setPicked] = useState<Journey | null>(null);
  const shown = current ? picked : null;
  const show = (j: Journey | null) => {
    setPicked(j);
    onShow(j);
  };
  // Back folds an option open back into the list, not away from the site
  // Only while the planner is in sight: kept under another tab, a Back there
  // would close what the rider cannot see
  useBackCloses(inSight && shown !== null, () => show(null));
  // and leaves choosing an end on the map, as the bar's cross does
  useBackCloses(inSight && picking !== null, () => onPick(null));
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
  /** The day and time to leave as set; null is now */
  const [leaving, setLeaving] = useState<Leaving>(() => heldLeave.open());
  const leave = (next: Leaving) => {
    setLeaving(next);
    heldLeave.hold(next);
  };
  /** What that comes to: unix seconds, or null for now - which is what the
   *  service assumes - unless it waits for a time to be set */
  const when = leaveAt(leaving, new Date());
  const at = when.kind === "at" ? when.at : null;
  /** The time field holds what is not a time */
  const [badTime, setBadTime] = useState(false);
  /** No search goes while the leave time is not one yet */
  const timeWaits = !(from && "veh" in from) && (badTime || when.kind === "needsTime" || when.kind === "passed");
  /** Find waits for what the foot says: a time mistyped is said at its field */
  const footWaits = timeWaits && !badTime;
  /** The last search left later than any vehicle is tracked */
  const [tooFar, setTooFar] = useState(false);
  /** The last search was asked for by the warning's button */
  const [askedByNote, setAskedByNote] = useState(false);
  /** Where what was found is said in words */
  const said = useRef<HTMLDivElement>(null);
  const [prefer, setPrefer] = useState<Prefer>(heldPrefer);
  /** Whether this journey may ride the timetable alone. As the pace, it starts
   *  as the settings say and never changes them: turned off for one journey, it
   *  went on leaving rides out of every later one */
  const [usualTimetable] = useState(heldTimetable);
  const [timetable, setTimetable] = useState(usualTimetable);
  const [avoid, setAvoid] = useState<Mode[]>(heldAvoid);
  /** km/h. The usual one is set in the settings; a change here is this
   *  journey's, kept under another tab and gone once the planner has been out
   *  of sight as long as the leave time is kept */
  const [usual] = useState(heldSpeed);
  const [speed, setSpeed] = useState(usual);
  /** The ends reopened over the options found for them, which hide meanwhile */
  const [editing, setEditing] = useState(false);
  const phone = usePhone();
  const needsEnds = useId();
  /** What the points picked by name were called, so they keep reading so */
  const [names, setNames] = useState(() => new Map<string, string>());
  /** Options found for other ends or settings are not these ones: an answer
   *  for them is dropped, and with it any search still running, so nothing
   *  may stay "searching" for a search that can no longer land */
  const forget = () => {
    askSeq.current++;
    setBusy(false);
    setAskedByNote(false);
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
  /** Set by a swap while options stood: the reversed journey is searched at
   *  once, not left for Find */
  const swapped = useRef(false);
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

  /** By the settings held, or by those of `changed` just now;
   *  `byNote` when the warning's button asked. `reopen` is the option open
   *  before: an option riding the same in the answer opens in its place */
  const search = async (
    changed: { avoid?: Mode[]; timetable?: boolean; speed?: number } = {},
    byNote = false,
    reopen: Journey | null = null,
  ) => {
    if (!from || !to) return;
    if (sameEnd) {
      setSearched({ from, to });
      setFound([]);
      return;
    }
    const mine = ++askSeq.current;
    setSearched({ from, to });
    // Set before it passed, it is no time to leave at any more
    const now = leaveAt(leaving, new Date(Date.now()));
    const at = now.kind === "at" ? now.at : null;
    if (leaving?.time != null && at === null) leave(null);
    setTooFar(!aboard && at !== null && at * 1000 - Date.now() > TRACKED_MS);
    // Once the timetable was turned on for nothing to ride, a search again
    // with it on still says so: a second Find left a bare "Walk all the way"
    setAskedByNote((was) => byNote || (was && (changed.timetable ?? timetable)));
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
        aboard ? null : at,
        changed.speed ?? speed,
        heldHurry(),
        changed.avoid ?? avoid,
        heldClose(),
        changed.timetable ?? timetable,
      );
      if (mine !== askSeq.current) return;
      setFound(got.options);
      setReportable(got.report ?? null);
      held.current = fresh(got);
      const same = reopen && got.options.find((o) => sameRides(o, reopen));
      if (same) show(same);
    } catch (err) {
      if (mine !== askSeq.current) return;
      setFailure(
        err instanceof PrivateRequest
          ? t.offlineCity
          : err instanceof ApiError && err.preparing
            ? t.plannerPreparing
            : err instanceof TypeError
              ? t.couldNotSearch
              : err instanceof Error
                ? err.message
                : t.failed,
      );
      setFound(null);
    } finally {
      if (mine === askSeq.current) setBusy(false);
    }
  };

  // Long out of sight, the leave time is now again, and what was found, for it
  // or for a now long gone, goes with it
  /** Long out of sight: the leave time is now again, and this journey's own
   *  pace and timetable choice go back to the usual ones in Settings */
  const away = () => {
    leave(null);
    setSpeed(usual);
    setTimetable(usualTimetable);
    forget();
  };
  /** In sight again: long away, it starts over; a minute away, options found
   *  to leave now are found again, as their waits no longer hold - unless one
   *  is followed, which a new list would lose among others */
  const back = () => {
    const gone = heldLeave.gone();
    if (heldLeave.back()) away();
    else if (!following && when.kind === "now" && found !== null && gone >= RENEW_MS) void search({}, false, shown);
  };
  const looked = useEffectEvent(() => {
    // Under another tab it is out of sight already, counted from then
    if (!inSight) return;
    if (document.hidden) heldLeave.left();
    else back();
  });
  const seen = useEffectEvent((shown: boolean) => {
    if (!shown) heldLeave.left();
    else back();
  });
  // The tab coming and going is the outside event: the held leave time, kept
  // outside React, says whether it was gone long enough to reset
  // eslint-disable-next-line react-hooks/set-state-in-effect
  useEffect(() => seen(inSight), [inSight]);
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
    setEditing(false);
    void search();
  });
  useEffect(() => {
    // A search is what the parent asked for, and the panel may only now have
    // mounted to hear it, so it cannot be started from the parent's handler
    // eslint-disable-next-line react-hooks/set-state-in-effect
    if (ask && from && to) searchAsked();
  }, [ask, from, to]);

  const swappedSearch = useEffectEvent(() => {
    if (!swapped.current) return;
    swapped.current = false;
    setEditing(false);
    void search();
  });
  // After the effect by `forget`, which dropped the options for the old ends
  useEffect(() => swappedSearch(), [from, to]);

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
            : err instanceof TypeError
              ? t.couldNotSearch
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
        <button
          onClick={() => onPick(null)}
          aria-label={t.cancel}
          title={t.cancel}
          className="btn-quiet px-2"
        >
          <Icon name="clear" className="size-4" />
        </button>
      </div>
    );

  /** What `point` is called: as it was saved or picked, else by its stop */
  const endName = (point: Point | null) =>
    point === null
      ? t.findStop
      : (places.find((p) => samePlace(point, p))?.name ??
        names.get(key(point)) ??
        point.name ??
        placeLabel(catalog, point));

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
          <span className="min-w-0 flex-1 truncate font-medium">
            {from && to ? `${"veh" in from ? t.aboard : endName(from)} → ${endName(to)}` : t.plan}
          </span>
        )}
        {/* It opens away from the edge it stands on: up on a phone, where the
            panel is at the foot of the page. The whole strip is the target */}
        <span className="btn-quiet px-2">
          <Icon name={phone ? "up" : "down"} className="size-4" />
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
      name={endName(point)}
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

  const reporting = (
    <>
      {options !== null && (report || reportSaid) && (
        <div className="flex flex-col items-start gap-1 text-xs text-slate-400">
          {reportSaid && <p>{reportSaid}</p>}
          {/* A button that says what it sends and to whom, as the app's */}
          {report && (
            <button
              onClick={() => setAskingNote(true)}
              className="btn-quiet flex min-h-11 items-center gap-2 px-3 py-2 text-left text-sm"
            >
              <Icon name="flag" className="size-4 shrink-0" />
              {t.report}
            </button>
          )}
        </div>
      )}
      {options !== null && searchMode() === "private" && (
        <p className="text-xs text-slate-400">{t.reportingOff}</p>
      )}
    </>
  );

  /** Once there is something to ride, the ends fold into a line, which leaves
   *  the options the height */
  const listed = options !== null && options.length > 0 && !editing;
  const again = (changed: Parameters<typeof search>[0]) => {
    // Shown options rest on what was just changed: ask again, superseding a
    // search still in flight
    if (found !== null || busy) void search(changed);
  };
  const fold = (
    <button
      onClick={() => onFold(true)}
      title={t.hidePanel}
      aria-label={t.hidePanel}
      className="btn-quiet grid size-11 shrink-0 place-items-center p-0"
    >
      <Icon name={phone ? "down" : "up"} className="size-4" />
    </button>
  );

  return (
    <div className="flex min-h-0 flex-col gap-2">
      {listed ? (
        <div className="flex items-center gap-1">
          <button
            onClick={() => setEditing(true)}
            title={t.editEnds}
            className="flex h-11 min-w-0 flex-1 items-center gap-1.5 rounded-control px-1 text-left text-sm text-slate-200 hover:bg-white/5"
          >
            {aboard && catalog.routes[aboard.route ?? -1] && (
              <RouteBadge route={catalog.routes[aboard.route!]!} className="shrink-0 px-1.5 text-xs" />
            )}
            <span className="min-w-0">
              <span className="flex items-center gap-1.5">
                <span className="min-w-0 truncate">{aboard ? t.aboard : endName(start)}</span>
                {/* An arrow, as the app writes it: a chevron read as a breadcrumb */}
                <span className="shrink-0 text-slate-400">→</span>
                <span className="min-w-0 truncate">{endName(to)}</span>
              </span>
              {/* A time set earlier must not pass for now: a journey two days
                  off read as today's */}
              {!aboard && at !== null && (
                <span className="flex items-center gap-1 text-xs text-slate-400">
                  <Icon name="clock" className="size-3.5 shrink-0" />
                  <span className="truncate tabular-nums">{leaveName(at, new Date())}</span>
                </span>
              )}
            </span>
            <Icon name="edit" className="ml-auto size-4 shrink-0 text-slate-400" />
          </button>
          {fold}
        </div>
      ) : (
        <>
          <div className="flex items-center gap-1">
            <div className="flex min-w-0 flex-1 flex-col gap-2">
              {field("from", start, aboard)}
              {field("to", to)}
            </div>
            <div className="flex shrink-0 flex-col gap-2">
              {editing && options !== null && options.length > 0 ? (
                <button
                  onClick={() => setEditing(false)}
                  title={t.done}
                  aria-label={t.done}
                  className="btn-quiet grid size-11 place-items-center p-0"
                >
                  <Icon name="check" className="size-4" />
                </button>
              ) : (
                fold
              )}
              <button
                onClick={() => {
                  swapped.current = options !== null;
                  onSwap();
                }}
                disabled={aboard !== null}
                title={t.swap}
                aria-label={t.swap}
                className="btn-quiet grid size-11 place-items-center p-0 disabled:text-slate-600"
              >
                <Icon name="swap" />
              </button>
            </div>
          </div>
          {/* A new leave time makes the shown options another time's: drop
              them, as a change of ends does */}
          {!aboard && (
            <Leave
              label={<Label text={t.leaveAt} icon="clock" className="w-20" />}
              why={needsEnds}
              onBad={setBadTime}
              leaving={leaving}
              onLeaving={(v) => {
                leave(v);
                forget();
              }}
            />
          )}
        </>
      )}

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
        {bare && !editing && (!timetable || (busy && askedByNote)) && (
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
                setTimetable(true);
                void search({ timetable: true }, true);
              }}
              className="btn h-11 self-end"
            >
              {t.useTimetable}
            </button>
          </div>
        )}
        {/* Only a walk is said above it, so the walk does not read as the
            plan for a ride that was missed */}
        {bare && !editing && !busy && timetable && (
          <p className="text-slate-400">
            {askedByNote ? t.onNoRide + without : options.length === 0 ? t.noJourney : t.noRideNow + without}
          </p>
        )}
      </div>

      {listed && (
        // Searching again, the times found before no longer hold: they keep
        // their room, so nothing moves, but are not shown
        <div
          aria-busy={busy}
          className={`flex min-h-0 flex-col gap-2 overflow-y-auto overscroll-contain rounded-control p-0.5 *:shrink-0 ${busy ? "invisible" : ""}`}
        >
          {order.map((j) => {
            const { journey, followed } = listedAs(j, following, followingLive);
            return (
            <JourneyOption
              key={keyOf(j)}
              journey={journey}
              followed={followed}
              shown={j === shown}
              onShow={() => show(j === shown ? null : j)}
              onFollow={() => onFollow(j, speed === usual ? undefined : speed, timetable === usualTimetable ? undefined : timetable)}
              onWay={(pick) => takeWay(j, pick)}
              destination={endName(to)}
              prefer={prefer}
              place={place}
              catalog={catalog}
              onStop={onStop}
              onLine={onLine}
            />
            );
          })}
          {reporting}
          <ScrollCue />
        </div>
      )}
      {/* A long list puts the ends' Edit, at its head, out of a thumb's
          reach: the foot has it too, under the list rather than at its end,
          so an option open never scrolls it out of sight */}
      {listed && phone && (order.length > 2 || shown !== null) && (
        <button
          onClick={() => setEditing(true)}
          className="btn-quiet flex h-11 shrink-0 items-center gap-1.5 self-start text-slate-100"
        >
          <Icon name="edit" className="size-4" />
          {t.editEnds}
        </button>
      )}
      {!listed && !editing && reporting}

      {/* The options over Find, a row of their own: beside it, the order's
          name and the tags of what is changed were cut */}
      <JourneyOptionsButton
        prefer={prefer}
        onPrefer={(p) => {
          setPrefer(p);
          holdPrefer(p);
        }}
        avoid={avoid}
        onAvoid={(next) => {
          setAvoid(next);
          holdAvoid(next);
          again({ avoid: next });
        }}
        timetable={timetable}
        onTimetable={(next) => {
          setTimetable(next);
          again({ timetable: next });
        }}
        speed={speed}
        usual={usual}
        onSpeed={(kmh) => {
          setSpeed(kmh);
          again({ speed: kmh });
        }}
      />
      <button
        onClick={() => {
          setEditing(false);
          void search();
        }}
        disabled={!from || !to || busy || sameEnd || timeWaits}
        // The label stays its name; the note under it says why it is off
        aria-describedby={!from || !to || sameEnd || timeWaits ? needsEnds : undefined}
        // Once options stand it is the quiet act: the raised fill, its text
        // white and its glyph, apart from a disabled grey
        className={`${options ? "btn-quiet flex items-center justify-center gap-1.5 text-slate-100" : "btn"} h-11 w-full min-w-0 shrink-0 whitespace-nowrap disabled:bg-raised/70 disabled:text-slate-400`}
      >
        {options && <Icon name="search" className="size-4 shrink-0" />}
        {busy ? t.searching : t.findJourney}
      </button>
      {/* Disabled, Find keeps its name and this says what enables it */}
      {/* Its row is kept until options stand, so setting the second end
          moves nothing under a tap */}
      {(!from || !to || !options || sameEnd || timeWaits) && (
        <p
          id={needsEnds}
          aria-hidden={!!from && !!to && !sameEnd && !footWaits}
          className={`text-xs ${
            aboard ? "text-slate-400" : when.kind === "passed" ? "text-amber-300" : "text-slate-400"
          } ${
            from && to && !sameEnd && !footWaits ? "invisible" : ""
          }`}
        >
          {/* What is wrong with the time first, as it is just set; a time
              mistyped is said under its field */}
          {when.kind === "passed" && !aboard
              ? t.pastTimeFirst
              : !from || !to
                ? t.setBothEnds
                : sameEnd
                  ? t.sameEnds
                  : when.kind === "needsTime"
                  ? t.setTimeFirst
                  : t.setBothEnds}
        </p>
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
      {/* Kept whole: "Вирушити" squeezed the icon out */}
      <Icon name={icon} className="size-5 shrink-0" />
      <span className="text-sm whitespace-nowrap">{text}</span>
    </span>
  );
}

/** One end: a search that, before anything is typed, offers where I am and
 *  the map next to the field, then the saved places and recent picks the
 *  search offers everywhere */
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
  /** What the point is called, or what tapping an empty field does */
  name: string;
  catalog: Catalog;
  onPick: () => void;
  onHere: () => void;
  places: Place[];
  pinned: number[];
  onPinStop: (stop: number) => void;
  onPlace: (at: Point, name?: string) => void;
  onSave: (name: string, at: Point) => void;
}) {
  const phone = usePhone();
  const [open, setOpen] = useState(false);
  const [naming, setNaming] = useState(false);
  const known = point && places.find((p) => samePlace(point, p));
  const then = (act: () => void) => () => {
    setOpen(false);
    act();
  };
  const self = useRef<HTMLDivElement>(null);
  const row =
    "flex w-full items-center gap-2 rounded-control px-2.5 py-1.5 text-left text-slate-300 hover:bg-raised";
  return (
    <div ref={self} className="flex items-center gap-1">
      <Label text={END[end].label} icon={END[end].icon} className="w-20" />
      <div className="relative min-w-0 flex-1">
        {open && (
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
              // A filled end says what it holds while it is changed
              placeholder: point || aboard ? (aboard ? t.aboard : name) : t.findStop,
              onDismiss: () => setOpen(false),
              onMap: onPick,
              end: END[end],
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
                      <Icon name="star" className="size-4" />
                      {t.savePlace}
                    </button>
                  )}
                </>
              ),
            }}
          />
        )}
        {/* On a phone the search covers the screen, and the focus returns here */}
        {(!open || phone) && (
          <button
            onClick={() => setOpen(true)}
            // Named with its end: two buttons both read "Stop or place"
            aria-label={`${END[end].label}: ${aboard ? t.aboard : name}`}
            // A field, as the search it opens into and the time below are
            className="field flex min-w-0 items-center gap-2 py-1.5 text-left hover:bg-raised"
          >
            {/* The glyph the app's field has: tapping it searches */}
            <Icon name="search" className="size-4 shrink-0 text-slate-400" />
            {aboard && catalog.routes[aboard.route ?? -1] && (
              <RouteBadge route={catalog.routes[aboard.route!]!} className="shrink-0 px-1.5 text-xs" />
            )}
            {aboard ? (
              <span className="truncate">{t.aboard}</span>
            ) : point ? (
              <Named name={name} />
            ) : (
              // Nothing set yet: what to do, muted as the time's "Now" is,
              // not white as a value set
              <span className="truncate text-slate-400">{name}</span>
            )}
          </button>
        )}
      </div>
      <button
        onClick={onHere}
        title={t.useHere}
        aria-label={t.useHere}
        className="btn-quiet grid size-11 shrink-0 place-items-center p-0"
      >
        <Icon name="locate" className="size-4" />
      </button>
      {naming && point && (
        <NamePlace
          anchor={self}
          // What it was picked as, else the stop it stands at
          was={point.name ?? stopNameAt(catalog, point)}
          onSave={(n) => {
            setNaming(false);
            onSave(n, point);
          }}
          onClose={() => setNaming(false)}
        />
      )}
    </div>
  );
}

/** An end's name, wrapped onto a second line rather than cut ("My locati…"),
 *  its clock time kept whole on one line: the time tells a fix's age */
function Named({ name }: { name: string }) {
  const [, head, time] = /^(.*\S)\s+(\d{2}:\d{2})$/.exec(name) ?? [];
  if (head === undefined || time === undefined) return <span className="min-w-0 [overflow-wrap:anywhere]">{name}</span>;
  return (
    <span className="min-w-0 [overflow-wrap:anywhere]">
      {head} <span className="whitespace-nowrap tabular-nums">{time}</span>
    </span>
  );
}
