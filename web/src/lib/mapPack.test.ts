/** The pack reader against a synthetic buffer, the style rewritten for the
 * pack, and the two protocol handlers answering from it. No MapLibre and no
 * device here: the buffer is built the way `commuterlviv/map_pack.py` lays it
 * out, and the handlers are called directly. */

import { beforeEach, describe, expect, test } from "vitest";

import {
  parsePackBuffer,
  routeGlyphUrl,
  routePackUrl,
  setHeldForTests,
  type Pack,
} from "./mapPack";
import {
  glyphProtocolHandler,
  packProtocolHandler,
  rewriteStyleForPack,
  styleFromPack,
} from "./privateMap";

const enc = new TextEncoder();
const pad = (n: number) => (8 - (n % 8)) % 8;

/** A pack file holding `entries`, laid out as the builder lays them: magic,
 * manifest length, manifest JSON, then each entry at an 8-byte aligned
 * offset, with the offsets fixed-pointed until the manifest stops moving. */
function buildPack(entries: Record<string, Uint8Array>): ArrayBuffer {
  const keys = Object.keys(entries).sort();
  const head = 11;
  let table: Record<string, [number, number]> = {};
  let raw = enc.encode(JSON.stringify({ v: 1, built: 1723, entries: table }));
  for (let i = 0; i < 20; i++) {
    const next = enc.encode(JSON.stringify({ v: 1, built: 1723, entries: table }));
    if (i > 0 && next.length === raw.length) {
      raw = next;
      break;
    }
    raw = next;
    let at = head + raw.length + pad(head + raw.length);
    table = {};
    for (const key of keys) {
      table[key] = [at, entries[key]!.length];
      at += entries[key]!.length + pad(entries[key]!.length);
    }
  }
  // `raw` holds the fixed-pointed manifest, whose offsets already match the
  // layout below: the entries test reads every byte back, so a drift fails
  // loudly there rather than here
  const manifest = raw;
  let total = head + manifest.length + pad(head + manifest.length);
  for (const key of keys) total += entries[key]!.length + pad(entries[key]!.length);
  const out = new Uint8Array(total);
  out.set(enc.encode("CLVMP1\n"), 0);
  new DataView(out.buffer).setUint32(7, manifest.length);
  out.set(manifest, head);
  let at = head + manifest.length + pad(head + manifest.length);
  for (const key of keys) {
    out.set(entries[key]!, at);
    at += entries[key]!.length + pad(entries[key]!.length);
  }
  return out.buffer;
}

/** A pack file with `manifest` as its whole manifest, for refused packs. */
function rawPack(manifest: unknown): ArrayBuffer {
  const raw = enc.encode(JSON.stringify(manifest));
  const out = new Uint8Array(11 + raw.length);
  out.set(enc.encode("CLVMP1\n"), 0);
  new DataView(out.buffer).setUint32(7, raw.length);
  out.set(raw, 11);
  return out.buffer;
}

const STYLE = {
  version: 8,
  glyphs: "https://tiles.example/tiles/assets/glyphs/{fontstack}/{range}.pbf?v=9",
  sprite: [{ id: "base", url: "https://tiles.example/tiles/assets/sprites/base" }],
  sources: {
    "versatiles-shortbread": {
      type: "vector",
      tiles: ["https://tiles.example/tiles/tiles/osm-vector/{z}/{x}/{y}?v=9"],
      minzoom: 0,
      maxzoom: 14,
    },
    "versatiles-landcover": {
      type: "vector",
      tiles: ["https://tiles.example/tiles/tiles/landcover-vector/{z}/{x}/{y}?v=9"],
      minzoom: 0,
      maxzoom: 10,
    },
  },
  layers: [{ id: "background", type: "background" }],
};

function entries(): Record<string, Uint8Array> {
  return {
    "tiles/osm-vector/1/0/0": enc.encode("tile-osm"),
    "tiles/landcover-vector/0/0/0": enc.encode("tile-land"),
    "assets/styles/colorful/style.json": enc.encode(JSON.stringify(STYLE)),
    "assets/sprites/base.json": enc.encode('{"icon":{}}'),
    "assets/sprites/base.png": enc.encode("png"),
    "assets/glyphs/noto_sans_regular/0-255.pbf": enc.encode("glyphs"),
  };
}

beforeEach(() => setHeldForTests(null));

describe("pack reader", () => {
  test("reads back every entry at aligned offsets", () => {
    const pack = parsePackBuffer(buildPack(entries()), '"tag"');
    expect(pack.tag).toBe('"tag"');
    expect(pack.built).toBe(1723);
    expect(pack.size).toBeGreaterThan(100);
    for (const [key, body] of Object.entries(entries())) {
      expect(pack.has(key)).toBe(true);
      expect(pack.entry(key)).toEqual(body);
      const [offset] = pack.manifest.entries[key]!;
      expect(offset % 8).toBe(0);
    }
    expect(pack.has("tiles/osm-vector/9/9/9")).toBe(false);
    expect(pack.entry("tiles/osm-vector/9/9/9")).toBeNull();
  });

  test("answers tiles, styles, sprites and glyphs by name", () => {
    const pack = parsePackBuffer(buildPack(entries()));
    expect(pack.tile("osm-vector", 1, 0, 0)).toEqual(enc.encode("tile-osm"));
    expect(pack.tile("landcover-vector", 0, 0, 0)).toEqual(enc.encode("tile-land"));
    expect(pack.tile("osm-vector", 9, 9, 9)).toBeNull();
    expect(pack.style("colorful")).toEqual(STYLE);
    expect(pack.style("natural")).toBeNull();
    expect(pack.sprite("base.json")).toEqual(enc.encode('{"icon":{}}'));
    expect(pack.sprite("base.png")).toEqual(enc.encode("png"));
    expect(pack.sprite("missing.png")).toBeNull();
    expect(pack.glyph("noto_sans_regular", "0-255")).toEqual(enc.encode("glyphs"));
    expect(pack.glyph("noto_sans_regular", "256-511")).toBeNull();
  });

  test("a garbled style reads as null, not a throw", () => {
    const pack = parsePackBuffer(buildPack({ "assets/styles/gray/style.json": enc.encode("{no") }));
    expect(pack.style("gray")).toBeNull();
  });

  test("refuses what is no pack this build reads", () => {
    expect(() => parsePackBuffer(enc.encode("not a pack").buffer as ArrayBuffer)).toThrow(/not a map pack/);
    expect(() => parsePackBuffer(rawPack({ v: 2, built: 1, entries: {} }))).toThrow(/v2/);
    expect(() => parsePackBuffer(rawPack({ v: 1, built: 1 }))).toThrow(/v1/);
  });
});

describe("style rewritten for the pack", () => {
  test("moves both sources, the sprite and the glyphs, leaving layers", () => {
    const rewritten = rewriteStyleForPack(STYLE);
    const sources = rewritten.sources as Record<string, { tiles?: string[] }>;
    expect(sources["versatiles-shortbread"]!.tiles).toEqual(["pack://tiles/osm-vector/{z}/{x}/{y}"]);
    expect(sources["versatiles-landcover"]!.tiles).toEqual(["pack://tiles/landcover-vector/{z}/{x}/{y}"]);
    expect(rewritten.sprite).toEqual([{ id: "base", url: "pack://sprites/base" }]);
    expect(rewritten.glyphs).toBe("packglyphs://{fontstack}/{range}.pbf");
    expect(rewritten.layers).toEqual(STYLE.layers);
  });

  test("reads a plain string sprite, and leaves a pack style alone", () => {
    const plain = { ...STYLE, sprite: "https://tiles.example/tiles/assets/sprites/base" };
    expect(rewriteStyleForPack(plain).sprite).toBe("pack://sprites/base");
    const once = rewriteStyleForPack(STYLE);
    expect(rewriteStyleForPack(once)).toEqual(once);
  });

  test("leaves non-vector sources and foreign tiles where they are", () => {
    const mixed = {
      ...STYLE,
      sources: {
        ...STYLE.sources,
        hillshade: { type: "raster", tiles: ["https://elsewhere.example/hill/{z}/{x}/{y}"] },
      },
    };
    const sources = rewriteStyleForPack(mixed).sources as Record<string, { tiles?: string[] }>;
    expect(sources["hillshade"]!.tiles).toEqual(["https://elsewhere.example/hill/{z}/{x}/{y}"]);
  });
});

describe("protocol handlers", () => {
  function answered(
    handler: (params: { url: string }, reply: (err: Error | null, result?: { data: ArrayBuffer }) => void) => void,
    url: string,
  ): Uint8Array {
    let data: Uint8Array | null = null;
    let failure: Error | null = null;
    handler({ url }, (err, result) => {
      failure = err;
      data = result ? new Uint8Array(result.data) : null;
    });
    if (failure) throw failure;
    return data!;
  }

  test("the pack handler answers tiles and sprites", () => {
    const pack = parsePackBuffer(buildPack(entries()));
    const handle = packProtocolHandler(pack);
    expect(answered(handle, "pack://tiles/osm-vector/1/0/0")).toEqual(enc.encode("tile-osm"));
    expect(answered(handle, "pack://tiles/landcover-vector/0/0/0")).toEqual(enc.encode("tile-land"));
    expect(answered(handle, "pack://sprites/base.json")).toEqual(enc.encode('{"icon":{}}'));
    expect(answered(handle, "pack://sprites/base.png")).toEqual(enc.encode("png"));
    // The pack holds no @2x sprite JSON: a dense screen reads the plain one
    expect(answered(handle, "pack://sprites/base@2x.json")).toEqual(enc.encode('{"icon":{}}'));
  });

  test("the glyph handler answers ranges, with or without the suffix", () => {
    const pack = parsePackBuffer(buildPack(entries()));
    const handle = glyphProtocolHandler(pack);
    expect(answered(handle, "packglyphs://noto_sans_regular/0-255.pbf")).toEqual(enc.encode("glyphs"));
    expect(answered(handle, "packglyphs://noto_sans_regular/0-255")).toEqual(enc.encode("glyphs"));
  });

  test("unknown keys fail the request, rather than hanging the map", () => {
    const pack = parsePackBuffer(buildPack(entries()));
    for (const [handle, url] of [
      [packProtocolHandler(pack), "pack://tiles/osm-vector/9/9/9"],
      [packProtocolHandler(pack), "pack://sprites/missing.png"],
      [packProtocolHandler(pack), "https://tiles.example/tiles/tiles/osm-vector/1/0/0"],
      [glyphProtocolHandler(pack), "packglyphs://noto_sans_regular/256-511.pbf"],
    ] as const) {
      let failure: Error | null = null;
      handle({ url }, (err) => {
        failure = err;
      });
      expect(failure, url).not.toBeNull();
    }
  });

  test("the theme's style comes from the held pack, rewritten", () => {
    setHeldForTests(parsePackBuffer(buildPack(entries())));
    const spec = styleFromPack("colorful") as unknown as {
      sources: Record<string, { tiles?: string[] }>;
      glyphs: string;
    };
    expect(spec.sources["versatiles-shortbread"]!.tiles).toEqual([
      "pack://tiles/osm-vector/{z}/{x}/{y}",
    ]);
    expect(spec.sources["versatiles-landcover"]!.tiles).toEqual([
      "pack://tiles/landcover-vector/{z}/{x}/{y}",
    ]);
    expect(spec.glyphs).toBe("packglyphs://{fontstack}/{range}.pbf");
    expect(styleFromPack("natural")).toBeNull();
    setHeldForTests(null);
    expect(styleFromPack("colorful")).toBeNull();
  });

  test("route helpers read nothing without a pack-shaped URL", () => {
    const pack = parsePackBuffer(buildPack(entries())) as Pack;
    expect(routePackUrl("pack://other/1/2", pack)).toBeNull();
    expect(routePackUrl("pack://sprites/base", pack)).toBeNull();
    expect(routeGlyphUrl("packglyphs://", pack)).toBeNull();
  });
});
