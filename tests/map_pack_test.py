"""The whole basemap in one file: the pack format round trip, and the route
serving it (200, a bodiless 304, 404, and a guest reading it when the city
is open to guests). A tiny `http.server` stands in for the tile origin, so no
test needs the network."""
import dataclasses
import json
import struct
import threading
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest
from starlette.testclient import TestClient

from commuterlviv import map_pack
from commuterlviv.live import app

from . import service
from .http_test import CLIENT, ORIGIN, _signed_in

BBOX = (0.0, 0.0, 1.0, 1.0)   # four tiles at most: z0's one and z1's two
MISSING_TILE = "tiles/osm-vector/1/1/1"
MISSING_GLYPH = "assets/glyphs/noto_sans_bold/1792-2047.pbf"
STYLE = {"version": 8,
         "sources": {
             "versatiles-shortbread": {
                 "type": "vector", "maxzoom": 1,
                 "tiles": ["https://example.test/tiles/osm-vector/{z}/{x}/{y}"]},
             "versatiles-landcover": {
                 "type": "vector", "maxzoom": 0,
                 "tiles": ["https://example.test/tiles/landcover-vector/"
                           "{z}/{x}/{y}"]}},
         "sprite": "https://example.test/tiles/assets/sprites/base"}


def _files(missing=()):
    """The origin's files: a version, every style, the sources' tiles and
    the four sprites; whatever is in `missing` 404s instead."""
    files = {"/version": b"1723"}
    for sid in map_pack.STYLE_IDS:
        files[f"/assets/styles/{sid}/style.json"] = json.dumps(STYLE).encode()
    for name in map_pack.SPRITES:
        files[f"/assets/sprites/{name}"] = f"sprite {name}".encode()
    for font in map_pack.GLYPH_FONTS:
        for span in map_pack.GLYPH_RANGES:
            files[f"/assets/glyphs/{font}/{span}.pbf"] = \
                f"glyph {font} {span}".encode()
    for src, top in (("osm-vector", 1), ("landcover-vector", 0)):
        for z in range(top + 1):
            xs, ys = map_pack._ranges(BBOX, z)
            for x in xs:
                for y in ys:
                    files[f"/tiles/{src}/{z}/{x}/{y}"] = \
                        f"tile {src} {z} {x} {y}".encode()
    return {p: b for p, b in files.items()
            if p[1:] not in missing}


@pytest.fixture
def origin():
    """A tile origin holding `_files`, as a base URL; one tile and one
    glyph 404."""
    with _serve(_files(missing=(MISSING_TILE, MISSING_GLYPH))) as url:
        yield url


@contextmanager
def _serve(files):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            body = files.get(self.path.split("?")[0])
            if body is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        yield f"http://127.0.0.1:{server.server_address[1]}"
    finally:
        server.shutdown()


def _packed(origin, tmp_path):
    out = tmp_path / "map-pack.bin"
    map_pack.build(origin, out, BBOX)
    return out


def test_the_pack_reads_back_every_entry_8_aligned(origin, tmp_path):
    out = _packed(origin, tmp_path)
    raw = out.read_bytes()

    assert raw[:7] == b"CLVMP1\n"
    (size,) = struct.unpack(">I", raw[7:11])
    found = json.loads(raw[11:11 + size].decode())
    assert found["v"] == 1
    assert found["bbox"] == list(BBOX)
    assert found["tileSet"] == "1723"
    assert found["sources"] == {"osm-vector": {"minzoom": 0, "maxzoom": 1},
                                "landcover-vector": {"minzoom": 0,
                                                     "maxzoom": 0}}
    assert found["missing"] == [MISSING_GLYPH, MISSING_TILE]
    assert "assets/glyphs/noto_sans_regular/0-255.pbf" in found["entries"]

    pack = map_pack.read(out)
    assert map_pack.manifest(pack) == found
    at = 11 + size + (-(11 + size) % 8)
    for key in found["entries"]:
        offset, length = found["entries"][key]
        assert offset % 8 == 0
        assert offset >= at
        assert raw[offset:offset + length] == map_pack.entry(pack, key)
        at = offset + length + (-length % 8)
    assert at == len(raw)
    assert map_pack.etag(pack, len(raw)) == \
        f'W/"{found["built"]}-{len(raw)}"'
    with pytest.raises(KeyError):
        map_pack.entry(pack, "tiles/osm-vector/9/9/9")


def test_a_pack_with_no_style_is_refused_loudly(tmp_path):
    with _serve({"/version": b"1723"}) as bare:
        with pytest.raises(RuntimeError, match="no style"):
            map_pack.build(bare, tmp_path / "b.bin", BBOX)


def test_a_pack_with_no_tiles_is_refused_loudly(tmp_path):
    full = _files()
    bald = {p: b for p, b in full.items() if "/tiles/" not in p}
    with _serve(bald) as origin:
        with pytest.raises(RuntimeError, match="no tile"):
            map_pack.build(origin, tmp_path / "a.bin", BBOX)


def test_a_garbled_file_is_no_pack(tmp_path):
    bad = tmp_path / "bad.bin"
    bad.write_bytes(b"not a pack")
    with pytest.raises(ValueError, match="not a map pack"):
        map_pack.read(bad)


def test_a_bbox_is_four_floats_south_west_north_east():
    assert map_pack._bbox("49.78,23.90,49.96,24.20") == (49.78, 23.90, 49.96, 24.20)
    for text in ("49.78,23.90", "a,b,c,d", "49.96,23.90,49.78,24.20"):
        with pytest.raises(ValueError, match="bbox"):
            map_pack._bbox(text)


@pytest.fixture
def feed(monkeypatch, tmp_path):
    return service.isolate(monkeypatch, tmp_path)


@pytest.fixture
def packed_client(feed, net, database, monkeypatch, tmp_path, origin):
    """The service with a tiny pack built into a scratch file."""
    monkeypatch.setattr(map_pack, "PACK", _packed(origin, tmp_path))
    st = service.settings_for(database, ORIGIN)
    with TestClient(app.build(st, net), base_url=ORIGIN, client=CLIENT) as c:
        yield c


@pytest.fixture
def open_packed_client(feed, net, database, monkeypatch, tmp_path, origin):
    """The same, with the city open to guests."""
    monkeypatch.setattr(map_pack, "PACK", _packed(origin, tmp_path))
    st = dataclasses.replace(service.settings_for(database, ORIGIN),
                             require_account=False)
    with TestClient(app.build(st, net), base_url=ORIGIN, client=CLIENT) as c:
        yield c


def test_the_pack_is_served_with_an_etag_and_revalidated(packed_client):
    _signed_in(packed_client, "pack")
    body = map_pack.PACK.read_bytes()

    r = packed_client.get("/api/tiles/pack")

    assert r.status_code == 200, r.text
    assert r.content == body
    assert r.headers["content-type"] == "application/octet-stream"
    # the pack route is exempt from gzip; a length is what a download's
    # progress uses
    assert "content-length" in r.headers
    assert r.headers["cache-control"] == "private, no-cache"
    tag = r.headers["etag"]
    assert tag.startswith('W/"') and tag.endswith('"')

    again = packed_client.get("/api/tiles/pack", headers={"if-none-match": tag})
    assert (again.status_code, again.content) == (304, b"")

    stale = packed_client.get("/api/tiles/pack",
                              headers={"if-none-match": 'W/"1-1"'})
    assert stale.status_code == 200 and stale.content == body


def test_a_missing_pack_is_a_404(packed_client, monkeypatch, tmp_path):
    _signed_in(packed_client, "no-pack")
    monkeypatch.setattr(map_pack, "PACK", tmp_path / "absent.bin")

    r = packed_client.get("/api/tiles/pack")

    assert (r.status_code, r.json()) == (404, {"error": "No map pack"})


def test_a_guest_reads_the_pack_when_the_city_is_open(open_packed_client):
    r = open_packed_client.get("/api/tiles/pack")

    assert r.status_code == 200 and r.content == map_pack.PACK.read_bytes()


def test_a_guest_still_signs_in_for_the_pack_by_default(packed_client):
    assert packed_client.get("/api/tiles/pack").status_code == 401


def test_a_missing_style_is_refused_not_silently_dropped(tmp_path):
    files = _files()
    del files["/assets/styles/colorful-dark/style.json"]
    with _serve(files) as url:
        with pytest.raises(RuntimeError, match="colorful-dark"):
            map_pack.build(url, tmp_path / "b.bin", BBOX)


def test_a_missing_sprite_is_refused_not_silently_dropped(tmp_path):
    files = _files()
    del files["/assets/sprites/base@2x.json"]
    with _serve(files) as url:
        with pytest.raises(RuntimeError, match="base@2x.json"):
            map_pack.build(url, tmp_path / "b.bin", BBOX)


def test_the_tile_path_reads_a_double_tiles_prefix():
    """Production serves `/tiles/tiles/osm-vector/...`; the path is the last
    segment before `{z}`, never `tiles/osm-vector`."""
    src = {"tiles": ["https://lviv.test/tiles/tiles/osm-vector/{z}/{x}/{y}?v=1"]}
    assert map_pack._tile_path(src) == "osm-vector"


def test_a_large_pack_keeps_its_length_under_gzip(packed_client):
    """The pack is compressed tiles already; gzip would drop Content-Length
    and recompress 16 MB on the loop, so the route is exempt."""
    _signed_in(packed_client, "pack-large")
    with open(map_pack.PACK, "ab") as f:
        f.write(b"\0" * 200_000)

    r = packed_client.get("/api/tiles/pack",
                          headers={"Accept-Encoding": "gzip"})

    assert r.status_code == 200
    assert "content-encoding" not in r.headers
    assert int(r.headers["content-length"]) > 200_000
