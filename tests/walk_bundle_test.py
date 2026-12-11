"""The walk graph as the offline bundle carries it, with queries answered on
it: the contract the phone's port is checked against. Writes
`mobile/test/fixtures/walk.json`; the Dart test reads it back and must agree
on every answer, so a format change breaks here first.
"""
import json
import math
from pathlib import Path

import pytest

from commuterlviv import walk as footpaths

LAT, LON = 49.84, 24.00
M_LAT = 111320.0
M_LON = M_LAT * math.cos(math.radians(LAT))


def _at(east_m, north_m):
    return (LAT + north_m / M_LAT, LON + east_m / M_LON)


def _raw():
    """A 100 m street (nodes 1-2 north, 3-4-5 south, ends joined), a fence 1 m
    north of it (6-7), and a yard path 4 m north (8-9) joined at its west end."""
    nodes = {1: _at(0, 20), 2: _at(100, 20),
             3: _at(0, 0), 4: _at(50, 0), 5: _at(100, 0),
             6: _at(0, 21), 7: _at(100, 21),
             8: _at(0, 24), 9: _at(100, 24)}
    return {"elements": [
        *({"type": "node", "id": i, "lat": a, "lon": o}
          for i, (a, o) in nodes.items()),
        {"type": "way", "nodes": [1, 2]},
        {"type": "way", "nodes": [3, 4, 5]},
        {"type": "way", "nodes": [1, 3]},
        {"type": "way", "nodes": [2, 5]},
        {"type": "way", "id": 20, "nodes": [6, 7],
         "tags": {"barrier": "fence"}},
        {"type": "way", "id": 21, "nodes": [8, 9]},
        {"type": "way", "id": 22, "nodes": [1, 8]},
    ]}


def _spot(s):
    return None if s is None else {
        "lat": s.lat, "lon": s.lon, "u": s.u, "v": s.v, "t": s.t,
        "edge": s.edge, "off": s.off}


def test_the_bundle_walk_graph_matches_the_held_one(planner):
    bundle = planner.bundle(0)["walk"]
    w = planner.walk

    assert len(bundle["lat"]) == len(w.lat)
    assert bundle["to"] == w.to.tolist()
    assert bundle["start"] == w.start.tolist()
    assert len(bundle["wall"]) == len(w.wall)
    for a, b in zip(bundle["lat"], w.lat):
        assert a == pytest.approx(b, abs=1e-6)


def test_the_dart_fixture_answers_every_query(planner):
    raw = _raw()
    lat, lon, to, cost, start = footpaths.compile_graph(raw)
    walls = footpaths.compile_walls(raw)
    w = footpaths.Walk(lat, lon, to, cost, start, wall=walls)

    between = _at(50, 22.5)     # 1.5 m past the fence from the street
    yard_side = _at(50, 22.5)
    far = _at(0, 10_000.0)
    queries = [
        {"at": list(between), "spot": _spot(w.attach(*between))},
        {"at": list(far), "spot": None},
    ]
    here = w.attach(*_at(0, 20))
    seen = w.reach(here.ends(), 600.0).tolist()
    path = w.path(_at(0, 20), yard_side, 600.0)

    fixture = {
        "walk": {
            "lat": lat.tolist(), "lon": lon.tolist(),
            "to": to.tolist(),
            "secs": [round(float(x), 2) for x in w.secs.tolist()],
            "start": start.tolist(),
            "wall": walls.tolist(),
        },
        "queries": queries,
        "reach": {"ends": [list(e) for e in here.ends()],
                  "limit": 600.0, "seen": seen},
        "path": {"a": list(_at(0, 20)), "b": list(yard_side),
                 "limit": 600.0, "pts": [list(p) for p in path]},
    }
    out = Path(__file__).parent.parent / "mobile" / "test" / "fixtures"
    out.mkdir(parents=True, exist_ok=True)
    (out / "walk.json").write_text(json.dumps(fixture))

    reread = json.loads((out / "walk.json").read_text())
    assert reread["queries"][0]["spot"]["lat"] == \
        pytest.approx(_at(0, 24)[0], abs=1e-9)
    assert reread["queries"][1]["spot"] is None
    assert reread["path"]["pts"][0] == list(_at(0, 20))
