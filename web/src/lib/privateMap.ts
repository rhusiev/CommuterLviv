/** MapLibre from the downloaded pack, with no request leaving the device: a
 * style JSON from the pack with every source's tiles rewritten to `pack://`,
 * its sprite to `pack://sprites/base` and its glyphs to `packglyphs://`, and
 * the two protocol handlers answering those URLs from the pack's entries.
 * Kept free of MapLibre itself, so unit tests read it without it. */

import type { StyleSpecification } from "maplibre-gl";
import { heldPack, routeGlyphUrl, routePackUrl, type Pack } from "./mapPack";

const SPRITE_RE = /\/sprites\/base$/;

/** The style as MapLibre draws it from the pack: vector sources read their
 * tiles from `pack://tiles/<source>/{z}/{x}/{y}`, the sprite from
 * `pack://sprites/base` (MapLibre asks it for `base.json` and `base.png`) and
 * the glyphs from `packglyphs://{fontstack}/{range}.pbf`. Anything already
 * pack-shaped stays as it is. */
export function rewriteStyleForPack(style: unknown): StyleSpecification {
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const out = JSON.parse(JSON.stringify(style)) as any;
  for (const src of Object.values<{ type?: string; tiles?: string[]; url?: string }>(
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
    (out.sources ?? {}) as Record<string, any>,
  )) {
    if (src.type !== "vector" || !Array.isArray(src.tiles)) continue;
    let moved = false;
    src.tiles = src.tiles.map((tile) => {
      if (tile.startsWith("pack://")) return tile;
      // The tile origin itself ends in `/tiles`, so the source is the one
      // segment before `{z}`: `…/tiles/tiles/osm-vector/{z}/…` holds the
      // pack key `tiles/osm-vector`
      const match = /\/tiles\/([^/]+)\/\{z\}/.exec(tile);
      if (!match) return tile;
      moved = true;
      return `pack://tiles/${match[1]}/{z}/{x}/{y}`;
    });
    // A TileJSON URL would be the one request left: drop it once the tiles
    // moved, as the pack carries no TileJSON
    if (moved) delete src.url;
  }
  if (typeof out.sprite === "string") {
    if (SPRITE_RE.test(out.sprite)) out.sprite = "pack://sprites/base";
  } else if (Array.isArray(out.sprite)) {
    for (const sprite of out.sprite) {
      if (sprite && typeof sprite.url === "string" && SPRITE_RE.test(sprite.url)) {
        sprite.url = "pack://sprites/base";
      }
    }
  }
  if (typeof out.glyphs === "string") out.glyphs = "packglyphs://{fontstack}/{range}.pbf";
  return out as StyleSpecification;
}

/** The theme's style from the held pack, rewritten for it, or null when no
 * pack is held or it never carried that style. */
export function styleFromPack(themeId: string): StyleSpecification | null {
  const raw = heldPack()?.style(themeId);
  if (!raw) return null;
  return rewriteStyleForPack(raw);
}

type Params = { url: string; type?: string };
/** MapLibre 6 waits for a promise: `(params, abort) => Promise<{data}>`. */
type Answered = Promise<{ data: ArrayBuffer | unknown }>;

const answered = (bytes: Uint8Array | null, url: string, json: boolean): Answered => {
  if (!bytes) return Promise.reject(new Error(`no pack entry for ${url}`));
  // A view of the whole pack: copy, so MapLibre owns exactly these bytes.
  // A sprite index is read with getJSON, which takes the parsed object.
  if (json) {
    return Promise.resolve({
      data: JSON.parse(new TextDecoder().decode(bytes)) as unknown,
    });
  }
  return Promise.resolve({ data: bytes.slice().buffer as ArrayBuffer });
};

/** The `pack://` handler, answering tiles and sprites from `pack`, or from
 * the held pack when none is given (as MapLibre calls it). */
export const packProtocolHandler =
  (pack?: Pack) =>
  (params: Params, _abort?: AbortController): Answered => {
    try {
      const got = pack ?? heldPack();
      const json = /[.]json(?:[?#]|$)/.test(params.url);
      return answered(got ? routePackUrl(params.url, got) : null, params.url, json);
    } catch (err) {
      return Promise.reject(err);
    }
  };

/** The `packglyphs://` handler, answering glyph ranges the same way. */
export const glyphProtocolHandler =
  (pack?: Pack) =>
  (params: Params, _abort?: AbortController): Answered => {
    try {
      const got = pack ?? heldPack();
      return answered(got ? routeGlyphUrl(params.url, got) : null, params.url, false);
    } catch (err) {
      return Promise.reject(err);
    }
  };

/** Both protocols on MapLibre, once: later maps reuse them. */
let registered = false;

export function registerPackProtocols(ml: {
  addProtocol: (
    scheme: string,
    handler: (params: { url: string; type?: string }, abort: AbortController) =>
      Promise<{ data: unknown }>,
  ) => void;
}): void {
  if (registered) return;
  registered = true;
  ml.addProtocol("pack", packProtocolHandler());
  ml.addProtocol("packglyphs", glyphProtocolHandler());
}
