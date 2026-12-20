import { useState } from "react";
import { canKeepAwake, heldAwake, holdAwake, useAwake } from "../lib/awake";
import { stopName } from "../lib/catalog";
import { clock, countdown, nowS } from "../lib/eta";
import type { Catch, Progress } from "../lib/follow";
import { t } from "../lib/i18n";
import { arrivalOf, current, leavingAt, liveRows, walkRest, type Row } from "../lib/legs";
import type { Live } from "../lib/live";
import type { Catalog, Journey } from "../lib/types";
import { HurryPill } from "./HurryPill";
import { Icon } from "./Icon";
import { RouteBadge } from "./RouteBadge";

/** What to do now on a journey being followed; a tap on it lists every step */
export function FollowCard({
  catalog,
  journey,
  live,
  progress,
  caught,
  updatedAt,
  onSearch,
  onRebuild,
  onEnd,
}: {
  catalog: Catalog;
  journey: Journey;
  live: Live;
  progress: Progress | "denied" | null;
  /** Whether the next ride to board is still caught */
  caught: Catch;
  /** When the route was last searched again and changed, Unix ms */
  updatedAt: number | null;
  /** Plans the rest of the way again; the journey is followed until another is */
  onSearch: () => void;
  /** Off the walked line, the way to the next stop is searched again from
   *  here; asked for by a tap, as every search is */
  onRebuild: () => void;
  onEnd: () => void;
}) {
  const done = progress !== null && progress !== "denied" && progress.stage.kind === "arrived";
  const [awake, setAwake] = useState(heldAwake);
  const [steps, setSteps] = useState(false);
  const [confirmEnd, setConfirmEnd] = useState(false);
  /** The route update already seen: the notice stays until tapped away, so
   *  the bus changing under the rider is not missed in fifteen seconds */
  const [seenUpdate, setSeenUpdate] = useState<number | null>(null);
  useAwake(awake && !done);
  return (
    <div className="panel pointer-events-auto p-3">
      {/* The buttons move under the step once it would be left too narrow to read */}
      <div className="flex flex-col gap-2">
        {/* A div, as a button may not hold the paragraphs of the step */}
        <div
          role="button"
          tabIndex={0}
          onClick={() => setSteps(!steps)}
          onKeyDown={(e) => {
            if (e.key !== "Enter" && e.key !== " ") return;
            e.preventDefault();
            setSteps(!steps);
          }}
          aria-expanded={steps}
          aria-label={steps ? t.hideSteps : t.showSteps}
          title={steps ? t.hideSteps : t.showSteps}
          className="flex w-full cursor-pointer items-start gap-1 text-sm"
        >
          <div className="min-w-0 flex-1">
            {progress === null ? (
              <p className="text-slate-400">{t.locating}</p>
            ) : progress === "denied" ? (
              <p className="text-rose-300">{t.noFix.refused}</p>
            ) : (
              <Step catalog={catalog} journey={journey} progress={progress} />
            )}
          </div>
          <Icon name={steps ? "up" : "down"} className="size-4 shrink-0 text-slate-400" />
        </div>
        <div className="flex items-center gap-2">
          <div className="min-w-0 flex-1">
            {progress !== null && progress !== "denied" && (
              <DetailLine journey={journey} live={live} progress={progress} />
            )}
          </div>
          {canKeepAwake() && !done && (
            // A switch with its track, so it reads as a setting rather than a status
            <button
              role="switch"
              onClick={() => {
                holdAwake(!awake);
                setAwake(!awake);
              }}
              aria-checked={awake}
              title={t.keepAwakeHint}
              className="btn-quiet flex items-center gap-2"
            >
              <span
                className={`flex h-4 w-7 shrink-0 items-center rounded-full p-0.5 transition-colors ${
                  awake ? "justify-end bg-accent" : "justify-start bg-slate-600"
                }`}
              >
                <span className="size-3 rounded-full bg-white" />
              </span>
              {t.keepAwake}
            </button>
          )}
          {(done || !confirmEnd) && (
            <button
              onClick={done ? onEnd : () => setConfirmEnd(true)}
              className={done ? "btn" : "btn-quiet"}
            >
              {done ? t.ok : t.endFollow}
            </button>
          )}
        </div>
      </div>
      {canKeepAwake() && !done && (
        <p className="mt-1 text-xs text-slate-400">{t.keepAwakeHint}</p>
      )}
      {confirmEnd && !done && (
        <div className="mt-2 flex items-center gap-2">
          <p className="flex-1 text-sm text-slate-300">{t.endFollowing}</p>
          <button onClick={() => setConfirmEnd(false)} className="btn-quiet">
            {t.cancel}
          </button>
          <button onClick={onEnd} className="btn">
            {t.endFollow}
          </button>
        </div>
      )}
      {!done && progress !== null && progress !== "denied" && (progress.astray || progress.passed) && (
        <button onClick={onRebuild} className="btn-quiet mt-1">
          {t.showJourneys}
        </button>
      )}
      {!done && updatedAt !== null && updatedAt !== seenUpdate && (
        <button
          onClick={() => setSeenUpdate(updatedAt)}
          className="mt-1 block text-left text-xs text-emerald-300"
        >
          {t.journeyUpdated}
        </button>
      )}
      {caught.kind !== "ok" && !done && (
        <CatchLine catalog={catalog} journey={journey} caught={caught} onSearch={onSearch} />
      )}
      {steps && (
        <Steps
          catalog={catalog}
          journey={journey}
          live={live}
          progress={progress !== null && progress !== "denied" ? progress : null}
        />
      )}
    </div>
  );
}

/** The next ride to board caught only by hurrying, or missed. Hurrying is
 *  urged only on foot; on a ride it is a warning, with another way offered */
function CatchLine({
  catalog,
  journey,
  caught,
  onSearch,
}: {
  catalog: Catalog;
  journey: Journey;
  caught: Exclude<Catch, { kind: "ok" }>;
  onSearch: () => void;
}) {
  const [why, setWhy] = useState(false);
  const leg = journey.legs[caught.leg]!;
  const route = leg.route === undefined ? "" : (catalog.routes[leg.route]?.short ?? "");
  const stop = stopName(catalog, leg.a);
  const missed = caught.kind === "missed";
  const said = missed
    ? `${t.noLonger}: ${t.missedRide(route, stop)}`
    : caught.riding
      ? t.hurryAhead(route, stop)
      : t.hurryNow(route, countdown(caught.dep));
  return (
    <div className="mt-2 border-t border-raised pt-2">
      <div className="flex items-center gap-2">
        {caught.kmh !== null && (
          <HurryPill hint={t.paceHint} onWhy={() => setWhy(!why)}>
            {t.kmh(caught.kmh)}
          </HurryPill>
        )}
        <p className={`min-w-0 flex-1 text-xs ${missed ? "text-rose-300" : "text-amber-300"}`}>
          {said}
        </p>
        {(missed || caught.riding) && (
          <button onClick={onSearch} className="btn shrink-0">
            {missed ? t.planAgain : t.findAnother}
          </button>
        )}
      </div>
      {why && caught.kmh !== null && <p className="mt-1 text-xs text-slate-400">{t.paceHint}</p>}
    </div>
  );
}

/** Every walk, wait and ride of the journey with when it starts and ends, the
 *  one under way marked */
function Steps({
  catalog,
  journey,
  live,
  progress,
}: {
  catalog: Catalog;
  journey: Journey;
  live: Live;
  /** Where the journey is, or null while that is not known */
  progress: Progress | null;
}) {
  const stage = progress?.stage ?? null;
  // Every time still to come is worked out from the predictions and how far
  // along the device is, so a step never claims to end at a time gone by
  const list = liveRows(journey, {
    now: nowS(),
    stage,
    left: progress?.left ?? 0,
    arrivals: live.arrivals,
  });
  const now = stage === null ? -1 : current(list, stage);
  const today = new Date(nowS() * 1000).toDateString();
  return (
    <ol className="mt-2 max-h-64 space-y-0.5 overflow-y-auto border-t border-raised pt-2">
      {list.map((row, i) => (
        <li
          key={i}
          aria-current={i === now ? "step" : undefined}
          className={`flex items-center gap-2 rounded-md px-1 py-0.5 text-sm ${
            i === now ? "bg-raised text-slate-100" : i < now ? "text-slate-400" : "text-slate-300"
          }`}
        >
          <span className="w-36 shrink-0 text-xs tabular-nums text-slate-400">
            {stamp(row.dep, today)} - {stamp(row.arr, today)}
          </span>
          <StepRow catalog={catalog} row={row} />
        </li>
      ))}
    </ol>
  );
}

function StepRow({ catalog, row }: { catalog: Catalog; row: Row }) {
  const name = (i: number) => stopName(catalog, i);
  if (row.kind === "ride") {
    const route = row.route === undefined ? undefined : catalog.routes[row.route];
    return (
      <>
        {route && <RouteBadge route={route} className="shrink-0 px-1.5 text-xs" />}
        <span className="min-w-0 truncate">
          {name(row.a)} → {name(row.b)}
        </span>
      </>
    );
  }
  const [icon, text] =
    row.kind === "wait"
      ? (["clock", t.waitAt(name(row.at))] as const)
      : (["walk", row.to < 0 ? t.walkHome : row.change ? t.changeAt(name(row.to)) : t.walkTo(name(row.to))] as const);
  return (
    <>
      <Icon name={icon} className="size-4 shrink-0 text-slate-400" />
      <span className="min-w-0 truncate">{text}</span>
    </>
  );
}

function Step({
  catalog,
  journey,
  progress,
}: {
  catalog: Catalog;
  journey: Journey;
  progress: Progress;
}) {
  const { stage } = progress;
  if (stage.kind === "arrived") return <p className="font-medium text-slate-100">{t.arrived}</p>;
  const leg = journey.legs[stage.leg]!;
  const route = leg.route === undefined ? undefined : catalog.routes[leg.route];
  const name = (i: number) => stopName(catalog, i);
  let head: string;
  let stop: string;
  if (stage.kind === "walk") {
    stop = leg.b < 0 ? "" : name(leg.b);
    head = leg.b < 0 ? t.walkHome : t.walkTo(stop);
  } else if (stage.kind === "wait") {
    stop = name(leg.a);
    head = t.waitAt(stop);
  } else {
    stop = name(leg.b);
    head = progress.soon ? t.offSoon(stop) : t.offAt(stop);
  }
  return (
    <>
      <p className="flex items-baseline gap-2">
        {stage.kind !== "walk" && route && (
          <RouteBadge route={route} className="shrink-0 px-1.5 text-xs" />
        )}
        <span className="line-clamp-2 min-w-0 font-medium break-words text-slate-100">
          {stop && head.endsWith(stop) ? (
            <>
              {head.slice(0, head.length - stop.length)}
              <span className="whitespace-nowrap">{stop}</span>
            </>
          ) : (
            head
          )}
        </span>
      </p>
    </>
  );
}

/** The step's second line: when it ends, or how far is left - it shares
 *  its row with the card's controls, so the title above never truncates */
function DetailLine({
  journey,
  live,
  progress,
}: {
  journey: Journey;
  live: Live;
  progress: Progress;
}) {
  const { stage } = progress;
  if (stage.kind === "arrived") return null;
  const leg = journey.legs[stage.leg]!;
  let line: string;
  if (stage.kind === "walk") {
    // When the metres left get there, at the pace the walk was planned at
    line = `${t.toGo(distance(progress.left))} · ${clock(nowS() + walkRest(leg, progress.left))}`;
  } else if (stage.kind === "wait") {
    // The planned vehicle on its current trip, or the route's next one
    const when = leavingAt(live.arrivals[String(leg.a)] ?? [], leg.route, leg.veh ?? null, nowS());
    line = when ? t.dueIn(countdown(when.t)) : "";
  } else {
    // Only the vehicle ridden says when it gets there; another of its route
    // could be the one ahead
    const when =
      stage.veh === null
        ? undefined
        : arrivalOf(live.arrivals[String(leg.b)] ?? [], stage.veh, leg.dep);
    line = `${t.toGo(distance(progress.left))}${when ? ` · ${countdown(when.t)}` : ""}`;
  }
  return (
    <>
      <p className="text-xs text-slate-400">{line}</p>
      {progress.passed && <p className="mt-1 text-xs text-rose-300">{t.passedStop}</p>}
      {!progress.passed && progress.astray && (
        <p className="mt-1 text-xs text-amber-300">{t.offTheWay}</p>
      )}
    </>
  );
}

/** A step's time as the clock shows it, with the day when it is not today's:
 *  a journey planned for tomorrow read at today's times runs backwards */
function stamp(tsec: number, today: string): string {
  const at = new Date(tsec * 1000);
  const time = clock(tsec);
  return at.toDateString() === today
    ? time
    : `${at.toLocaleDateString([], { month: "numeric", day: "numeric" })} ${time}`;
}

const M_PER_KM = 1000;
/** Short distances are said to this many metres */
const STEP_M = 10;

function distance(m: number): string {
  return m < M_PER_KM ? t.metres(Math.round(m / STEP_M) * STEP_M) : t.km(m / M_PER_KM);
}

