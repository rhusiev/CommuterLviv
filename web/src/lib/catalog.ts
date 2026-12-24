import { useMemo } from "react";

import { metres } from "./geo";
import { t } from "./i18n";
import type { Catalog, Stop } from "./types";

/** The furthest a stop names a point by being near it, about four minutes'
 *  walk. Chosen, not derived */
const NAMES_NEAR_M = 300;

/** Within this, a point is that stop, not merely near it */
const AT_STOP_M = 50;


/** Feed id to position in the catalog. Everything but storage addresses a route
 * or a stop by position; only what is stored is an id. */
export const useIndex = (items: { id: string }[] | undefined) =>
  useMemo(
    () => new Map((items ?? []).map((x, i) => [x.id, i] as const)),
    [items],
  );

/** Stored ids back to positions. One the city has dropped since does not
 * resolve, and is left out. */
export const usePositions = (
  index: Map<string, number>,
  ids: Iterable<string>,
) =>
  useMemo(
    () =>
      [...ids]
        .map((id) => index.get(id))
        .filter((i): i is number => i !== undefined),
    [ids, index],
  );

/** A stop's name, or none for a position this catalog lacks: the server sends
 * -1 for a stop missing from it, and a newer catalog may be longer */
export const stopName = (catalog: Catalog, i: number) =>
  catalog.stops[i]?.name ?? "";

/** The city writes most stops' codes into their names too, "ТРЦ Кінг Кросс
 * (320)", and some stops' codes only there */
const CODE_IN_NAME = /\s*\(([\d-]+)\)$/;

/** The feed pads its codes with zeros the names do not: "0074-01" for "74-01" */
const PADDING = /^0+(?=\d)/;

/** A stop's name and code for where both are shown, the code said once and as
 * the names say it. The name's own code comes first: the feed's disagrees with
 * it for a few stops, "Площа Франка (311)" coded 0280 */
export const stopTitle = (s: Stop) => {
  const inName = CODE_IN_NAME.exec(s.name);
  if (!inName) return { name: s.name, code: s.code.replace(PADDING, "") };
  return { name: s.name.slice(0, inName.index), code: inName[1]! };
};

/** The stop nearest `at`, if one is within `NAMES_NEAR_M` */
function nearestStop(catalog: Catalog, at: { lat: number; lon: number }): Stop | null {
  let best: Stop | null = null;
  let bestM = NAMES_NEAR_M;
  for (const s of catalog.stops) {
    const away = metres(at, s);
    if (away <= bestM) [best, bestM] = [s, away];
  }
  return best;
}

/** What to call a point nothing named: the stop it is at, the stop it is
 *  near, else a point on the map, as the phone calls it */
export function pointLabel(catalog: Catalog, at: { lat: number; lon: number }): string {
  const stop = nearestStop(catalog, at);
  if (stop && metres(at, stop) <= AT_STOP_M) return stopTitle(stop).name;
  if (stop) return t.nearStop(stopTitle(stop).name);
  return t.pointOnMap;
}

/** Metres: past this no stop names a point, as for the stops near me */
const FARTHEST_NAMING_M = 2000;

/** `pointLabel`, and past `NAMES_NEAR_M` how far the nearest stop is, "650 m
 *  from Opera", so a point is "a point on the map" only far from every stop:
 *  the app's `placeLabel`. For a journey's end and a point held */
export function placeLabel(catalog: Catalog, at: { lat: number; lon: number }): string {
  const label = pointLabel(catalog, at);
  if (label !== t.pointOnMap) return label;
  let best: Stop | null = null;
  let bestM = FARTHEST_NAMING_M;
  for (const s of catalog.stops) {
    const away = metres(at, s);
    if (away <= bestM) [best, bestM] = [s, away];
  }
  return best ? t.awayFrom(t.away(bestM), stopTitle(best).name) : label;
}

/** The name of the stop `at` stands at, or "" away from every stop: what a
 *  place saved there is first proposed to be called */
export function stopNameAt(catalog: Catalog, at: { lat: number; lon: number }): string {
  const stop = nearestStop(catalog, at);
  return stop && metres(at, stop) <= AT_STOP_M ? stopTitle(stop).name : "";
}
