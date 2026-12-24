import { useEffect, useMemo, useRef, useState } from "react";
import type { Origin, Point } from "../components/JourneyPanel";
import { clock } from "./eta";
import { t } from "./i18n";
import { hereOnce, ONE_FIX, type NoFix } from "./position";

const MS_PER_S = 1000;

const ENDS_KEY = "commuterlviv.plannerEnds";

type Ends = { from: Point | null; to: Point | null };

/** The ends held over a reload: switching language reloads the page, and
 *  emptying the planner for it would lose the journey being planned */
function heldEnds(): Ends {
  try {
    const got = JSON.parse(localStorage.getItem(ENDS_KEY) ?? "null") as Ends | null;
    const point = (p: Point | null) =>
      p && Number.isFinite(p.lat) && Number.isFinite(p.lon) ? p : null;
    return { from: point(got?.from ?? null), to: point(got?.to ?? null) };
  } catch {
    return { from: null, to: null };
  }
}

/** The journey planner's two ends and how they are being set. Kept above the
 * planner's panel, which a change of tab hides. `shown` is whether the
 * planner is open, the only time its ends are marked on the map. */
export function usePlanner(shown: boolean, onNoFix: (why: NoFix) => void) {
  const [from, setFrom] = useState<Origin | null>(() => heldEnds().from);
  /** Times got on board, so a fix asked for before it does not move the start */
  const boarded = useRef(0);
  const [to, setTo] = useState<Point | null>(() => heldEnds().to);
  useEffect(() => {
    try {
      // On board is a vehicle of this moment only: a point end is kept
      localStorage.setItem(
        ENDS_KEY,
        JSON.stringify({ from: from && !("veh" in from) ? from : null, to }),
      );
    } catch {
      // the ends simply will not survive a reload
    }
  }, [from, to]);
  /** The planner is to search as soon as both ends are set */
  const [ask, setAsk] = useState(false);
  const [picking, setPicking] = useState<"from" | "to" | null>(null);

  /** Asked separately from the map's own locate button, so a refusal here does
   * not turn the map's dot off */
  const hereFor = (which: "from" | "to") => {
    const asked = boarded.current;
    /** What the end held when asked: chosen since in another way - a stop, a
     *  place, a swap - it stays */
    const held = which === "to" ? to : from;
    if (!navigator.geolocation) return;
    hereOnce(ONE_FIX).then((pos) => {
      // Named with the time of the fix: the end stays where it was taken, and
      // "where I am" read as if it moved along
      const name = t.hereAt(clock(pos.timestamp / MS_PER_S));
      const at = { lat: pos.coords.latitude, lon: pos.coords.longitude, name };
      // A fix asked for before getting on board is no longer the start
      if (which === "to") setTo((was) => (was === held ? at : was));
      else if (asked === boarded.current) setFrom((was) => (was === held ? at : was));
    }, onNoFix);
  };

  const board = (on: Origin) => {
    boarded.current += 1;
    setFrom(on);
  };

  /** On board lasts only while planning: the vehicle goes on without the planner */
  const leave = () => setFrom((was) => (was && "veh" in was ? null : was));

  const setEnd = (which: "from" | "to", at: Point) =>
    which === "from" ? setFrom(at) : setTo(at);

  const swap = () => {
    if (from && "veh" in from) return;
    setFrom(to);
    setTo(from);
  };

  /** The end being picked, at a point tapped on the map */
  const pickAt = (lat: number, lon: number) => {
    if (picking !== null) setEnd(picking, { lat, lon });
    setPicking(null);
  };

  const marks = useMemo(() => {
    const out: { lat: number; lon: number; label: string }[] = [];
    if (!shown) return out;
    if (from && !("veh" in from)) out.push({ ...from, label: "A" });
    if (to) out.push({ ...to, label: "B" });
    return out;
  }, [shown, from, to]);

  return {
    from,
    to,
    setFrom,
    setTo,
    setEnd,
    swap,
    board,
    leave,
    hereFor,
    ask,
    setAsk,
    picking,
    setPicking,
    pickAt,
    marks,
  };
}
