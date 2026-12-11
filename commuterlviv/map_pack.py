"""The whole basemap in one file, for a client in private mode.

A client that downloads this once draws every zoom with no later per-tile
request: every tile the styles draw in the held bbox, the eight style JSONs,
the one sprite set, and the glyph ranges the web's MapLibre renders labels
from (the phone draws text with the system font and never reads them, but
they ride in the same file). Glyphs are keyed
`assets/glyphs/<fontstack>/<range>.pbf`, like the rest paths relative to the
tile origin.

Layout: the magic `CLVMP1\\n` (7 bytes), a 4-byte big-endian manifest length,
the manifest as UTF-8 JSON, padding to 8 bytes, then each entry's bytes, each
starting at an 8-byte aligned absolute file offset. The manifest says where:
    {"v": 1, "built": <unix>, "bbox": [s, w, n, e],
     "tileSet": <`<origin>/version`>, "sources": {name: {minzoom, maxzoom}},
     "entries": {key: [offset, length]}, "missing": [key, ...]}

Keys are paths relative to the tile origin: `tiles/osm-vector/14/9285/5569`,
`assets/styles/colorful/style.json`, `assets/sprites/base.json`. A key the
server 404s is left out of `entries` and listed under `missing`, except a
style or a sprite: a partial style set fails the build, since that theme would
draw no basemap, and a partial sprite set would leave dense screens without
icons.
"""
import argparse
import json
import math
import struct
import time
from concurrent.futures import ThreadPoolExecutor

import requests

from . import files
from .gtfs import DATA

MAGIC = b"CLVMP1\n"
VERSION = 1
# Lviv and its approaches, as south,west,north,east: the stops' box with
# about 0.07 degrees around it, the same ground `deploy/tiles.sh` cuts.
# Measured 2026-12-11 at z0-14 for osm-vector and z0-10 for landcover-vector:
# 348 tiles, 13,961,231 bytes in 22 s.
DEFAULT_BBOX = (49.78, 23.90, 49.96, 24.20)
STYLE_IDS = ("colorful", "colorful-dark", "natural", "natural-dark",
             "muted", "muted-dark", "gray", "gray-dark")
SPRITES = ("base.json", "base.png", "base@2x.json", "base@2x.png")
# What the styles name their glyph URLs with: the two fontstacks, and the
# ranges Latin, Cyrillic and the rest Lviv's names need. 768-1023 carries
# nothing the map draws, so it is left out. Measured 2026-12-11: 14 files,
# about 1.4 MB.
GLYPH_FONTS = ("noto_sans_regular", "noto_sans_bold")
GLYPH_RANGES = ("0-255", "256-511", "512-767", "1024-1279", "1280-1535",
                "1536-1791", "1792-2047")
WORKERS = 5            # tile fetches in flight; the server is our own
TIMEOUT = 30           # s per fetch; the bbox is small and the server local
PACK = DATA / "map-pack.bin"   # where `pack` writes and the service serves


def _bbox(text):
    """`south,west,north,east` floats from `--bbox`, or complaint."""
    try:
        s, w, n, e = (float(x) for x in text.split(","))
    except ValueError:
        raise ValueError("bbox is south,west,north,east, "
                         f"e.g. {','.join(map(str, DEFAULT_BBOX))}")
    if not (len(text.split(",")) == 4 and s < n and w < e):
        raise ValueError("bbox is south,west,north,east, "
                         f"e.g. {','.join(map(str, DEFAULT_BBOX))}")
    return s, w, n, e


def _ranges(bbox, zoom):
    """The x and y tile ranges covering `bbox` at `zoom`, clamped to it."""
    s, w, n, e = bbox
    last = 2 ** zoom - 1

    def x(lon):
        return min(max(int((lon + 180.0) / 360.0 * 2 ** zoom), 0), last)

    def y(lat):
        r = math.radians(max(min(lat, 85.05112878), -85.05112878))
        return min(max(int((1.0 - math.log(math.tan(r) + 1.0 / math.cos(r))
                            / math.pi) / 2.0 * 2 ** zoom), 0), last)

    return range(x(w), x(e) + 1), range(y(n), y(s) + 1)


def _get(origin, key):
    """The bytes at `origin/key`, None on a 404, loud on anything else."""
    res = requests.get(f"{origin}/{key}", timeout=TIMEOUT)
    if res.status_code == 404:
        return None
    res.raise_for_status()
    return res.content


def _styles(origin):
    """Every style JSON by its key; empty when the server holds none."""
    out, absent = {}, []
    for sid in STYLE_IDS:
        key = f"assets/styles/{sid}/style.json"
        try:
            body = _get(origin, key)
        except requests.RequestException as exc:
            raise RuntimeError(f"style {sid} failed: {exc}") from exc
        if body is None:
            absent.append(sid)
        else:
            out[key] = body
    if out and absent:
        # a pack missing one theme silently leaves that theme with no basemap
        raise RuntimeError(f"styles missing at {origin}: {', '.join(absent)}")
    return out


def _sources(styles):
    """The tile sources the styles draw, name to min/max zoom: the eight
    styles share `osm-vector` and `landcover-vector`, read from the styles
    themselves rather than repeated here."""
    out = {}
    for body in styles.values():
        for name, src in json.loads(body).get("sources", {}).items():
            if src.get("type") != "vector":
                continue
            # the style's source id (`versatiles-shortbread`) is not the tile
            # path (`osm-vector`); read the path from the template it draws
            path = _tile_path(src) or name
            zooms = out.setdefault(path, {"minzoom": 99, "maxzoom": -1})
            zooms["minzoom"] = min(zooms["minzoom"], src.get("minzoom", 0))
            zooms["maxzoom"] = max(zooms["maxzoom"], src.get("maxzoom", 14))
    return out


def _tile_path(src):
    """The tile path a style source draws, from `/tiles/<path>/{z}...`; the
    source id itself may differ (`versatiles-shortbread` draws `osm-vector`)."""
    tiles = src.get("tiles") or []
    if not tiles:
        return None
    url = str(tiles[0]).split("?")[0]
    at = url.rfind("/tiles/")
    if at < 0:
        return None
    rest = url[at + len("/tiles/"):]
    return rest.split("/{z}")[0] or None


def build(origin, out, bbox=DEFAULT_BBOX, zoom=None):
    """Fetch the styles, the sprites and every tile in `bbox` from `origin`
    into `out`, atomically. `zoom` caps each source's maxzoom, for tests."""
    origin = origin.rstrip("/")
    try:
        tile_set = requests.get(f"{origin}/version",
                                timeout=TIMEOUT).text.strip()
    except requests.RequestException as exc:
        raise RuntimeError(f"no tile version at {origin}/version: {exc}")
    if not tile_set:
        raise RuntimeError(f"no tile version at {origin}/version")
    styles = _styles(origin)
    if not styles:
        raise RuntimeError(f"no style at {origin}: nothing to pack")
    sources = _sources(styles)
    if not sources:
        raise RuntimeError(f"no vector source in the styles at {origin}")
    if zoom is not None:
        for zooms in sources.values():
            zooms["maxzoom"] = min(zooms["maxzoom"], zoom)
    wanted = []
    for name, zooms in sorted(sources.items()):
        for z in range(zooms["minzoom"], zooms["maxzoom"] + 1):
            xs, ys = _ranges(bbox, z)
            wanted += [f"tiles/{name}/{z}/{x}/{y}" for x in xs for y in ys]
    blobs, missing = {}, []
    with ThreadPoolExecutor(max_workers=WORKERS) as pool:
        for key, body in zip(wanted, pool.map(
                lambda k: _get(origin, k), wanted)):
            if body is None:
                missing.append(key)
            else:
                blobs[key] = body
    if not blobs:
        raise RuntimeError(f"no tile at {origin} in {list(bbox)}: "
                           "nothing to pack")
    sprites, absent = {}, []
    for name in SPRITES:
        key = f"assets/sprites/{name}"
        body = _get(origin, key)
        if body is None:
            absent.append(name)
        else:
            sprites[key] = body
    if absent:
        raise RuntimeError(f"sprites missing at {origin}: {', '.join(absent)}")
    glyphs = {}
    for font in GLYPH_FONTS:
        for span in GLYPH_RANGES:
            key = f"assets/glyphs/{font}/{span}.pbf"
            body = _get(origin, key)
            if body is None:
                missing.append(key)
            else:
                glyphs[key] = body
    entries = {**{k: styles[k] for k in sorted(styles)},
               **{k: sprites[k] for k in sorted(sprites)},
               **{k: glyphs[k] for k in sorted(glyphs)},
               **{k: blobs[k] for k in sorted(blobs)}}
    manifest = {"v": VERSION, "built": int(time.time()),
                "bbox": list(bbox), "tileSet": tile_set,
                "sources": sources,
                "entries": {}, "missing": sorted(missing)}
    head = len(MAGIC) + 4
    # Offsets widen the manifest that holds them, which moves the offsets:
    # repeat until its length stops changing, which fixes both at once
    offsets = {k: 0 for k in entries}
    length = -1
    while True:
        manifest["entries"] = {k: [offsets[k], len(body)]
                               for k, body in entries.items()}
        raw = json.dumps(manifest, separators=(",", ":")).encode()
        if len(raw) == length:
            break
        length = len(raw)
        at = head + length + (-(head + length) % 8)
        offsets = {}
        for key, body in entries.items():
            offsets[key] = at
            at += len(body) + (-len(body) % 8)
    with files.replacing(out) as fresh:
        with open(fresh, "wb") as fh:
            fh.write(MAGIC)
            fh.write(struct.pack(">I", len(raw)))
            fh.write(raw)
            fh.write(b"\0" * (-(len(MAGIC) + 4 + len(raw)) % 8))
            for body in entries.values():
                fh.write(body)
                fh.write(b"\0" * (-len(body) % 8))
    tiles = sum(1 for k in entries if k.startswith("tiles/"))
    rest = len(entries) - tiles
    print(f"{out}: {tiles} tiles, {rest} styles+sprites+glyphs, "
          f"{at / 1e6:.1f} MB, tileSet {tile_set}, "
          f"{len(missing)} missing")


class Pack:
    """A pack's path and its manifest; `entry` reads bytes off disk, so
    serving never holds the whole file."""

    def __init__(self, path, manifest):
        self.path, self.manifest = path, manifest


def read(path):
    """The pack at `path`: its manifest parsed, its entries left on disk."""
    with open(path, "rb") as fh:
        magic = fh.read(len(MAGIC))
        if magic != MAGIC:
            raise ValueError(f"{path} is not a map pack")
        (size,) = struct.unpack(">I", fh.read(4))
        manifest = json.loads(fh.read(size).decode())
    if manifest.get("v") != VERSION:
        raise ValueError(f"{path} is pack v{manifest.get('v')}, "
                         f"this code reads v{VERSION}")
    return Pack(path, manifest)


def manifest(pack):
    """The pack's manifest: version, build time, bbox, tile set, sources and
    every entry's offset and length."""
    return pack.manifest


def entry(pack, key):
    """One entry's bytes, read off disk."""
    offset, length = pack.manifest["entries"][key]
    with open(pack.path, "rb") as fh:
        fh.seek(offset)
        return fh.read(length)


def etag(pack, size):
    """The pack's ETag: its build time and its file size."""
    return f'W/"{pack.manifest["built"]}-{size}"'


def main(argv):
    """`python -m commuterlviv pack OUT --origin URL [--bbox S,W,N,E]`."""
    ap = argparse.ArgumentParser(prog="commuterlviv pack", description=__doc__)
    ap.add_argument("out", help="the pack file, data/map-pack.bin")
    ap.add_argument("--origin", required=True,
                    help="the tile origin, e.g. https://commuterlviv.r1a.nl/tiles")
    ap.add_argument("--bbox", default=",".join(map(str, DEFAULT_BBOX)),
                    help="south,west,north,east; "
                    f"default {','.join(map(str, DEFAULT_BBOX))}")
    a = ap.parse_args(argv)
    try:
        bbox = _bbox(a.bbox)
    except ValueError as exc:
        ap.error(str(exc))
    build(a.origin, a.out, bbox)
