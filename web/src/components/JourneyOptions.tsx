import { useEffect, useRef, useState, type ReactNode } from "react";
import { t } from "../lib/i18n";
import { MODES, PREFERS, type Mode, type Prefer } from "../lib/prefer";
import { ChoiceButton } from "./ChoiceButton";
import { Floating } from "./Floating";
import { Icon } from "./Icon";
import { ModeIcon } from "./RouteBadge";
import { Speed } from "./Speed";
import { Toggle } from "./Toggle";
import { Why } from "./Why";

type Props = {
  prefer: Prefer;
  onPrefer: (p: Prefer) => void;
  /** The vehicle types left out */
  avoid: Mode[];
  onAvoid: (avoid: Mode[]) => void;
  timetable: boolean;
  onTimetable: (on: boolean) => void;
  /** km/h for this journey, and the usual pace of the settings it starts at */
  speed: number;
  usual: number;
  onSpeed: (kmh: number) => void;
};

/** A choice off its default, named on the trigger */
const TAG = "shrink-0 whitespace-nowrap rounded-full px-2 py-0.5 text-xs text-slate-200 ring-1 ring-white/20";

/** How the options are ordered and what they may ride, in words: what the
 *  button shows by icons alone */
function optionsSaid({ prefer, avoid, timetable, speed, usual }: Props) {
  const ridden = MODES.filter((m) => !avoid.includes(m));
  return [
    t.prefer[prefer],
    // What is ridden, never the types left out alone: those read as chosen
    avoid.length > 0 && (ridden.length === 1 ? t.onlyKind(ridden[0]!) : t.allBut(MODES.filter((m) => avoid.includes(m)))),
    !timetable && t.noTimetable,
    speed !== usual && t.kmh(speed),
  ]
    .filter(Boolean)
    .join(". ");
}

/** The one button for every choice of the next search, a row of its own over
 *  Find, so the order's name is never cut. It names the order and, once some
 *  are left out, the types still ridden by their icons; a pace off the usual
 *  and the timetable off each stand as a short tag, in words, where a dot
 *  only said "something". Its panel floats, so opening it moves nothing */
export function JourneyOptionsButton(p: Props) {
  const [open, setOpen] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const said = optionsSaid(p);
  const close = () => {
    setOpen(false);
    button.current?.focus();
  };
  return (
    <>
      <button
        ref={button}
        onClick={() => setOpen(!open)}
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-label={`${t.journeyOptions}: ${said}`}
        title={said}
        className={`btn-quiet flex h-11 w-full min-w-0 shrink-0 items-center gap-1.5 ${open ? "text-accent" : ""}`}
      >
        <Icon name="tune" className="size-5 shrink-0" />
        <span className="min-w-0 truncate">{t.prefer[p.prefer]}</span>
        {p.avoid.length > 0 &&
          MODES.filter((m) => !p.avoid.includes(m)).map((m) => <ModeIcon key={m} type={m} className="size-4 shrink-0" />)}
        {p.speed !== p.usual && <span className={TAG}>{t.kmh(p.speed)}</span>}
        {!p.timetable && <span className={TAG}>{t.noTimetable}</span>}
      </button>
      {open && (
        <Floating
          anchor={button}
          align="right"
          onAway={close}
          trap
          role="dialog"
          aria-label={t.journeyOptions}
          className="panel w-[22rem] max-w-[calc(100vw-1rem)] overflow-y-auto bg-panel p-3"
        >
          <JourneyOptions {...p} onClose={close} />
        </Floating>
      )}
    </>
  );
}

/** Every choice of the next search: the order, what may be ridden and the
 *  pace, which is this journey's alone */
export function JourneyOptions(p: Props & { onClose: () => void }) {
  const body = useRef<HTMLDivElement>(null);
  const { onClose } = p;
  useEffect(() => {
    body.current?.querySelector<HTMLElement>("[aria-checked=true]")?.focus();
    const off = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    document.addEventListener("keydown", off);
    return () => document.removeEventListener("keydown", off);
    // Only as it opens: a choice made must not take the focus back
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  return (
    <div ref={body} className="flex flex-col gap-3 text-sm">
      <section>
        <h3 className="mb-1.5 font-medium text-slate-200">{t.preferBy}</h3>
        <div role="radiogroup" aria-label={t.preferBy} className="flex flex-wrap gap-1.5">
          {PREFERS.map((o) => (
            <Choice key={o} role="radio" on={o === p.prefer} onClick={() => p.onPrefer(o)}>
              {t.prefer[o]}
            </Choice>
          ))}
        </div>
      </section>
      <section>
        <h3 className="mb-1.5 font-medium text-slate-200">{t.rideHeading}</h3>
        <div className="flex flex-wrap gap-1.5">
          {MODES.map((m) => (
            <ModeChoice key={m} mode={m} avoid={p.avoid} onAvoid={p.onAvoid} />
          ))}
        </div>
        <div className="-mx-2 mt-1">
          <Toggle label={t.useTimetable} on={p.timetable} onChange={p.onTimetable} why={t.timetableWhy} />
        </div>
      </section>
      <section>
        <div className="flex items-center">
          <h3 className="font-medium text-slate-200">{t.walkHeading}</h3>
          <Why why={t.paceWhy} label={t.walkSpeed} pill="text-slate-400" />
          <span className="ml-auto">
            <Speed kmh={p.speed} onKmh={p.onSpeed} />
          </span>
          {/* Back to the usual pace, the one way in both clients. Its room is
              kept while there is nothing to undo, so the row does not shift */}
          <span className="grid size-11 shrink-0 place-items-center">
            {p.speed !== p.usual && (
              <button
                onClick={() => p.onSpeed(p.usual)}
                title={t.backToUsual(t.kmh(p.usual))}
                aria-label={t.backToUsual(t.kmh(p.usual))}
                className="btn-quiet grid size-11 place-items-center p-0"
              >
                <Icon name="undo" className="size-4" />
              </button>
            )}
          </span>
        </div>
      </section>
    </div>
  );
}

/** A choice, outlined; the one chosen is filled as well */
function Choice({
  role,
  on,
  onClick,
  children,
}: {
  role: "radio" | "checkbox";
  on: boolean;
  onClick: () => void;
  children: ReactNode;
}) {
  return (
    <ChoiceButton role={role} aria-checked={on} on={on} onClick={onClick} className="px-3.5">
      {/* Chosen is filled and checked: an outline alone was missed */}
      {on && <Icon name="check" className="size-4 shrink-0" />}
      {children}
    </ChoiceButton>
  );
}

/** A vehicle type ridden or left out. The last one ridden cannot go; it keeps
 *  its chosen look, and pressing it says why */
function ModeChoice({ mode, avoid, onAvoid }: { mode: Mode; avoid: Mode[]; onAvoid: (avoid: Mode[]) => void }) {
  const [why, setWhy] = useState(false);
  const chip = useRef<HTMLSpanElement>(null);
  const on = !avoid.includes(mode);
  const last = on && avoid.length === MODES.length - 1;
  return (
    <span
      ref={chip}
      onBlur={() => setWhy(false)}
      // A mouse only: a tap is followed by a made-up mouse leaving
      onPointerLeave={(e) => e.pointerType === "mouse" && setWhy(false)}
    >
      <Choice
        role="checkbox"
        on={on}
        onClick={() => {
          if (last) setWhy(true);
          else onAvoid(on ? [...avoid, mode] : avoid.filter((m) => m !== mode));
        }}
      >
        <ModeIcon type={mode} />
        {t.kinds[mode]}
      </Choice>
      {why && last && (
        <Floating
          anchor={chip}
          gap={2}
          role="status"
          className="w-max max-w-64 rounded-lg bg-raised px-3 py-2 text-xs leading-snug text-slate-200 shadow-lg ring-1 ring-white/10"
        >
          {t.lastKindWhy}
        </Floating>
      )}
    </span>
  );
}
