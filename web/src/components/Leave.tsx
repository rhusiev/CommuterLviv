import { useEffect, useId, useRef, useState, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { t } from "../lib/i18n";
import {
  LAST_DAY,
  clockOf,
  dayAhead,
  dayDate,
  dayValue,
  daysAhead,
  leaveAt,
  parseClock,
  settled,
  stepped,
  wholeClock,
  type LeaveAt,
  type Leaving,
} from "../lib/leave";
import { ChoiceButton } from "./ChoiceButton";
import { Floating } from "./Floating";
import { Icon } from "./Icon";

/** When to leave: a time typed on the 24 h clock or stepped by quarters, and
 *  under it the day as three chips - Today, Tomorrow and a later day from a
 *  list. The day and the time are set apart: a day picked brings no time, and
 *  a time cleared keeps its day. Today with no time is now, which stays the
 *  present; a later day with no time waits for one, and says so in the field. Nothing here opens the device's own pickers: their white popups and
 *  AM/PM clock lost first-time riders. `label` heads the time's row; the chips
 *  take the panel's width, as three in the label's column were cut short */
export function Leave({
  leaving,
  onLeaving,
  label,
  why,
  onBad,
}: {
  leaving: Leaving;
  onLeaving: (leaving: Leaving) => void;
  label: ReactNode;
  /** The id of what says why no search can go yet */
  why?: string;
  /** Whether the field holds text left as typed that is not a time */
  onBad?: (bad: boolean) => void;
}) {
  const now = new Date();
  const today = dayValue(now);
  const day = settled(leaving, now)?.day ?? today;
  const time = leaving?.time ?? null;
  const ahead = daysAhead(dayDate(day), now);
  const state = leaveAt(leaving, now).kind;
  const field = useRef<HTMLInputElement>(null);
  const set = (next: { day?: string; time?: number | null }) =>
    onLeaving(settled({ day: next.day ?? day, time: next.time === undefined ? time : next.time }, new Date()));
  /** A later day picked with no time goes on to its time: the day alone left
   *  riders waiting on a Find that waited on them */
  const setDay = (d: string) => {
    set({ day: d });
    if (time === null && d !== dayValue(new Date())) field.current?.focus();
  };
  return (
    <div className="flex flex-col gap-2">
      <div className="flex items-center gap-1">
        {label}
        <Time
          field={field}
          time={time}
          today={ahead <= 0}
          state={state}
          why={why}
          onTime={(next) => set({ time: next })}
          onBad={onBad}
        />
      </div>
      <div role="group" aria-label={t.leaveAt} className="flex min-w-0 gap-1.5">
        <DayChip on={ahead <= 0} onClick={() => setDay(today)} text={t.today} />
        <DayChip on={ahead === 1} onClick={() => setDay(dayAhead(now, 1))} text={t.tomorrow} />
        <OtherDay day={ahead > 1 ? day : null} onDay={setDay} />
      </div>
    </div>
  );
}

/** A day chip shares the row with the others equally */
const CHIP = "min-w-0 flex-1 basis-0 justify-center px-2 text-sm";

function DayChip({ on, onClick, text }: { on: boolean; onClick: () => void; text: string }) {
  return (
    <ChoiceButton on={on} aria-pressed={on} onClick={onClick} className={CHIP}>
      <span className="truncate">{text}</span>
    </ChoiceButton>
  );
}

/** The days after tomorrow, one step away: a chip that names the day once one
 *  is picked, and a floating grid of the days the server plans for, a week a
 *  row from Monday, so the next seven read first and a later one by its date.
 *  Twenty-eight chips in two columns were too many to scan and ran off a phone */
function OtherDay({ day, onDay }: { day: string | null; onDay: (day: string) => void }) {
  const [open, setOpen] = useState(false);
  const chip = useRef<HTMLButtonElement>(null);
  const now = new Date();
  const close = () => {
    setOpen(false);
    chip.current?.focus();
  };
  const first = dayDate(dayAhead(now, 2));
  /** Blank cells before the first day, as the grid starts on a Monday */
  const lead = (first.getDay() + 6) % 7;
  const days = Array.from({ length: LAST_DAY - 1 }, (_, i) => dayAhead(now, i + 2));
  const label = day === null ? t.otherDay : t.shortDay(dayDate(day));
  return (
    <>
      <ChoiceButton
        ref={chip}
        on={day !== null}
        aria-pressed={day !== null}
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-label={day === null ? t.otherDay : `${label}, ${t.otherDay}`}
        onClick={() => setOpen(!open)}
        className={CHIP}
      >
        {/* Its "…" says it opens a list: a caret beside cut the name short */}
        <span className="truncate">{label}</span>
      </ChoiceButton>
      {open && (
        <Floating
          anchor={chip}
          align="right"
          onAway={close}
          trap
          role="dialog"
          aria-label={t.otherDayTitle}
          className="panel flex w-max max-w-[calc(100vw-1rem)] flex-col gap-1 overflow-y-auto bg-panel p-2"
        >
          <div className="flex items-center justify-between pl-2">
            <h2 className="text-sm font-medium text-slate-200">{t.otherDayTitle}</h2>
            <button
              onClick={close}
              title={t.close}
              aria-label={t.close}
              className="btn-quiet grid size-11 place-items-center p-0"
            >
              <Icon name="clear" className="size-4" />
            </button>
          </div>
          <div className="grid grid-cols-[repeat(7,2.75rem)] gap-1 text-center">
            {t.weekdays.map((w) => (
              <span key={w} aria-hidden className="text-xs text-slate-400">
                {w}
              </span>
            ))}
            {lead > 0 && <span style={{ gridColumn: `span ${lead}` }} />}
            {days.map((d, i) => {
              const date = dayDate(d);
              const month = i === 0 || date.getDate() === 1;
              return (
                <ChoiceButton
                  key={d}
                  on={d === day}
                  aria-pressed={d === day}
                  aria-label={t.shortDay(date)}
                  // The day picked, or the first, takes the focus as it opens
                  autoFocus={day === null ? i === 0 : d === day}
                  onClick={() => {
                    onDay(d);
                    setOpen(false);
                  }}
                  className="size-11 flex-col justify-center gap-0 p-0 text-sm leading-none tabular-nums"
                >
                  {month && (
                    <span className="text-[0.625rem] text-slate-400">
                      {t.monthShort(date)}
                    </span>
                  )}
                  {date.getDate()}
                </ChoiceButton>
              );
            })}
          </div>
        </Floating>
      )}
    </>
  );
}

/** What an empty field shows while typed in: the format, not a time */
const TIME_EXAMPLE = "07:30";

/** The time on the 24 h clock: typed, stepped by its − and +, or by the arrow
 *  keys. Empty, it reads "Now" today and asks for a time on a later day, ringed
 *  in the accent as the next thing to set. A time passed is ringed in amber,
 *  a warning. Text that is not a time
 *  stays as typed, ringed in red and said so under the field, for the rider to
 *  mend: dropped, a typo went unseen and the search left at another time */
function Time({
  field,
  time,
  today,
  state,
  why,
  onTime,
  onBad,
}: {
  field: RefObject<HTMLInputElement | null>;
  time: number | null;
  today: boolean;
  state: LeaveAt["kind"];
  why?: string;
  onTime: (time: number | null) => void;
  onBad?: (bad: boolean) => void;
}) {
  /** What is in the field while it is typed in, which may not be a time yet */
  const [draft, setDraft] = useState<string | null>(null);
  /** The field was left holding what is not a time */
  const [bad, setBad] = useState(false);
  /** Typed in now: the empty field shows the format to type, not "Now" */
  const [typing, setTyping] = useState(false);
  const badId = useId();
  const waits = state === "needsTime" || state === "passed";
  const mark = (next: boolean) => {
    setBad(next);
    onBad?.(next);
  };
  // Gone, the text typed goes with it, and the time set stands
  useEffect(() => () => onBad?.(false), [onBad]);
  const step = (delta: 1 | -1) => {
    const next = stepped(time, delta, today, new Date());
    if (next === null) return;
    setDraft(null);
    mark(false);
    onTime(next === "now" ? null : next);
  };
  /** A time typed is taken and shown on the clock, "07:05"; an empty field is
   *  no time; anything else stays as typed and is marked */
  const take = () => {
    if (draft === null) return;
    const typed = parseClock(draft);
    if (draft.trim() !== "" && typed === null) {
      // Four digits read as a clock, "25:99", so the rider sees which half
      // is wrong
      if (/^\d{4}$/.test(draft.trim())) setDraft(`${draft.trim().slice(0, 2)}:${draft.trim().slice(2)}`);
      mark(true);
      return;
    }
    onTime(typed);
    setDraft(null);
    mark(false);
  };
  const keys = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "Enter") take();
    else if (e.key === "ArrowUp" || e.key === "ArrowDown") {
      e.preventDefault();
      step(e.key === "ArrowUp" ? 1 : -1);
    }
  };
  const now = new Date();
  return (
    <div className="flex min-w-0 items-center gap-1.5">
      <button
        onClick={() => step(-1)}
        disabled={stepped(time, -1, today, now) === null}
        title={t.earlier}
        aria-label={t.earlier}
        className="btn-quiet grid size-11 shrink-0 place-items-center p-0 disabled:opacity-40"
      >
        <Icon name="minus" className="size-4" />
      </button>
      <span className="relative w-32 shrink-0">
        <input
          ref={field}
          type="text"
          inputMode="numeric"
          autoComplete="off"
          enterKeyHint="done"
          maxLength={5}
          aria-label={t.leaveTime}
          aria-invalid={waits || bad}
          aria-describedby={bad ? badId : waits ? why : undefined}
          placeholder={typing ? TIME_EXAMPLE : today ? t.leaveNow : t.timeNeeded}
          value={draft ?? (time === null ? "" : clockOf(time))}
          onChange={(e) => {
            const typed = e.target.value;
            setDraft(typed);
            if (bad) mark(false);
            if (wholeClock(typed)) onTime(parseClock(typed));
          }}
          onFocus={() => setTyping(true)}
          onBlur={() => {
            setTyping(false);
            take();
          }}
          onKeyDown={keys}
          className={`field pl-4 text-base tabular-nums ${time === null && !draft ? "pr-4" : "pr-10"} ${
            bad
              ? "ring-2 ring-rose-400 focus:ring-rose-400"
              : state === "passed"
                ? "ring-amber-300/70"
                : state === "needsTime"
                  ? "ring-accent/70 placeholder:text-accent"
                  : ""
          }`}
        />
        {(time !== null || !!draft) && (
          <button
            onClick={() => {
              setDraft(null);
              mark(false);
              onTime(null);
            }}
            title={t.clearTime}
            aria-label={t.clearTime}
            className="absolute inset-y-0 right-0 grid w-10 place-items-center rounded-full text-slate-400 hover:text-slate-200 focus-visible:ring-2 focus-visible:ring-accent/70 focus-visible:outline-none"
          >
            <Icon name="clear" className="size-4" />
          </button>
        )}
        {/* Over the field it is about, floating: it moves nothing, and
            leaves the day chips under the field in sight, since another
            day may be the fix */}
        {bad && (
          <span
            id={badId}
            role="alert"
            className="panel absolute bottom-full left-0 z-20 mb-1 w-max max-w-[calc(100vw-2rem)] bg-panel px-3 py-1.5 text-xs text-rose-300"
          >
            {t.badTime}
          </span>
        )}
      </span>
      <button
        onClick={() => step(1)}
        disabled={stepped(time, 1, today, now) === null}
        title={t.later}
        aria-label={t.later}
        className="btn-quiet grid size-11 shrink-0 place-items-center p-0 disabled:opacity-40"
      >
        <Icon name="plus" className="size-4" />
      </button>
    </div>
  );
}
