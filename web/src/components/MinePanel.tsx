import { useState, type ReactNode } from "react";
import { t } from "../lib/i18n";
import { shownSet } from "../lib/lines";
import { usePhone } from "../lib/screen";
import type { Arrival, Catalog, Place, RouteSet } from "../lib/types";
import { Remove } from "./Cross";
import { Icon } from "./Icon";
import { SET_NAME_MAX } from "./LinesPanel";
import { SavedPanel } from "./SavedPanel";
import { Timetable } from "./Timetable";
import { ScrollCue } from "./ScrollCue";

/** Which of the account's lists is shown, or the account itself */
export type MineSection = "stops" | "places" | "sets" | "account";

/** Everything that is the account's own: the pinned stops with what is due
 * there, the saved places and the route sets, one at a time under a switch,
 * with the account itself behind a button beside it. */
export function MinePanel(p: {
  catalog: Catalog;
  arrivals: Record<string, Arrival[]>;
  pins: number[];
  onPins: (next: number[]) => void;
  onStop: (i: number) => void;
  /** The routes picked, by id */
  watching: Set<string>;
  onToggle: (id: string) => void;
  onRoute: (i: number) => void;
  places: Place[];
  onPlaces: (next: Place[]) => void;
  onPlace: (place: Place) => void;
  sets: RouteSet[];
  active: string | null;
  onActivate: (set: RouteSet) => void;
  onRename: (set: RouteSet, name: string) => Promise<void>;
  onDelete: (set: RouteSet) => Promise<void>;
  username: string;
  /** What the account button opens into */
  account: ReactNode;
  /** Held by the page, so the panel reopens on the list it was left on */
  section: MineSection;
  onSection: (next: MineSection) => void;
}) {
  const account = p.section === "account";
  const phone = usePhone();
  const lists = (
      <div className="flex flex-wrap items-center gap-1.5">
        {SWITCH.map(([section, label]) => (
          <button
            key={section}
            onClick={() => p.onSection(section)}
            aria-pressed={p.section === section}
            className={`h-11 rounded-full px-3 text-sm ${
              p.section === section ? "bg-accent/15 text-accent" : "text-slate-300 hover:bg-raised/70"
            }`}
          >
            {t[label]}
          </button>
        ))}
        {/* One button for the account and its settings, which share a page:
            a gear and the account's name both lit for it read as two. Named,
            since riders found a bare gear late */}
        <button
          onClick={() => p.onSection(account ? "stops" : "account")}
          aria-pressed={account}
          aria-label={`${t.settings} - ${p.username}`}
          title={`${t.settings} - ${p.username}`}
          className={`ml-auto flex h-11 shrink-0 items-center gap-1.5 rounded-full px-3 text-sm ${
            account ? "bg-accent/15 text-accent" : "text-slate-300 hover:bg-raised/70"
          }`}
        >
          <Icon name="gear" className="size-5" />
          {t.settings}
        </button>
      </div>
  );
  // At the foot on a phone, within the thumb's reach, with the list above it
  return (
    <div className="flex min-h-0 flex-col gap-3">
      {!phone && lists}
      <div className="min-h-0 overflow-y-auto overscroll-contain">
      {p.section === "stops" && (
        <Timetable
          catalog={p.catalog}
          stops={p.pins}
          arrivals={p.arrivals}
          onPins={p.onPins}
          onStop={p.onStop}
          watching={p.watching}
          onToggle={p.onToggle}
          onRoute={p.onRoute}
        />
      )}
      {p.section === "places" && (
        <SavedPanel places={p.places} onPlaces={p.onPlaces} onPlace={p.onPlace} />
      )}
      {p.section === "sets" && (
        <SetList
          sets={p.sets}
          active={p.active}
          watching={p.watching}
          onActivate={p.onActivate}
          onRename={p.onRename}
          onDelete={p.onDelete}
        />
      )}
      {account && p.account}
      <ScrollCue />
      </div>
      {phone && lists}
    </div>
  );
}

const SWITCH = [
  ["stops", "mineStops"],
  ["places", "minePlaces"],
  ["sets", "sets"],
] as const;

/** A set is chosen here, renamed or deleted; what it holds is changed where
 * routes are watched */
function SetList({
  sets,
  active,
  watching,
  onActivate,
  onRename,
  onDelete,
}: {
  sets: RouteSet[];
  active: string | null;
  watching: Set<string>;
  onActivate: (set: RouteSet) => void;
  onRename: (set: RouteSet, name: string) => Promise<void>;
  onDelete: (set: RouteSet) => Promise<void>;
}) {
  const [error, setError] = useState("");
  const [confirmId, setConfirmId] = useState<string | null>(null);
  /** The set being renamed, and the name typed so far */
  const [naming, setNaming] = useState<{ id: string; name: string } | null>(null);
  const failed = (err: unknown) => setError(err instanceof Error ? err.message : t.failed);
  if (sets.length === 0) return <p className="text-sm text-slate-400">{t.noSets}</p>;
  // The set the Lines toolbar names, marked as it is there: edited once the
  // lines watched differ, so this list never calls a set active that the map
  // no longer shows
  const { set: shown, edited } = shownSet(sets, active, watching);
  return (
    <>
      <ul className="space-y-1">
        {sets.map((s) =>
          s.id === naming?.id ? (
            <li key={s.id}>
              <form
                className="flex gap-1"
                onSubmit={(e) => {
                  e.preventDefault();
                  const name = naming.name.trim();
                  setNaming(null);
                  setError("");
                  if (name && name !== s.name) onRename(s, name).catch(failed);
                }}
              >
                <input
                  autoFocus
                  value={naming.name}
                  maxLength={SET_NAME_MAX}
                  onChange={(e) => setNaming({ id: s.id, name: e.target.value })}
                  onKeyDown={(e) => e.key === "Escape" && setNaming(null)}
                  aria-label={t.renameSetNamed(s.name)}
                  // Inset: the list scrolls, and its edge would clip a ring
                  // drawn outside the field
                  className="field min-w-0 flex-1 py-1.5 focus:ring-inset"
                />
                <button className="btn-quiet px-3 py-0" title={t.keepName}>
                  {t.save}
                </button>
              </form>
            </li>
          ) : s.id === confirmId ? (
            <li key={s.id} className="flex items-center gap-1">
              <span className="min-w-0 flex-1 truncate px-2 text-sm text-slate-300">{s.name}</span>
              <button
                onClick={() => {
                  setConfirmId(null);
                  setError("");
                  onDelete(s).catch(failed);
                }}
                className="rounded-control bg-rose-500/15 px-2 py-1.5 text-xs text-rose-300 hover:bg-rose-500/25"
              >
                {t.deleteSet}
              </button>
              <button
                onClick={() => setConfirmId(null)}
                className="rounded-control px-2 py-1.5 text-xs text-slate-400 hover:bg-raised/70"
              >
                {t.cancel}
              </button>
            </li>
          ) : (
          <li key={s.id} className="flex items-center gap-1">
            <button
              onClick={() => onActivate(s)}
              aria-pressed={s.id === shown?.id}
              aria-label={`${s.name}, ${s.routes.length}${s.id === shown?.id ? `, ${edited ? t.setChanged : t.activeSet}` : ""}`}
              className={`min-w-0 flex-1 truncate rounded-md px-2 py-1.5 text-left text-sm ${
                s.id === shown?.id ? "bg-accent/15 text-accent" : "text-slate-300 hover:bg-raised/70"
              }`}
            >
              {s.name}
              <span className="ml-2 text-xs text-slate-400">{s.routes.length}</span>
              {s.id === shown?.id &&
                (edited ? (
                  <span className="ml-2 inline-flex items-center gap-1 align-middle text-xs text-slate-400">
                    <Icon name="edit" className="size-3.5" />
                    {t.setChanged}
                  </span>
                ) : (
                  <span className="ml-2 text-xs text-accent">{t.activeSet}</span>
                ))}
            </button>
            <button
              onClick={() => setNaming({ id: s.id, name: s.name })}
              aria-label={t.renameSetNamed(s.name)}
              title={t.renameSetNamed(s.name)}
              className="grid size-11 shrink-0 place-items-center rounded-control text-slate-400 transition-colors hover:bg-raised/70 hover:text-slate-200"
            >
              <Icon name="edit" className="size-4" />
            </button>
            <Remove title={t.deleteSetNamed(s.name)} onClick={() => setConfirmId(s.id)} />
          </li>
          ),
        )}
      </ul>
      {error && <p className="mt-1 text-xs text-rose-400">{error}</p>}
    </>
  );
}
