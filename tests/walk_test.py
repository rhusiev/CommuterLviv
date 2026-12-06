"""Where points and stops step onto the footpaths, and when a graph is due to be
fetched again.

The footpaths here are a street's two pavements, `GAP_M` apart, joined only
where they end. A stop's pole stands just off the north one, halfway along it,
where the nearest node is a corner of the south one."""
import math
import time

import numpy as np
import pytest

from commuterlviv import plan, walk as footpaths

from . import streets

LAT, LON = 49.84, 24.00
M_PER_DEGREE_LON = streets.M_PER_DEGREE_LAT * math.cos(math.radians(LAT))
# half a metre in degrees of latitude: point comparisons must tell pavements
# metres apart, which the default relative tolerance on a latitude cannot
HALF_M_DEG = 0.5 / streets.M_PER_DEGREE_LAT
LENGTH_M = 100.0     # of each pavement, west to east
GAP_M = 20.0         # between the pavements
POLE_M = 2.0         # from the pole to the north pavement
CAP_S = 600.0
# s to walk a few metres: anything more is a detour round the street
NEAR_S = 10.0
# s since a graph just saved was fetched, at most
JUST_S = 60.0


def _at(east_m, north_m):
    return (LAT + north_m / streets.M_PER_DEGREE_LAT,
            LON + east_m / M_PER_DEGREE_LON)


def _overpass():
    """The pavements: the south one has a node right across from the pole, the
    north one only its ends."""
    nodes = {1: _at(0, GAP_M), 2: _at(LENGTH_M, GAP_M),
             3: _at(0, 0), 4: _at(LENGTH_M / 2, 0), 5: _at(LENGTH_M, 0)}
    return {"elements": [
        *({"type": "node", "id": i, "lat": a, "lon": o}
          for i, (a, o) in nodes.items()),
        {"type": "way", "nodes": [1, 2]},
        {"type": "way", "nodes": [3, 4, 5]},
        {"type": "way", "nodes": [1, 3]},
        {"type": "way", "nodes": [2, 5]},
    ]}


NORTH = 10    # the id of the way along the north pavement


def _road(tags):
    """The street with the north pavement drawn as a road tagged `tags`."""
    raw = _overpass()
    north = next(el for el in raw["elements"] if el.get("nodes") == [1, 2])
    north["id"] = NORTH
    raw["elements"].append({"type": "way", "id": NORTH, "tags": tags})
    return footpaths.Walk(*footpaths.compile_graph(raw))


@pytest.fixture
def walk():
    return footpaths.Walk(*footpaths.compile_graph(_overpass()))


POLE = _at(LENGTH_M / 2, GAP_M - POLE_M)


def _from(walk, lat, lon, stands):
    """Seconds from a point to each of `stands`, as the planner reads them."""
    here = walk.attach(lat, lon)
    return stands.read(walk.reach(here.ends(), CAP_S), here)


def test_the_pole_is_nearer_the_far_pavements_node_than_its_own(walk):
    # what the stops below are placed against: a stop placed on its nearest
    # node would board from the south pavement
    nearest = walk.near(*POLE)[0][1]

    assert (walk.lat[nearest], walk.lon[nearest]) == \
        pytest.approx(_at(LENGTH_M / 2, 0))


def test_somebody_at_the_pole_boards_there_rather_than_across_the_street(walk):
    stands = walk.stands(*np.array([POLE]).T)

    got = _from(walk, *_at(LENGTH_M / 2 + 1, GAP_M + 1), stands)

    assert got[0] < NEAR_S


def test_a_stop_is_reached_along_the_edge_it_shares_with_the_walker(walk):
    stands = walk.stands(*np.array([POLE]).T)
    east = 10.0

    got = _from(walk, *_at(LENGTH_M / 2 + east, GAP_M), stands)

    # past the pole, not out to a corner of the street and back
    assert got[0] == pytest.approx(walk.flat(east + POLE_M), abs=1.0)


def test_a_stop_away_from_every_footpath_is_out_of_reach(walk):
    far = _at(0, 10_000.0)

    stands = walk.stands(*np.array([POLE, far]).T)

    assert stands.spot(1) is None
    assert math.isinf(_from(walk, *POLE, stands)[1])


def test_a_slower_walker_takes_as_much_longer_to_a_stop(walk):
    stands = walk.stands(*np.array([POLE]).T)
    seen = walk.reach(walk.attach(*_at(0, GAP_M)).ends(), CAP_S)
    pace = 1.5

    slower = stands.paced(pace).read(seen * pace)

    assert slower[0] == pytest.approx(stands.read(seen)[0] * pace)


def _along_north(walk):
    """Seconds from one end of the north pavement to the other."""
    stands = walk.stands(*np.array([_at(LENGTH_M, GAP_M)]).T)
    return _from(walk, *_at(0, GAP_M), stands)[0]


@pytest.mark.parametrize("key", footpaths.SIDEWALKS)
def test_a_road_with_its_pavement_drawn_apart_is_walked_round(key):
    walk = _road({"highway": "secondary", key: "separate"})

    # down to the south pavement, along it and back up
    assert _along_north(walk) == pytest.approx(
        walk.flat(LENGTH_M + 2 * GAP_M), abs=1.0)


@pytest.mark.parametrize("tags", [
    {"highway": "secondary", "sidewalk": "both"},
    {"highway": "secondary", "sidewalk": "separate", "foot": "yes"},
])
def test_a_road_with_its_pavement_on_it_is_walked_along(tags):
    walk = _road(tags)

    assert _along_north(walk) == pytest.approx(walk.flat(LENGTH_M), abs=1.0)


@pytest.mark.parametrize("key", footpaths.SIDEWALKS)
def test_the_tags_of_roads_with_their_pavement_apart_are_fetched(key):
    assert f'way.walk["{key}"="separate"];' in footpaths.query((0, 0, 1, 1))


@pytest.mark.parametrize("key", footpaths.SIDEWALKS)
def test_roads_with_their_pavement_apart_are_walls_whatever_their_tags(key):
    # in the walls union, not only in the tags query: a road the walk query
    # drops (foot=no, access=private) still needs geometry to be a wall
    assert f'way["{key}"="separate"](0,0,1,1);' in footpaths.query((0, 0, 1, 1))


FENCE = 20      # the id of the way along a fence north of the north pavement
YARD = 21       # and of the path in the yard beyond it


def _walled(fence=None):
    """The street with a line `GAP_M + 1` north of its north pavement - a
    fence by default - and a footpath in the yard `GAP_M + 4` north, joined
    to the street at its west end. A point between the two is nearer the
    pavement, but the line is in the way."""
    raw = _overpass()
    nodes = {6: _at(0, GAP_M + 1), 7: _at(LENGTH_M, GAP_M + 1),
             8: _at(0, GAP_M + 4), 9: _at(LENGTH_M, GAP_M + 4)}
    raw["elements"] += [{"type": "node", "id": i, "lat": a, "lon": o}
                        for i, (a, o) in nodes.items()]
    raw["elements"] += [
        {"type": "way", "id": FENCE, "nodes": [6, 7],
         "tags": fence or {"barrier": "fence"}},
        {"type": "way", "id": YARD, "nodes": [8, 9]},
        {"type": "way", "id": 22, "nodes": [1, 8]},
    ]
    return raw


def _walled_walk(fence=None):
    raw = _walled(fence)
    return footpaths.Walk(*footpaths.compile_graph(raw),
                          wall=footpaths.compile_walls(raw))


BETWEEN = _at(LENGTH_M / 2, GAP_M + 1.5)


def test_a_walker_steps_over_no_fence_to_the_nearer_pavement():
    walk = _walled_walk()

    # 1.5 m to the pavement across the fence, 2.5 m to the yard path
    assert walk.attach(*BETWEEN).lat == \
        pytest.approx(_at(0, GAP_M + 4)[0], abs=HALF_M_DEG)


def test_a_point_fenced_all_round_falls_back_to_the_nearest():
    raw = _overpass()
    ring = {10: _at(-10, -10), 11: _at(LENGTH_M + 10, -10),
            12: _at(LENGTH_M + 10, GAP_M + 10), 13: _at(-10, GAP_M + 10)}
    raw["elements"] += [{"type": "node", "id": i, "lat": a, "lon": o}
                        for i, (a, o) in ring.items()]
    for a, b, i in [(10, 11, 30), (11, 12, 31), (12, 13, 32), (13, 10, 33)]:
        raw["elements"].append({"type": "way", "id": i, "nodes": [a, b],
                                "tags": {"barrier": "fence"}})
    walled = footpaths.Walk(*footpaths.compile_graph(raw),
                            wall=footpaths.compile_walls(raw))
    plain = footpaths.Walk(*footpaths.compile_graph(raw))
    # north of the ring, so every join to a street edge crosses it
    at = _at(LENGTH_M / 2, GAP_M + 20)

    # every join is blocked, so the nearest edge, as before the walls
    assert walled.attach(*at) == plain.attach(*at)


def test_walls_change_the_graph_digest():
    raw = _walled()

    assert footpaths.Walk(*footpaths.compile_graph(raw),
                          wall=footpaths.compile_walls(raw)).graph != \
        footpaths.Walk(*footpaths.compile_graph(raw)).graph


def test_a_graph_saved_without_walls_loads_empty(tmp_path):
    lat, lon, to, cost, start = footpaths.compile_graph(_overpass())
    path = tmp_path / "walk.npz"
    np.savez_compressed(path, lat=lat, lon=lon, to=to, cost=cost, start=start)

    assert footpaths.Walk.load(path).wall.shape == (0, 4)


def test_without_the_fence_the_nearer_pavement_is_joined():
    raw = _walled()
    raw["elements"] = [el for el in raw["elements"]
                       if el.get("id") != FENCE]
    walk = footpaths.Walk(*footpaths.compile_graph(raw),
                          wall=footpaths.compile_walls(raw))

    assert walk.attach(*BETWEEN).lat == \
        pytest.approx(_at(0, GAP_M)[0], abs=HALF_M_DEG)


@pytest.mark.parametrize("key", footpaths.SIDEWALKS)
def test_a_road_with_its_pavement_apart_is_a_wall_too(key):
    walk = _walled_walk({"highway": "secondary", key: "separate"})

    assert walk.attach(*BETWEEN).lat == \
        pytest.approx(_at(0, GAP_M + 4)[0], abs=HALF_M_DEG)


def test_the_lines_a_walk_cannot_cross_are_fetched():
    asked = footpaths.query((0, 0, 1, 1))

    assert 'way["barrier"~"^(fence|wall|hedge)$"](0,0,1,1);' in asked
    assert 'way["highway"~"^(motorway|trunk|motorway_link|trunk_link)$"]' \
        "(0,0,1,1);" in asked


def test_a_motorway_is_a_wall_kept_out_of_the_walk():
    raw = _overpass()
    raw["elements"] += [
        {"type": "node", "id": 6, "lat": _at(0, 100)[0],
         "lon": _at(0, 100)[1]},
        {"type": "node", "id": 7, "lat": _at(LENGTH_M, 100)[0],
         "lon": _at(LENGTH_M, 100)[1]},
        {"type": "way", "id": 40, "nodes": [6, 7],
         "tags": {"highway": "trunk"}},
    ]
    walls = footpaths.compile_walls(raw)
    lat, *_ = footpaths.compile_graph(raw)

    assert walls.tolist() == [[*_at(0, 100), *_at(LENGTH_M, 100)]]
    assert _at(0, 100)[0] not in lat


def test_a_fence_is_held_as_a_wall_and_kept_out_of_the_walk():
    raw = _walled()
    walk, walls = footpaths.compile_graph(raw), footpaths.compile_walls(raw)

    assert walls.tolist() == [list(_at(0, GAP_M + 1))
                              + list(_at(LENGTH_M, GAP_M + 1))]
    assert _at(0, GAP_M + 1)[0] not in walk[0]


def test_the_walls_are_saved_with_the_walk(tmp_path):
    raw = _walled()
    path = footpaths.save(tmp_path / "walk.npz", raw)

    assert footpaths.Walk.load(path).wall.tolist() == \
        footpaths.compile_walls(raw).tolist()


def test_transfers_saved_with_stops_on_nodes_are_rebuilt(net, tmp_path):
    tt, walk, _ = streets.load(net, tmp_path)
    old = tmp_path / "old.npz"
    np.savez(old, node=np.zeros(len(tt.stops), dtype=np.int64),
             to=np.zeros(0, dtype=np.int32), cost=np.zeros(0, dtype=np.float32),
             start=np.zeros(len(tt.stops) + 1, dtype=np.int64),
             model=np.array(walk.model), graph=np.array(walk.graph))

    assert plan.Transfers.load(old).stale(tt, walk)
    assert not plan.Transfers.load(tmp_path / "transfers.npz").stale(tt, walk)


@pytest.mark.parametrize("selector", footpaths.PLATFORMS)
def test_platforms_are_fetched_whatever_else_they_are_tagged(selector):
    assert f'way{selector}["foot"!="no"]' in footpaths.query((0, 0, 1, 1))


def test_a_graph_fetched_as_the_ways_asked_for_now_is_not_due(tmp_path):
    path = footpaths.save(tmp_path / "walk.npz", _overpass())

    assert footpaths.age(path) < JUST_S


@pytest.mark.parametrize("kind", [None, "another"])
def test_a_graph_fetched_as_other_ways_is_due_at_once(tmp_path, kind):
    path = tmp_path / "walk.npz"
    noted = {} if kind is None else {"kind": np.array(kind)}
    np.savez(path, built=np.array([time.time()]), **noted)

    assert footpaths.age(path) == math.inf


def test_main_refetches_a_graph_from_before_what_it_asks_for(tmp_path,
                                                             monkeypatch):
    path = tmp_path / "walk.npz"
    np.savez(path, built=np.array([time.time()]))
    real_age = footpaths.age
    calls = []
    monkeypatch.setattr(footpaths, "CACHE", path)
    monkeypatch.setattr(footpaths, "renew",
                        lambda: calls.append(footpaths.save(path, _overpass())))
    # main calls these with no arguments, and their default paths were bound
    # at definition time, so point each at the fresh file
    monkeypatch.setattr(footpaths, "age", lambda: real_age(path))
    monkeypatch.setattr(footpaths, "load",
                        lambda: footpaths.Walk.load(path))
    monkeypatch.setattr(footpaths, "climbed", lambda: True)

    footpaths.main([])

    assert calls, "the old graph was kept instead of refetched"
    assert real_age(path) < JUST_S
