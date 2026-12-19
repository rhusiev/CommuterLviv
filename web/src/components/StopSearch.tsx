import { type ReactNode, useEffect, useEffectEvent, useMemo, useRef, useState } from "react";
import { api } from "../lib/api";
import { metres } from "../lib/geo";
import { MIN_TYPED, score, words } from "../lib/match";
import { matching, samePlace, type Shown } from "../lib/places";
import { heldSearched, holdSearched, type Searched } from "../lib/searched";
import { hereOnce, ONE_FIX, type NoFix } from "../lib/position";
import type { Catalog, Found, Place } from "../lib/types";
import { t } from "../lib/i18n";
import { searchMode } from "../lib/mode";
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
   *  `idle` until something is typed, and asks to be dismissed when done */
  inline?: { placeholder: string; idle: ReactNode; onDismiss: () => void };
  /** A point to list the stops near, as "near me" does for the device; a new
   *  object lists them again */
  around?: { lat: number; lon: number } | null;
};

export function StopSearch({ catalog, onGo, onPlace, onSave, places, pinned = [], onPinStop, inline, around = null }: Props) {
  const [query, setQuery] = useState("");
  const [cursor, setCursor] = useState(0);
  const [near, setNear] = useState<{ stop: number; away: number }[] | null>(null);
  const [found, setFound] = useState<Found[]>([]);
  const [locating, setLocating] = useState(false);
  const [why, setWhy] = useState("");
  // The query the place search last answered, so its silence means no match
  const [answered, setAnswered] = useState("");
  const [searched, setSearched] = useState<Searched[]>(heldSearched);
  // Recent picks are offered only while the field is being used
  const [focused, setFocused] = useState(false);
  const box = useRef<HTMLDivElement>(null);

  const names = useMemo(() => catalog.stops.map((s) => words(s.name)), [catalog]);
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
    if (near !== null || q.length < MIN_TYPED) return;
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
          setWhy(t.noPlaceSearch);
        },
      );
    }, SETTLE);
    return () => {
      clearTimeout(timer);
      stop.abort();
    };
  }, [query, near]);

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
      setWhy("");
      showNear(nearby(around), t.nothingNearHere);
    }
  }

  // A new query or a new list of stops near starts at the top
  const [listed, setListed] = useState({ query, near });
  if (listed.query !== query || listed.near !== near) {
    setListed({ query, near });
    setCursor(0);
  }

  const locate = () => {
    // Tapping again folds the list away: it has no other close, and the
    // input's Escape only works while the field itself has focus
    if (near !== null) {
      setNear(null);
      setWhy("");
      return;
    }
    setQuery("");
    setWhy("");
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

  const dismiss = useEffectEvent(() => inline?.onDismiss());

  useEffect(() => {
    const away = (e: PointerEvent) => {
      if (box.current?.contains(e.target as Node)) return;
      setQuery("");
      setNear(null);
      setWhy("");
      setFocused(false);
      dismiss();
    };
    // On click in the capture phase, not on the press: the results stand in
    // the sheet's flow, so dismissing on the press would collapse the
    // layout before the click lands and the tap would hit whatever moved
    // into its place. By the click's capture the target is already fixed,
    // and a field's own listener cannot exist yet for the click that opened
    // it, so neither mistake can happen
    document.addEventListener("click", away, true);
    return () => document.removeEventListener("click", away, true);
  }, []);

  const idle = near === null && query.trim() === "";
  const recent: Row[] = searched.flatMap((s): Row[] => {
    if (!("stop" in s)) return [{ place: { ...s, where: "", kind: null } }];
    const i = catalog.stops.findIndex((x) => x.id === s.stop);
    return i < 0 ? [] : [{ stop: i }];
  });
  const sections: Section[] = (
    idle
      ? [{ title: t.recentSearches, rows: focused ? recent : [] }]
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
  const unmatched = near === null && query.trim().length >= MIN_TYPED && answered === query.trim();
  // No stop matched is said first, with a failed place search under it: the
  // failure alone would read as "no such stop" when it is only the places
  // service that is down
  const short =
    near === null && query.trim().length > 0 && words(query).join("").length < MIN_TYPED;
  const said = unmatched
    ? why
      ? t.noStopFound
      : t.nothingFound
    : short
      ? t.searchHint
      : why;
  const saidWhy = unmatched ? why : "";
  // Named only once the list holds more than one kind of thing, except the
  // recent picks, which are named even alone: unlabelled, they read as
  // suggestions the typed text produced
  const headings = new Map<number, string>();
  let at = 0;
  for (const s of sections) {
    if (sections.length > 1 || s.title === t.recentSearches) headings.set(at, s.title);
    at += s.rows.length;
  }

  const clear = () => {
    setQuery("");
    setNear(null);
    setFound([]);
    setWhy("");
    setFocused(false);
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

  return (
    <div ref={box} className="relative">
      <input
        value={query}
        onFocus={() => {
          setFocused(true);
          // The offers stand in the sheet under the field, not over it: an
          // overlay below the field is clipped by the sheet's own bounds
          if (inline) box.current?.scrollIntoView({ block: "nearest" });
        }}
        onChange={(e) => {
          setQuery(e.target.value);
          setNear(null);
          setWhy("");
        }}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown") setCursor((c) => Math.min(c + 1, rows.length - 1));
          else if (e.key === "ArrowUp") setCursor((c) => Math.max(c - 1, 0));
          else if (e.key === "Enter") go(rows[cursor]);
          else if (e.key === "Escape") clear();
          else return;
          e.preventDefault();
        }}
        placeholder={inline?.placeholder ?? t.findStop}
        aria-label={inline?.placeholder ?? t.findStop}
        autoFocus={inline !== undefined}
        className={inline ? "field w-full py-1.5" : "field-bar py-2.5 pr-10"}
      />
      {!inline && (
        <button
          onClick={locate}
          disabled={locating}
          title={t.nearMe}
          aria-label={t.nearMe}
          className="absolute right-1 top-1/2 grid size-8 -translate-y-1/2 place-items-center rounded-full text-sm text-slate-300 hover:text-accent disabled:text-slate-600"
        >
          ◎
        </button>
      )}
      {inline && query.trim() === "" && (
        <div className="panel mt-1 max-h-[calc(100dvh-9rem)] overflow-y-auto p-1 text-sm">
          {/* The recent picks head the field's own offers, as in the bar */}
          {near === null && recent.length > 0 && (
            <>
              <p className="px-2.5 pb-0.5 pt-1.5 text-xs uppercase tracking-wide text-slate-400">
                {t.recentSearches}
              </p>
              {recent.map((row, n) => (
                <button
                  key={n}
                  onClick={() => go(row)}
                  className="flex w-full items-center gap-2 rounded-control px-2.5 py-1.5 text-left text-slate-300 hover:bg-raised/70"
                >
                  <span className="min-w-0 truncate">
                    {"stop" in row ? catalog.stops[row.stop]!.name : "place" in row ? row.place.name : ""}
                  </span>
                  {"stop" in row &&
                    catalog.stops[row.stop]!.routes
                      .flatMap((r) => catalog.routes[r] ?? [])
                      .slice(0, SHOWN_ROUTES)
                      .map((r) => (
                        <RouteBadge key={r.id} route={r} className="shrink-0 px-1.5 text-xs" />
                      ))}
                </button>
              ))}
            </>
          )}
          {inline.idle}
        </div>
      )}
      {!inline && focused && idle && recent.length === 0 && (
        <p className="panel absolute inset-x-0 top-full z-30 mt-2 px-3 py-2 text-xs text-slate-400">
          {t.searchHint}
        </p>
      )}
      {said !== "" && rows.length === 0 && (
        <p className={`panel px-3 py-2 text-xs text-slate-400 ${inline ? "mt-1" : "absolute inset-x-0 top-full z-30 mt-2"}`}>
          {said}
          {saidWhy !== "" && (
            <>
              <br />
              {saidWhy}
            </>
          )}
        </p>
      )}
      {rows.length > 0 && !(inline && idle) && (
        // Down to the tab bar, as the panels are; past that the list scrolls.
        // In a field it stands in the sheet's flow instead of over it, so the
        // sheet's own bounds cannot clip its tail
        <ul className={`panel max-h-[calc(100dvh-9rem)] overflow-y-auto p-1 ${inline ? "mt-1" : "absolute inset-x-0 top-full z-30 mt-2"}`}>
          {rows.map((row, n) => {
            const heading = headings.get(n);
            const it = "saved" in row
              ? { ...row.saved, where: "" }
              : "stop" in row
              ? {
                  ...catalog.stops[row.stop]!,
                  where: row.away === undefined ? "" : t.away(Math.round(row.away)),
                }
              : row.place;
            const routes =
              "stop" in row && row.away === undefined
                ? catalog.stops[row.stop]!.routes
                    .flatMap((r) => catalog.routes[r] ?? [])
                    .slice(0, SHOWN_ROUTES)
                : [];
            return (
              <li key={n}>
                {heading !== undefined && (
                  <p className="px-2.5 pb-0.5 pt-1.5 text-xs uppercase tracking-wide text-slate-400">
                    {heading}
                  </p>
                )}
                <div
                  onMouseEnter={() => setCursor(n)}
                  className={`flex items-center rounded-control ${
                    n === cursor ? "bg-accent/15" : ""
                  }`}
                >
                  <button
                    onClick={() => go(row)}
                    data-hit={it.name}
                    // Flex items: as inline text, name and address had no
                    // break between them and ran out under the star
                    className={`flex min-w-0 flex-1 flex-wrap items-baseline gap-x-2 px-2.5 py-1.5 text-left text-sm ${
                      n === cursor ? "text-accent" : "text-slate-300"
                    }`}
                  >
                    <span className="min-w-0 break-words">{it.name}</span>
                    <span className="text-xs text-slate-400">{it.where}</span>
                    {routes.length > 0 && (
                      <span className="flex flex-wrap gap-1">
                        {routes.map((r) => (
                          <RouteBadge key={r.id} route={r} className="px-1.5 text-xs" />
                        ))}
                      </span>
                    )}
                  </button>
                  {"stop" in row && onPinStop ? (
                    <button
                      onClick={() => onPinStop(row.stop)}
                      aria-label={pinned.includes(row.stop) ? t.unpin : t.pin}
                      title={pinned.includes(row.stop) ? t.unpin : t.pin}
                      className={`shrink-0 px-2 py-1.5 text-sm ${pinned.includes(row.stop) ? "text-accent" : "text-slate-400 hover:text-accent"}`}
                    >
                      {pinned.includes(row.stop) ? "★" : "☆"}
                    </button>
                  ) : "saved" in row || places.some((p) => samePlace(it, p)) ? (
                    <span className="shrink-0 px-2 py-1.5 text-sm text-accent">★</span>
                  ) : (
                    <button
                      onClick={() => onSave(it.name, it.lat, it.lon)}
                      aria-label={t.savePlace}
                      title={t.savePlace}
                      className="shrink-0 px-2 py-1.5 text-sm text-slate-400 hover:text-accent"
                    >
                      ☆
                    </button>
                  )}
                </div>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
