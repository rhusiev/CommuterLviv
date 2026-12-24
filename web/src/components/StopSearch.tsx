import { type ReactNode, type RefObject, useEffect, useEffectEvent, useId, useLayoutEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { api } from "../lib/api";
import { metres } from "../lib/geo";
import { useBackCloses } from "../lib/back";
import { useFocusTrap } from "../lib/focus";
import { MIN_TYPED, score, within, words } from "../lib/match";
import { matching, samePlace, type Shown } from "../lib/places";
import { heldSearched, holdSearched, SEARCHED_SHOWN, type Searched } from "../lib/searched";
import { stopTitle } from "../lib/catalog";
import { hereOnce, ONE_FIX, type NoFix } from "../lib/position";
import type { Catalog, Found, Place } from "../lib/types";
import { t } from "../lib/i18n";
import { searchMode } from "../lib/mode";
import { usePhone, useShownPart } from "../lib/screen";
import { ChoiceButton } from "./ChoiceButton";
import { Floating } from "./Floating";
import { Icon, type IconName } from "./Icon";
import { RouteBadge } from "./RouteBadge";

const LIMIT = 8;

/** A stop row names this many of its routes, so a hub's does not fill the list */
const SHOWN_ROUTES = 6;

/** Metres: past this "near me" is an IP geolocation, not a nearby stop */
const NEAR = 2000;

/** A fix this old still finds the stops nearby */
const NEAR_FIX_AGE_MS = 60_000;

/** A keystroke within this cancels the request the one before it started */
const SETTLE = 250;

/** Saved places offered before anything is typed; the Saved toggle lists all */
const SAVED_SHOWN = 3;

/** A toggle that lists every one of its kind, for the typed text to narrow */
type Kind = "saved" | "recent";

/** Saved places and stops are in memory and answer instantly; places are a
 * request, so they arrive under the stops rather than reordering what is
 * already there. */
type Row = { saved: Place } | { stop: number; away?: number } | { place: Found };

type Section = { title: string; rows: Row[] };

type Props = {
  catalog: Catalog;
  onGo: (stop: number) => void;
  onPlace: (place: Shown) => void;
  places: Place[];
  onSave: (name: string, lat: number, lon: number) => void;
  /** Stops pinned already (catalog indices): a stop row's star pins and
   *  unpins its stop, as the stop card's pin does, instead of saving the
   *  stop as a place without its departures */
  pinned?: number[];
  onPinStop?: (stop: number) => void;
  /** Set when the search stands in for a field: it opens focused, offers
   *  `idle` (the field's own actions) next to the field until something is
   *  typed, and asks to be dismissed when done. A row picks an end there, so
   *  a stop's row has no pin */
  inline?: {
    placeholder: string;
    idle: ReactNode;
    onDismiss: () => void;
    onMap: () => void;
    /** Which journey end it edits, said in the field: the phone's sheet
     *  covers the row that names it */
    end?: { label: string; icon: IconName };
  };
  /** A point to list the stops near, as "near me" does for the device; a new
   *  object lists them again */
  around?: { lat: number; lon: number } | null;
};

/** The search for a stop or a place, over the map or in a journey's field. On
 *  a wide page its answers float under the field. On a phone the field stands
 *  at the foot, over the keyboard, with the map dimmed behind it and the
 *  answers in a panel right above it, as tall as they are; over the map it is
 *  then a pill that opens it. Whatever is read most stands nearest the field:
 *  the Saved and Recent toggles, the field's own actions, a few saved places,
 *  the last picks, and the best match once something is typed */
export function StopSearch({ catalog, onGo, onPlace, onSave, places, pinned = [], onPinStop, inline, around = null }: Props) {
  const [query, setQuery] = useState("");
  const [kind, setKind] = useState<Kind | null>(null);
  const [cursor, setCursor] = useState(-1);
  // The answers are a listbox the field controls, the row under the arrow
  // keys its active option: a screen reader hears what Enter will pick
  const listId = useId();
  const optionId = (n: number) => `${listId}-${n}`;
  const [near, setNear] = useState<{ stop: number; away: number }[] | null>(null);
  const [found, setFound] = useState<Found[]>([]);
  const [locating, setLocating] = useState(false);
  const [why, setWhy] = useState("");
  // The query the place search last answered, so its silence means no match
  const [answered, setAnswered] = useState("");
  const [searched, setSearched] = useState<Searched[]>(heldSearched);
  // Recent picks are offered only while the field is being used
  const [focused, setFocused] = useState(false);
  const phone = usePhone();
  /** On a phone, the search over the map opened from its pill */
  const [opened, setOpened] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  /** The answers, which float outside `box` */
  const answers = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLInputElement>(null);

  const names = useMemo(() => catalog.stops.map((s) => words(s.name)), [catalog]);
  // Names more than one stop has, whose rows keep the code that tells them
  // apart; every other row drops it
  const twins = useMemo(() => {
    const seen = new Map<string, number>();
    for (const s of catalog.stops) {
      const name = stopTitle(s).name;
      seen.set(name, (seen.get(name) ?? 0) + 1);
    }
    return new Set([...seen].filter(([, n]) => n > 1).map(([name]) => name));
  }, [catalog]);
  const hits = useMemo(() => {
    const q = words(query);
    if (q.join("").length < MIN_TYPED) return [];
    const scored: [number, number][] = [];
    names.forEach((name, i) => {
      const s = score(q, name);
      if (s > 0) scored.push([s, i]);
    });
    // Shorter names first among equals: "Ринок" before "Ринок Шувар"
    scored.sort(([a, i], [b, j]) => b - a || catalog.stops[i]!.name.length - catalog.stops[j]!.name.length);
    return scored.slice(0, LIMIT).map(([, i]) => i);
  }, [catalog, names, query]);
  const mine = useMemo(() => matching(places, query).slice(0, LIMIT), [places, query]);

  useEffect(() => {
    const q = query.trim();
    if (near !== null || kind !== null || q.length < MIN_TYPED) return;
    if (searchMode() === "private") {
      // The allowlist refuses it, so saying the network failed would lie
      const slow = window.setTimeout(() => {
        setFound([]);
        setAnswered(q);
        setWhy(t.placeSearchOff);
      }, SETTLE);
      return () => window.clearTimeout(slow);
    }
    const stop = new AbortController();
    const timer = window.setTimeout(() => {
      api.search(q, stop.signal).then(
        (got) => {
          setFound(got.places.slice(0, LIMIT));
          setAnswered(q);
          setWhy("");
        },
        () => {
          if (stop.signal.aborted) return;
          setFound([]);
          // Answered all the same: no stops matched is still the headline
          setAnswered(q);
          // The cause, where the browser knows it
          setWhy(navigator.onLine ? t.noPlaceSearch : t.placesNeedConnection);
        },
      );
    }, SETTLE);
    return () => {
      clearTimeout(timer);
      stop.abort();
    };
  }, [query, near, kind]);

  /** The stops within `NEAR` of `at`, nearest first */
  const nearby = (at: { lat: number; lon: number }) =>
    catalog.stops
      .map((s, stop) => ({ stop, away: metres(at, s) }))
      .filter((h) => h.away <= NEAR)
      .sort((a, b) => a.away - b.away)
      .slice(0, LIMIT);

  const showNear = (close: { stop: number; away: number }[], none: string) => {
    setNear(close);
    if (close.length === 0) setWhy(none);
  };

  const [listedAround, setListedAround] = useState(around);
  if (listedAround !== around) {
    setListedAround(around);
    if (around) {
      setQuery("");
      setKind(null);
      setWhy("");
      setOpened(true);
      showNear(nearby(around), t.nothingNearHere);
    }
  }

  // A new query or a new list of stops near starts at the top
  const [listed, setListed] = useState({ query, near, kind });
  if (listed.query !== query || listed.near !== near || listed.kind !== kind) {
    setListed({ query, near, kind });
    setCursor(0);
  }

  const locate = () => {
    setOpened(true);
    // Tapping again folds the list away: it has no other close, and the
    // input's Escape only works while the field itself has focus
    if (near !== null) {
      setNear(null);
      setWhy("");
      field.current?.focus();
      return;
    }
    // The text typed stays, and the field keeps the keyboard, for typing on
    // once the stops near are seen
    setKind(null);
    setWhy("");
    field.current?.focus();
    if (!navigator.geolocation) {
      setWhy(t.noGeolocation);
      return;
    }
    setLocating(true);
    hereOnce({ ...ONE_FIX, maximumAge: NEAR_FIX_AGE_MS }).then(
      (pos) => {
        setLocating(false);
        showNear(nearby({ lat: pos.coords.latitude, lon: pos.coords.longitude }), t.nothingNear);
      },
      (why: NoFix) => {
        setLocating(false);
        setWhy(t.noFix[why]);
      },
    );
  };

  const dismiss = useEffectEvent(() => clear());

  useEffect(() => {
    const away = (e: PointerEvent) => {
      const at = e.target as Node;
      if (box.current?.contains(at) || answers.current?.contains(at)) return;
      dismiss();
    };
    // On click in the capture phase, not on the press: a field's own listener
    // cannot exist yet for the click that opened it, and what the click
    // lands on is already settled
    document.addEventListener("click", away, true);
    return () => document.removeEventListener("click", away, true);
  }, []);

  const idle = near === null && kind === null && query.trim() === "";
  const recent: Row[] = searched.flatMap((s): Row[] => {
    if (!("stop" in s)) return [{ place: { ...s, where: "", kind: null } }];
    const i = catalog.stops.findIndex((x) => x.id === s.stop);
    return i < 0 ? [] : [{ stop: i }];
  });
  // Before anything is typed a wide page offers them only while the field is
  // in use; a phone's panel and a field's search are open only then anyway
  const offering = focused || phone || inline !== undefined;
  const sections: Section[] = (
    kind === "saved"
      ? [{ title: t.places, rows: within(places, query, (p) => p.name).map((saved) => ({ saved })) }]
      : kind === "recent"
        ? [{ title: t.recentSearches, rows: within(recent, query, (r) => named(r, catalog).name) }]
        : idle
          ? [{ title: t.recentSearches, rows: offering ? recent.slice(0, SEARCHED_SHOWN) : [] }]
          : near === null
            ? [
                { title: t.places, rows: mine.map((saved) => ({ saved })) },
                { title: t.stopHits, rows: hits.map((stop) => ({ stop })) },
                // Those of a query since cut too short are no longer what was asked
                {
                  title: t.placeHits,
                  rows: query.trim().length < MIN_TYPED ? [] : found.map((place) => ({ place })),
                },
              ]
            : [{ title: t.stopHits, rows: near.map((h) => ({ stop: h.stop, away: h.away })) }]
  ).filter((s) => s.rows.length > 0);
  const rows = sections.flatMap((s) => s.rows);
  const typing = near === null && kind === null;
  const unmatched = typing && query.trim().length >= MIN_TYPED && answered === query.trim();
  // No stop matched is said first, with a failed place search under it: the
  // failure alone would read as "no such stop" when it is only the places
  // service that is down
  const short = typing && query.trim().length > 0 && words(query).join("").length < MIN_TYPED;
  // A toggle's list that is empty says why and what fills it
  const [toggleSaid, toggleWhy] =
    kind === "saved"
      ? places.length === 0
        ? [t.noSavedYet, t.howToSave]
        : [t.noSavedMatch, ""]
      : kind === "recent"
        ? recent.length === 0
          ? [t.noRecentYet, t.howRecent]
          : [t.noRecentMatch, ""]
        : ["", ""];
  const said = kind !== null
    ? toggleSaid
    : unmatched
      ? why
        ? t.noStopFound
        : t.nothingFound
      : short
        ? t.searchHint
        : why;
  const saidWhy = kind !== null ? toggleWhy : unmatched ? why : "";
  // Stops found and the place search failed: its cause, as a quiet row after
  // them, not as an error over answers that work
  const quiet = typing && rows.length > 0 && query.trim().length >= MIN_TYPED ? why : "";
  // Named only once the list holds more than one kind of thing, except the
  // recent picks and a toggle's list, which are named even alone:
  // unlabelled, they read as suggestions the typed text produced
  const isNamed = (title: string) => sections.length > 1 || title === t.recentSearches || kind !== null;

  const clear = () => {
    setQuery("");
    setKind(null);
    setNear(null);
    setFound([]);
    setWhy("");
    setFocused(false);
    setOpened(false);
    inline?.onDismiss();
  };

  const go = (row: Row | undefined) => {
    if (!row) return;
    if ("stop" in row) {
      onGo(row.stop);
      setSearched(holdSearched({ stop: catalog.stops[row.stop]!.id }));
    } else {
      const it = "saved" in row ? row.saved : row.place;
      onPlace(it);
      // A saved place is offered as one already
      if ("place" in row) setSearched(holdSearched({ name: it.name, lat: it.lat, lon: it.lon }));
    }
    clear();
  };

  const toggle = (k: Kind) => {
    setKind(kind === k ? null : k);
    setNear(null);
    setWhy("");
    field.current?.focus();
  };
  // Stops near me is a toggle as well on a phone's search over the map; a
  // wide page keeps it as the target in the field
  const toggles = (
    <div className="flex flex-wrap gap-2 p-1">
      <ChoiceButton on={kind === "saved"} aria-pressed={kind === "saved"} onClick={() => toggle("saved")} className="px-3 text-sm">
        <Icon name="star" className="size-4 shrink-0" />
        {t.savedToggle}
      </ChoiceButton>
      <ChoiceButton on={kind === "recent"} aria-pressed={kind === "recent"} onClick={() => toggle("recent")} className="px-3 text-sm">
        <Icon name="history" className="size-4 shrink-0" />
        {t.recentSearches}
      </ChoiceButton>
      {/* An end's search offers it as well: a stop near me is a common start */}
      {(phone || inline) && (
        <ChoiceButton
          on={near !== null}
          aria-pressed={near !== null}
          onClick={locate}
          disabled={locating}
          className="px-3 text-sm disabled:text-slate-500"
        >
          <Icon name="near" className="size-4 shrink-0" />
          {t.nearMe}
        </ChoiceButton>
      )}
    </div>
  );
  // A few saved places as quiet pills, the Saved toggle holding the rest
  const savedPills = idle && places.length > 0 && (
    <div className="flex flex-wrap gap-2 p-1" aria-label={t.places} role="group">
      {places.slice(0, SAVED_SHOWN).map((p) => (
        <button
          key={p.name}
          onClick={() => go({ saved: p })}
          className="btn-quiet flex min-h-11 max-w-full items-center gap-1.5 text-left"
        >
          <Icon name="star" filled className="size-4 shrink-0 text-accent" />
          <span className="min-w-0 break-words">{p.name}</span>
        </button>
      ))}
    </div>
  );
  const offers = idle && inline ? inline.idle : null;
  const hint = !inline && !phone && focused && idle && recent.length === 0 && places.length === 0 ? t.searchHint : "";
  const shown = !idle || offering || why !== "";
  const note = rows.length === 0 && (said !== "" || hint !== "") && (
    <p className="px-2.5 py-2 text-xs text-slate-400">
      {said || hint ? <Hinted text={said || hint} /> : null}
      {said !== "" && saidWhy !== "" && (
        <>
          <br />
          {saidWhy}
        </>
      )}
    </p>
  );
  // Nothing matched: the stops near you are the next step, as in the app,
  // and in an end's search the map as well. A phone has the toggle for the
  // stops near already
  const nearNext = rows.length === 0 && unmatched && (!phone || inline) && (
    <div className="flex flex-wrap gap-2 px-2.5 pb-2">
      {!phone && (
        <button onClick={locate} disabled={locating} className="btn-quiet flex min-h-11 items-center gap-1.5 text-xs">
          <Icon name="near" className="size-4" />
          {t.nearMe}
        </button>
      )}
      {inline && (
        <button
          onClick={() => {
            const onMap = inline.onMap;
            clear();
            onMap();
          }}
          className="btn-quiet flex min-h-11 items-center gap-1.5 text-xs"
        >
          <Icon name="map" className="size-4" />
          {t.chooseOnMap}
        </button>
      )}
    </div>
  );
  // On a phone the field is under the panel, so the panel reads upward from
  // it: each block and each section's rows reversed, its heading kept on top
  let n = 0;
  const numbered = sections.map((s) => ({ ...s, rows: s.rows.map((row) => ({ row, n: n++ })) }));
  const ordered = phone
    ? [...numbered].reverse().map((s) => ({ ...s, rows: [...s.rows].reverse() }))
    : numbered;
  const answersList = rows.length > 0 && (
    <>
      {/* Found results say so to a screen reader, which sees no change
          in the list itself */}
      <p aria-live="polite" className="sr-only">
        {t.foundCount(rows.length)}
      </p>
      <ul id={listId} role="listbox" aria-label={t.foundCount(rows.length)}>
        {ordered.map((s) =>
          s.rows.map(({ row, n }, i) => (
            <Hit
              key={n}
              id={optionId(n)}
              row={row}
              heading={i === 0 && isNamed(s.title) ? s.title : undefined}
              catalog={catalog}
              twins={twins}
              lit={n === cursor}
              onLit={() => setCursor(n)}
              onGo={() => go(row)}
              // A field's offers before anything is typed are only picked
              // from: one of its actions saves the end itself
              star={
                !(inline && idle) && <Star
                  row={row}
                  catalog={catalog}
                  places={places}
                  pinned={pinned}
                  // A field's search picks an end: a pin there would act
                  // on a stop the rider is not opening
                  onPinStop={inline ? undefined : onPinStop}
                  onSave={onSave}
                  picking={inline !== undefined}
                />
              }
            />
          )),
        )}
      </ul>
    </>
  );
  const quietRow = quiet !== "" && (
    <p className="flex items-center gap-1.5 px-2.5 py-2 text-xs text-slate-400">
      <Icon name="info" className="size-4 shrink-0" />
      {quiet}
    </p>
  );
  // From the field outward
  const blocks = [toggles, offers, savedPills, note, nearNext, answersList, quietRow];
  const list = <>{phone ? [...blocks].reverse() : blocks}</>;
  const placeholder =
    kind === "saved" ? t.searchSaved : kind === "recent" ? t.searchRecent : (inline?.placeholder ?? t.findStop);
  const input = (className: string) => (
    <input
      ref={field}
      value={query}
      onFocus={() => setFocused(true)}
      onChange={(e) => {
        setQuery(e.target.value);
        setNear(null);
        setWhy("");
      }}
      onKeyDown={(e) => {
        // The arrows move as the rows are drawn: on a phone the first row
        // is the lowest, next to the field
        const away = phone ? "ArrowUp" : "ArrowDown";
        const back = phone ? "ArrowDown" : "ArrowUp";
        if (e.key === away) setCursor((c) => Math.min(c + 1, rows.length - 1));
        else if (e.key === back) setCursor((c) => Math.max(c - 1, 0));
        else if (e.key === "Enter") go(rows[cursor]);
        else if (e.key === "Escape") clear();
        else return;
        e.preventDefault();
      }}
      placeholder={placeholder}
      role="combobox"
      aria-autocomplete="list"
      aria-expanded={rows.length > 0}
      aria-controls={rows.length > 0 ? listId : undefined}
      aria-activedescendant={cursor >= 0 && cursor < rows.length ? optionId(cursor) : undefined}
      aria-label={inline?.end ? `${inline.end.label}: ${placeholder}` : placeholder}
      autoFocus={inline !== undefined && !phone}
      className={className}
    />
  );
  const nearMe = (
    <button
      onClick={locate}
      disabled={locating}
      title={t.nearMe}
      aria-label={t.nearMe}
      className="absolute right-0 top-1/2 grid size-11 -translate-y-1/2 place-items-center rounded-full text-slate-300 hover:text-accent disabled:text-slate-600"
    >
      <Icon name="near" className="size-4" />
    </button>
  );

  if (phone)
    return (
      <div ref={box} className={inline ? undefined : "relative"}>
        {!inline && (
          <>
            <button
              onClick={() => setOpened(true)}
              className="field-bar flex items-center gap-2 pr-11 text-left text-slate-400"
            >
              <Icon name="search" className="size-4 shrink-0" />
              <span className="truncate">{t.findStop}</span>
            </button>
            {nearMe}
          </>
        )}
        {(inline !== undefined || opened) && (
          <Sheet answers={answers} field={field} onBack={clear} list={list}>
            {inline?.end ? (
              // The end's icon and word lead the field, as they lead its row
              <label
                className={`field flex items-center gap-2 text-base focus-within:ring-2 focus-within:ring-accent/70 ${query === "" ? "" : "pr-11"}`}
              >
                <span className="flex shrink-0 items-center gap-1.5 text-sm text-slate-400">
                  <Icon name={inline.end.icon} className="size-5 shrink-0" />
                  {inline.end.label}
                </span>
                {input("h-full min-w-0 flex-1 bg-transparent outline-none placeholder:text-slate-400")}
              </label>
            ) : (
              input(`field w-full text-base ${query === "" ? "" : "pr-11"}`)
            )}
            {query !== "" && (
              <button
                onClick={() => {
                  setQuery("");
                  field.current?.focus();
                }}
                title={t.clear}
                aria-label={t.clear}
                className="absolute right-0 top-1/2 grid size-11 -translate-y-1/2 place-items-center rounded-full text-slate-400"
              >
                <Icon name="clear" className="size-4" />
              </button>
            )}
          </Sheet>
        )}
      </div>
    );

  return (
    <div ref={box} className="relative">
      {input(inline ? "field py-1.5" : "field-bar pr-11")}
      {!inline && nearMe}
      {query !== "" && (
        <button
          onClick={() => {
            setQuery("");
            field.current?.focus();
          }}
          title={t.clear}
          aria-label={t.clear}
          className={`absolute ${inline ? "right-0" : "right-11"} top-1/2 grid size-11 -translate-y-1/2 place-items-center rounded-full text-slate-400`}
        >
          <Icon name="clear" className="size-4" />
        </button>
      )}
      {shown && (
        <Floating
          anchor={box}
          fill
          gap={4}
          className="panel min-w-72 overflow-y-auto bg-panel p-1 text-sm"
        >
          <div ref={answers}>{list}</div>
        </Floating>
      )}
    </div>
  );
}

/** The search on a phone: the field at the foot of the screen, over the
 *  keyboard, and what it finds in a panel standing on it, as tall as its
 *  content. The map stays in sight under a veil, which a tap closes; the veil
 *  is no control of its own, the Back button is. Focus starts in the field
 *  and returns to what opened the search */
function Sheet({
  answers,
  field,
  onBack,
  list,
  children,
}: {
  answers: RefObject<HTMLDivElement | null>;
  field: RefObject<HTMLInputElement | null>;
  onBack: () => void;
  list: ReactNode;
  children: ReactNode;
}) {
  const shown = useShownPart();
  // Back closes the search, not the site
  useBackCloses(true, onBack);
  // The dialog holds Tab and Escape, or a keyboard user walks out of it
  // without noticing and loses the way back
  useFocusTrap(answers, true, onBack);
  // Before the tap that opened it is over: Safari raises the keyboard only then
  useLayoutEffect(() => {
    const was = document.activeElement;
    field.current?.focus();
    return () => {
      if (was instanceof HTMLElement) was.focus();
    };
  }, [field]);
  return createPortal(
    <div
      ref={answers}
      role="dialog"
      aria-modal
      aria-label={t.findStop}
      className="fixed inset-x-0 z-[45] flex flex-col justify-end px-3 pt-3"
      style={{ top: shown?.top ?? 0, height: shown?.height ?? "100dvh" }}
    >
      <div data-veil aria-hidden onClick={onBack} className="absolute inset-0 bg-plate/65" />
      {/* Reversed, so a list taller than the room opens scrolled to its
          foot, where the field and the best answers are */}
      <div className="panel relative flex min-h-0 flex-col-reverse bg-panel overflow-y-auto overscroll-contain p-1.5 text-sm">
        <div>{list}</div>
      </div>
      {/* An opaque strip from the panel to the foot: the tab bar and the
          panel under the veil showed through the field and between it and
          Back as two overlaid controls */}
      <div data-field-row className="relative -mx-3 flex items-center gap-2 bg-plate px-3 pt-2 pb-3">
        <button onClick={onBack} title={t.back} aria-label={t.back} className="fab size-11 text-slate-300">
          <Icon name="left" />
        </button>
        <div className="relative min-w-0 flex-1">{children}</div>
      </div>
    </div>,
    document.body,
  );
}

/** A note, its mention of Stops near me drawn with that control's arrow: on
 *  a wide page the control is the arrow alone, in the field */
function Hinted({ text }: { text: string }) {
  const at = text.indexOf(t.nearMe);
  if (at < 0) return text;
  return (
    <>
      {text.slice(0, at)}
      <span className="whitespace-nowrap">
        <Icon name="near" className="mr-0.5 inline size-3.5 align-[-2px]" />
        {t.nearMe}
      </span>
      {text.slice(at + t.nearMe.length)}
    </>
  );
}

/** What a row picks: its name, and where it is or how far */
function named(row: Row, catalog: Catalog) {
  if ("saved" in row) return { ...row.saved, where: "" };
  if ("place" in row) return row.place;
  return {
    ...catalog.stops[row.stop]!,
    where: row.away === undefined ? "" : t.away(Math.round(row.away)),
  };
}

function Hit({
  id,
  row,
  heading,
  catalog,
  twins,
  lit,
  onLit,
  onGo,
  star,
}: {
  /** As the field's active descendant names it */
  id: string;
  row: Row;
  heading: string | undefined;
  catalog: Catalog;
  /** Stop names more than one stop has */
  twins: Set<string>;
  /** Under the keyboard's cursor or the pointer */
  lit: boolean;
  onLit: () => void;
  onGo: () => void;
  star: ReactNode;
}) {
  const it = named(row, catalog);
  // A stop's row is the same wherever it shows, as in the app: its name, its
  // distance when it has one, and its routes
  const routes =
    "stop" in row
      ? catalog.stops[row.stop]!.routes
          .flatMap((r) => catalog.routes[r] ?? [])
          .slice(0, SHOWN_ROUTES)
      : [];
  // A stop's code is a muted tag after its name, and only where another stop
  // has the same name: elsewhere it tells the rider nothing
  const title = "stop" in row ? stopTitle(catalog.stops[row.stop]!) : null;
  const code = title && twins.has(title.name) ? title.code : "";
  return (
    // The row's own button is the option, selected while it is the one Enter
    // picks; its pin or star beside it stays a button of its own, which an
    // option's children would not
    <li role="presentation">
      {heading !== undefined && (
        <p className="px-2.5 pb-0.5 pt-1.5 text-xs font-medium text-slate-400">{heading}</p>
      )}
      <div
        onMouseEnter={onLit}
        className={`flex items-center rounded-control ${lit ? "bg-accent/15" : ""}`}
      >
        <button
          onClick={onGo}
          id={id}
          role="option"
          aria-selected={lit}
          data-hit={it.name}
          // Flex items: as inline text, name and address had no
          // break between them and ran out under the star
          className={`flex min-w-0 flex-1 flex-wrap items-center gap-x-2 px-2.5 py-1.5 text-left text-sm ${
            lit ? "text-accent" : "text-slate-300"
          }`}
        >
          <span className="min-w-0 break-words">{title?.name ?? it.name}</span>
          {code && (
            <span className="rounded-full bg-raised/70 px-2 py-0.5 text-xs text-slate-400">
              <span className="sr-only">{t.stopCode} </span>
              {code}
            </span>
          )}
          {it.where && <span className="text-xs text-slate-400">{it.where}</span>}
          {routes.length > 0 && (
            <span className="flex flex-wrap gap-1">
              {routes.map((r) => (
                <RouteBadge key={r.id} route={r} className="px-1.5 text-xs" />
              ))}
            </span>
          )}
        </button>
        {star}
      </div>
    </li>
  );
}

/** Beside a stop, a pushpin pins it, unless the search is `picking` an end;
 *  beside a place, a star saves it, or marks it saved */
function Star({
  row,
  catalog,
  places,
  pinned,
  onPinStop,
  onSave,
  picking,
}: { row: Row } & Pick<Props, "catalog" | "places" | "onPinStop" | "onSave"> & {
    pinned: number[];
    picking: boolean;
  }) {
  const it = named(row, catalog);
  if ("stop" in row && picking) return null;
  if ("stop" in row && onPinStop) {
    const on = pinned.includes(row.stop);
    return (
      <button
        onClick={() => onPinStop(row.stop)}
        aria-label={on ? t.unpin : t.pin}
        title={on ? t.unpin : t.pin}
        className={`grid size-11 shrink-0 place-items-center ${on ? "text-accent" : "text-slate-400 hover:text-accent"}`}
      >
        {/* The pushpin of the stop card and the app: a star saves a place */}
        <Icon name="pin" filled={on} className="size-4" />
      </button>
    );
  }
  if ("saved" in row || places.some((p) => samePlace(it, p)))
    return (
      <span title={t.savedToggle} className="grid size-11 shrink-0 place-items-center text-accent">
        <Icon name="star" filled className="size-4" />
      </span>
    );
  return (
    <button
      onClick={() => onSave(it.name, it.lat, it.lon)}
      aria-label={t.savePlace}
      title={t.savePlace}
      className="grid size-11 shrink-0 place-items-center text-slate-400 hover:text-accent"
    >
      <Icon name="star" className="size-4" />
    </button>
  );
}
