import { Fragment, useRef, useState, type ReactNode, type RefObject } from "react";
import { stopName } from "../lib/catalog";
import { clock, mins, spanMins } from "../lib/eta";
import { followable, plannedKmh } from "../lib/follow";
import { partMinutes, WAIT_MIN_S, waitBefore, type Part } from "../lib/legs";
import { t } from "../lib/i18n";
import type { Prefer } from "../lib/prefer";
import { colour } from "../lib/sprites";
import type { Catalog, Confidence, Journey, Leg } from "../lib/types";
import { Backups, type WayPick } from "./Backups";
import { HURRY_PILL, HurryPill } from "./HurryPill";
import { Icon, type IconName } from "./Icon";
import { RouteBadge } from "./RouteBadge";
import { Why } from "./Why";

/** What a ride not on a tracked vehicle rests on, how loudly to say so, and why
 *  it matters */
const RESTS: Record<
  Exclude<Confidence, "live">,
  { word: string; tone: string; dot: string; why: string }
> = {
  schedule: { word: t.schedulePart, tone: "text-amber-400", dot: "bg-amber-400", why: t.scheduleWhy },
  terminus: { word: t.terminusPart, tone: "text-amber-400", dot: "bg-amber-400", why: t.terminusWhy },
  quiet: { word: t.quietPart, tone: "text-red-400", dot: "bg-red-400", why: t.quietWhy },
};

/** What a ride rests on, or null for a walk or a ride on a tracked vehicle */
function rests(leg: Leg) {
  if (leg.kind !== "ride") return null;
  // An older service says only whether a vehicle was seen
  const confidence = leg.confidence ?? (leg.live ? "live" : "schedule");
  return confidence === "live" ? null : RESTS[confidence];
}

/** The shown minutes of one part of `leg`, falling back to its own
 *  rounding when the part is not listed (a wait too short to show) */
function partAt(parts: Part[], leg: number, kind: Part["kind"]): number | undefined {
  return parts.find((p) => p.leg === leg && p.kind === kind)?.minutes;
}

/** A note, in the note's own colour: a fill at 15% and an outline at 50%, as
 *  the hurry pill and the app's notes are drawn */
const NOTE_PILL = "whitespace-nowrap rounded-full bg-current/15 px-2 py-0.5 text-xs font-medium ring-1 ring-current/50";

/** A button's focus ring, the same on every target of the card */
const FOCUS = "outline-none focus-visible:ring-2 focus-visible:ring-accent/70";

/** One way the planner found. Unpicked, the card is one button that picks it
 *  and says in words what is worth knowing. Picked, that button folds it again,
 *  and below it the legs open: a stop is a row with a chevron, a line a ringed
 *  badge with a map, and every note is said in full */
export function JourneyOption({
  journey,
  followed = false,
  shown,
  onShow,
  onFollow,
  onWay,
  prefer,
  place,
  catalog,
  onStop,
  onLine,
  destination,
}: {
  journey: Journey;
  /** What the journey's end is called, which its last walk names */
  destination?: string;
  /** The journey followed now: marked so, and not offered to follow again */
  followed?: boolean;
  /** Drawn on the map and opened */
  shown: boolean;
  onShow: () => void;
  onFollow: () => void;
  onWay: (pick: WayPick) => Promise<void>;
  prefer: Prefer;
  place: (option: number) => number;
  catalog: Catalog;
  onStop: (i: number) => void;
  onLine: (i: number) => void;
}) {
  const [backups, setBackups] = useState(false);
  const backupsAt = useRef<HTMLButtonElement>(null);
  return (
    <div className={`inset-panel overflow-hidden ${shown ? "ring-2 ring-accent" : ""}`}>
      <button
        onClick={onShow}
        aria-expanded={shown}
        className={`flex min-h-11 w-full flex-col justify-center p-2 text-left hover:bg-white/5 ${FOCUS}`}
      >
        <Summary journey={journey} catalog={catalog} shown={shown} followed={followed} />
      </button>
      {shown && (
        <Opened
          journey={journey}
          catalog={catalog}
          onStop={onStop}
          onLine={onLine}
          onBackups={() => setBackups(true)}
          backupsAt={backupsAt}
          onFollow={onFollow}
          followed={followed}
          destination={destination}
        />
      )}
      {backups && (
        <Backups
          journey={journey}
          prefer={prefer}
          place={place}
          catalog={catalog}
          onWay={onWay}
          anchor={backupsAt}
          onClose={() => setBackups(false)}
        />
      )}
    </div>
  );
}

function Summary({
  journey,
  catalog,
  shown,
  followed,
}: {
  journey: Journey;
  catalog: Catalog;
  shown: boolean;
  followed: boolean;
}) {
  const changes = Math.max(0, journey.rides - 1);
  return (
    <>
      <span className="flex w-full items-baseline gap-2">
        <span className="shrink-0 font-medium whitespace-nowrap text-slate-100">
          {t.minutes(spanMins(journey.dep, journey.arr))}
        </span>
        <span className="shrink-0 text-xs whitespace-nowrap text-slate-400 tabular-nums">
          {clock(journey.dep)} - {clock(journey.arr)}
        </span>
        <span className="ml-auto truncate text-xs text-slate-400">
          {journey.rides === 0 ? t.wholeWalk : changes === 0 ? "" : t.changeCount(changes)}
        </span>
        <Icon name={shown ? "up" : "down"} className="size-4 shrink-0 self-center text-slate-400" />
      </span>
      {/* Opened, the rows below say all of it */}
      {!shown && (
        <>
          <Strip journey={journey} catalog={catalog} />
          <Flags journey={journey} followed={followed} />
        </>
      )}
    </>
  );
}

/** The legs in a line: a walk by its minutes, a ride by the minutes waited for
 *  it, its line's badge and the minutes ridden, with a dot where a ride rests
 *  on more than a tracked vehicle */
function Strip({ journey, catalog }: { journey: Journey; catalog: Catalog }) {
  const parts = partMinutes(journey);
  const walkMinutes = (leg: Leg, i: number) => partAt(parts, i, "walk") ?? mins(leg.arr - leg.dep);
  // A walk of no minutes, from a stop or within one, says nothing here
  const shown = journey.legs.flatMap((leg, i) => (leg.kind === "walk" && walkMinutes(leg, i) === 0 ? [] : [{ leg, i }]));
  return (
    <span className="mt-1.5 flex flex-wrap items-center gap-1 text-xs text-slate-400">
      {shown.map(({ leg, i }, n) => {
        const note = rests(leg);
        const walk = walkMinutes(leg, i);
        return (
          <span key={i} className="flex items-center gap-1 whitespace-nowrap">
            {n > 0 && <Icon name="right" className="size-3 text-slate-600" />}
            {leg.kind === "walk" ? (
              <span title={t.walkLeg(walk)} aria-label={t.walkLeg(walk)} className="flex items-center">
                <Icon name="walk" className="size-3.5" />
                {t.minutes(walk)}
              </span>
            ) : (
              <StripRide
                leg={leg}
                wait={waitBefore(journey, i)}
                waitMinutes={partAt(parts, i, "wait")}
                rideMinutes={partAt(parts, i, "ride") ?? mins(leg.arr - leg.dep)}
                catalog={catalog}
              />
            )}
            {note && <span title={note.why} className={`size-1.5 rounded-full ${note.dot}`} />}
          </span>
        );
      })}
    </span>
  );
}

/** A ride in the strip: the minutes waited for it, by a clock, then its
 *  line's badge and the minutes ridden */
function StripRide({
  leg,
  wait,
  waitMinutes,
  rideMinutes,
  catalog,
}: {
  leg: Leg;
  wait: number;
  waitMinutes: number | undefined;
  rideMinutes: number;
  catalog: Catalog;
}) {
  const route = leg.route === undefined ? undefined : catalog.routes[leg.route];
  return (
    <>
      {wait >= WAIT_MIN_S && waitMinutes !== undefined && (
        <span title={t.waitLeg(waitMinutes)} aria-label={t.waitLeg(waitMinutes)} className="flex items-center whitespace-nowrap">
          <Icon name="clock" className="size-3.5" />
          {/* In words: three first-time riders read a bare clock and minutes
              as a walk, a ride or nothing at all */}
          {t.waitLeg(waitMinutes)}
        </span>
      )}
      {route && <RouteBadge route={route} className="px-1.5 text-xs" />}
      <span title={t.rideLeg(rideMinutes)} aria-label={t.rideLeg(rideMinutes)} className="whitespace-nowrap">{t.minutes(rideMinutes)}</span>
    </>
  );
}

/** What an unpicked card says beyond its legs, only as words: the hurry, the
 *  loudest note, and the backups */
function Flags({ journey, followed }: { journey: Journey; followed: boolean }) {
  const hurry = journey.hurry ? hurried(journey) : null;
  const notes = journey.legs.map(rests);
  const loudest = notes.find((n) => n === RESTS.quiet) ?? notes.find(Boolean);
  const backups = journey.rides > 0 && journey.backup > 0;
  if (!followed && !hurry && !loudest && !backups) return null;
  return (
    <span className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs">
      {followed && <Following small />}
      {hurry && <HurryPill hint={hurry.hint}>{hurry.text}</HurryPill>}
      {loudest && <span className={`${NOTE_PILL} ${loudest.tone}`}>{loudest.word}</span>}
      {backups && <span className="text-emerald-300">{t.backupCount(journey.backup)}</span>}
    </span>
  );
}

/** An option caught only by hurrying: what its pill says, with the pace that
 *  catches it, and why */
function hurried(journey: Journey) {
  const kmh = plannedKmh(journey);
  return kmh === null
    ? { text: t.hurry, hint: t.hurryHint }
    : { text: t.hurryAt(t.kmh(kmh)), hint: `${t.hurryHint}. ${t.paceHint}` };
}

/** The picked card's legs, each control drawn as one, and what it leads to */
function Opened({
  journey,
  catalog,
  onStop,
  onLine,
  onBackups,
  backupsAt,
  onFollow,
  followed,
  destination,
}: {
  journey: Journey;
  catalog: Catalog;
  onStop: (i: number) => void;
  onLine: (i: number) => void;
  onBackups: () => void;
  /** The backups button, which their sheet floats by */
  backupsAt: RefObject<HTMLButtonElement | null>;
  onFollow: () => void;
  followed: boolean;
  destination?: string;
}) {
  const hurry = journey.hurry ? hurried(journey) : null;
  const parts = partMinutes(journey);
  return (
    <div className="space-y-0.5 px-1 pb-1">
      {hurry && (
        <div className="px-1">
          <Why why={hurry.hint} pill={HURRY_PILL}>
            <Icon name="run" className="size-3.5" />
            {hurry.text}
          </Why>
        </div>
      )}
      {journey.legs.map((leg, i) =>
        leg.kind === "walk" ? (
          <Walk
            key={i}
            journey={journey}
            i={i}
            minutes={partAt(parts, i, "walk") ?? mins(leg.arr - leg.dep)}
            catalog={catalog}
            onStop={onStop}
            destination={destination}
          />
        ) : (
          <Fragment key={i}>
            <Wait minutes={partAt(parts, i, "wait")} />
            <Ride
              leg={leg}
              minutes={partAt(parts, i, "ride") ?? mins(leg.arr - leg.dep)}
              catalog={catalog}
              onStop={onStop}
              onLine={onLine}
            />
          </Fragment>
        ),
      )}
      <div className="flex items-center gap-2 px-1 pt-1">
        {journey.rides > 0 && journey.backup > 0 && (
          <button
            ref={backupsAt}
            onClick={onBackups}
            title={t.backupHint}
            className={`flex min-h-11 items-center gap-1 rounded-full px-3 text-sm text-emerald-300 hover:bg-white/5 ${FOCUS}`}
          >
            {t.backupCount(journey.backup)}
            <Icon name="right" className="size-4" />
          </button>
        )}
        {/* Followed already, it says so where Follow stood */}
        {followed && (
          <span className="flex min-h-11 flex-1 items-center justify-center">
            <Following />
          </span>
        )}
        {!followed && followable(journey) && (
          <>
            {/* Solid, the one strong action of an open option: the tint read as disabled */}
            <button onClick={onFollow} className="btn min-h-11 flex-1 bg-accent text-plate hover:bg-accent/90">
              {t.follow}
            </button>
            <Why why={t.followHint} label={t.followAbout} align="right" pill="text-slate-400" />
          </>
        )}
      </div>
    </div>
  );
}

function Walk({
  journey,
  i,
  minutes: walkMinutes,
  catalog,
  onStop,
  destination,
}: {
  journey: Journey;
  i: number;
  minutes: number;
  catalog: Catalog;
  onStop: (i: number) => void;
  /** What the end walked to is called: a stop or a place by its name, not
   *  "To the destination" */
  destination?: string;
}) {
  const leg = journey.legs[i]!;
  // A walk of no minutes keeps its row for the stop, without "0 min"
  const minutes =
    walkMinutes > 0 ? <MinutesLead icon="walk" minutes={walkMinutes} said={t.walkLeg} /> : <span className="w-14 shrink-0" />;
  if (leg.b < 0)
    // A walk of no minutes to the door ends where the ride above it says
    return walkMinutes === 0 ? null : (
      <div className="flex min-h-8 items-center gap-2 px-2 text-sm text-slate-400">
        {minutes}
        {destination ?? t.toDoor}
      </div>
    );
  // Consecutive walks are folded before they are sent, so a walk with a ride
  // either side is the change itself
  const change = i > 0 && i < journey.legs.length - 1;
  const name = stopName(catalog, leg.b);
  return (
    <StopRow icon={minutes} onClick={() => onStop(leg.b)}>
      <span className="text-slate-300">{change ? t.changeAt(name) : name}</span>
    </StopRow>
  );
}

/** The minutes stood at the stop before a ride, once there are any */
function Wait({ minutes }: { minutes: number | undefined }) {
  if (minutes === undefined) return null;
  return (
    <div className="flex min-h-8 items-center gap-2 px-2 text-sm text-slate-400">
      <MinutesLead icon="clock" minutes={minutes} said={t.waitLeg} />
      {t.wait}
    </div>
  );
}

/** The mark of the journey followed now: a state, not a control */
function Following({ small = false }: { small?: boolean }) {
  return (
    <span className={`flex items-center gap-1 font-medium text-accent ${small ? "text-xs" : "text-sm"}`}>
      <Icon name="follow" className={small ? "size-3.5" : "size-4"} />
      {t.followingIt}
    </span>
  );
}

/** A row's lead: minutes after an icon, said in full by its title */
function MinutesLead({ icon, minutes, said }: { icon: IconName; minutes: number; said: (m: number) => string }) {
  return (
    <span title={said(minutes)} className="flex w-14 shrink-0 items-center gap-0.5 whitespace-nowrap text-xs text-slate-400">
      <Icon name={icon} className="size-3.5" />
      {t.minutes(minutes)}
    </span>
  );
}

function Ride({
  leg,
  minutes,
  catalog,
  onStop,
  onLine,
}: {
  leg: Leg;
  minutes: number;
  catalog: Catalog;
  onStop: (i: number) => void;
  onLine: (i: number) => void;
}) {
  const route = leg.route === undefined ? undefined : catalog.routes[leg.route];
  const note = rests(leg);
  return (
    // Set apart by a rail in its line's colour, as a route map draws it
    <div
      className="my-0.5 border-l-3 border-slate-600"
      style={route && { borderColor: colour(route.short, route.type) }}
    >
      {/* Wraps, so at a large font the note takes a line of its own */}
      <div className="flex flex-wrap items-center gap-x-2 px-2">
        <span className="w-12 shrink-0 text-xs text-slate-300 tabular-nums">{clock(leg.dep)}</span>
        {route && (
          <button
            onClick={() => onLine(leg.route!)}
            title={t.showLine}
            className={`group -my-1 shrink-0 rounded-full py-2 ${FOCUS}`}
          >
            <span className="inline-flex h-7 items-center gap-1 rounded-full bg-raised py-0.5 pr-2 pl-0.5 ring-1 ring-white/15 group-hover:bg-white/10">
              <RouteBadge route={route} className="rounded-full px-1.5 py-0.5 text-xs" />
              <Icon name="map" className="size-3.5 text-slate-300" />
            </span>
          </button>
        )}
        <span title={t.rideLeg(minutes)} aria-label={t.rideLeg(minutes)} className="text-xs whitespace-nowrap text-slate-400">
          {t.minutes(minutes)}
        </span>
        {note && (
          <span className="ml-auto">
            <Why why={note.why} align="right" pill={`${NOTE_PILL} ${note.tone}`}>
              {note.word}
            </Why>
          </span>
        )}
      </div>
      <StopRow
        // When the ride gets there, as the ride's row says when it leaves
        icon={<span className="w-12 shrink-0 text-xs text-slate-300 tabular-nums">{clock(leg.arr)}</span>}
        onClick={() => onStop(leg.b)}
      >
        <span className="text-slate-200">{stopName(catalog, leg.b)}</span>
      </StopRow>
    </div>
  );
}

/** A row that opens a stop's card, by its chevron */
function StopRow({ icon, onClick, children }: { icon: ReactNode; onClick: () => void; children: ReactNode }) {
  return (
    <button
      onClick={onClick}
      className={`flex min-h-11 w-full items-center gap-2 rounded-lg px-2 text-left text-sm hover:bg-white/5 active:bg-white/10 ${FOCUS}`}
    >
      {icon}
      <span className="min-w-0 flex-1 truncate">{children}</span>
      <Icon name="right" className="size-4 shrink-0 text-slate-400" />
    </button>
  );
}
