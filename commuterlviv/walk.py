"""The city on foot: an OpenStreetMap footpath graph, and shortest walks on it.

Fetched from Overpass and cached in `data/walk.npz`, with every node's
elevation from the Terrarium tiles so a slope is walked slower up than down.
`renew` refetches it beside the one held - the service monthly, at night, and
`python -m commuterlviv walk --refresh` on demand - so no served request ever
waits on an external API. Knows nothing about timetables -
it answers only how many seconds of walking lie between points.
"""
import copy
import hashlib
import io
import math
import time
from pathlib import Path
from typing import NamedTuple

import numpy as np
import requests
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import connected_components, dijkstra

from . import files, network
from .gtfs import LAT_M

DATA = Path(__file__).resolve().parent.parent / "data"
CACHE = DATA / "walk.npz"

OVERPASS = "https://overpass-api.de/api/interpreter"

# Mapzen's terrain on AWS: metres are R * 256 + G + B / 256 - 32768. Zoom 13 is
# a pixel per 12 m here, finer than the 30 m survey under it.
TERRARIUM = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
ZOOM = 13

# Overpass answers 406 to a POST with no User-Agent
AGENT = "commuterlviv/1.0 (+https://github.com/rad1an/commuterlviv)"

SPEED = 1.25    # m/s on the level, unhurried; the graph models no crossings or kerbs

# rise over run past which the terrain model is more likely wrong than the hill
# steep: a bridge or a cutting the 30 m survey does not see
STEEPEST = 0.3

# ways somebody on foot may use; motorways and their links are not walkable
WALKABLE = {
    "footway", "path", "pedestrian", "steps", "living_street", "residential",
    "service", "unclassified", "tertiary", "secondary", "primary",
    "tertiary_link", "secondary_link", "primary_link", "track", "road",
    "crossing", "corridor", "platform",
}
# a stop's platform tagged only by its transit role, which is just as walkable:
# somebody standing on one is waiting right at the stop
PLATFORMS = ('["railway"="platform"]', '["public_transport"="platform"]')
# a road whose pavement is drawn as a way of its own is not walked along: the
# way beside it is, and the road is crossed only where a crossing is drawn.
# OSRM's foot profile does the same, and so does an explicit foot access here
SIDEWALKS = ("sidewalk", "sidewalk:both", "sidewalk:left", "sidewalk:right")
FOOT_ALLOWED = {"yes", "permissive", "designated"}
# Ways a walk cannot step over: the same roads, and the lines that fence a
# yard, a garden or a building off from the pavement. A line split at a gate
# has a gap there; a gate node on an unbroken line leaves it closed.
# A barrier drawn as a multipolygon relation instead of a way is missed: only
# ways are fetched.
BARRIERS = ("fence", "wall", "hedge")
# Ways nobody on foot may cross, whatever their tags: motorways and trunks,
# whose pavements, if any, are ways of their own. A private driveway with
# foot=no is still crossed on foot, so plain foot=no ways stay out of this set
FAST = ("motorway", "trunk", "motorway_link", "trunk_link")

MARGIN = 0.02   # degrees around the stops' bounding box, about 2 km


def _selectors():
    kinds = "|".join(sorted(WALKABLE))
    return (f'["highway"~"^({kinds})$"]', *PLATFORMS)


def query(bbox):
    """The Overpass query for one bounding box: the ways with their nodes but
    no tags, which a whole city's worth would time out, and then the tags of the
    few with a pavement of their own, and the lines a walk cannot cross."""
    south, west, north, east = bbox
    ways = "\n".join(f'  way{sel}["foot"!="no"]["access"!="private"]'
                      f"({south},{west},{north},{east});"
                      for sel in _selectors())
    beside = "\n".join(f'  way.walk["{key}"="separate"];' for key in SIDEWALKS)
    # roads with a pavement of their own, whether or not they are walked: the
    # ones the walk query drops (foot=no, access=private) still need geometry
    # to be walls
    apart = "\n".join(f'  way["{key}"="separate"]({south},{west},{north},{east});'
                      for key in SIDEWALKS)
    barriers = "|".join(BARRIERS)
    fast = "|".join(FAST)
    return f"""[out:json][timeout:180];
(
{ways}
)->.walk;
(
  way["barrier"~"^({barriers})$"]({south},{west},{north},{east});
  way["highway"~"^({fast})$"]({south},{west},{north},{east});
{apart}
)->.walls;
(
  .walk;
  .walls;
)->.all;
(.all;>;);
out skel qt;
(
{beside}
);
out tags qt;
.walls out tags qt;"""


# which ways a graph was fetched as, so one fetched before a change to them is
# refetched rather than kept for a month
KIND = hashlib.blake2b(query((0, 0, 0, 0)).encode(), digest_size=8).hexdigest()


def _beside(tags):
    """Whether a way is a road with its pavement drawn apart from it."""
    return (any(tags.get(key) == "separate" for key in SIDEWALKS)
            and tags.get("foot") not in FOOT_ALLOWED)


def bbox(net):
    lat = [s["lat"] for s in net.stops.values()]
    lon = [s["lon"] for s in net.stops.values()]
    return (min(lat) - MARGIN, min(lon) - MARGIN,
            max(lat) + MARGIN, max(lon) + MARGIN)


def fetch(net=None, session=None):
    """The raw Overpass answer. Minutes, and rate limited: call it by hand."""
    net = net or network.load()
    get = session or requests
    res = get.post(OVERPASS, data={"data": query(bbox(net))}, timeout=600,
                   headers={"User-Agent": AGENT})
    res.raise_for_status()
    return res.json()


def elevation(lat, lon, session=None):
    """Metres above the sea at each point, bilinear between the pixels of the
    Terrarium tiles around them; a minute of downloads for the city."""
    from PIL import Image

    get = session or requests
    n = 256 * 2 ** ZOOM
    x = (np.asarray(lon) + 180.0) / 360.0 * n - 0.5
    y = (1.0 - np.arcsinh(np.tan(np.radians(lat))) / math.pi) / 2.0 * n - 0.5
    x0, y0 = int(x.min()) // 256, int(y.min()) // 256
    x1, y1 = int(x.max() + 1) // 256, int(y.max() + 1) // 256
    tiles = [[None] * (x1 - x0 + 1) for _ in range(y1 - y0 + 1)]
    for ty in range(y0, y1 + 1):
        for tx in range(x0, x1 + 1):
            res = get.get(TERRARIUM.format(z=ZOOM, x=tx, y=ty), timeout=60,
                          headers={"User-Agent": AGENT})
            res.raise_for_status()
            rgb = np.asarray(Image.open(io.BytesIO(res.content)).convert("RGB"),
                             dtype=np.float64)
            tiles[ty - y0][tx - x0] = rgb @ (256.0, 1.0, 1 / 256) - 32768.0
    z = np.block(tiles)
    x, y = x - 256 * x0, y - 256 * y0
    i, j = np.floor(y).astype(int), np.floor(x).astype(int)
    fy, fx = y - i, x - j
    return ((z[i, j] * (1 - fx) + z[i, j + 1] * fx) * (1 - fy) +
            (z[i + 1, j] * (1 - fx) + z[i + 1, j + 1] * fx) * fy
            ).astype(np.float32)


def hill(rise, run):
    """How many times as fast as on the level a slope is walked: Tobler's
    hiking function (1993) over its value on the flat, so 1.19 at its fastest,
    a 5% descent, and 0.70 up 10%."""
    s = np.clip(rise / np.maximum(run, 1.0), -STEEPEST, STEEPEST)
    return np.exp(-3.5 * (np.abs(s + 0.05) - 0.05))


def cos_lat(lat):
    """The cosine of a latitude in degrees, rounded to 12 decimals.

    The last bit of `cos` differs between glibc, Android's bionic and the
    web's engines. On a tie between the two directions of one segment that
    bit picks which way its Tobler seconds run, and a client that plans from
    the same bundle must pick the same way. A thousandth of a millimetre on
    the ground is far below anything a coordinate carries.
    """
    return round(math.cos(math.radians(lat)), 12)


def metres(lat1, lon1, lat2, lon2):
    """Equirectangular distance, exact enough over a city block."""
    k = cos_lat((lat1 + lat2) / 2)
    return math.hypot((lat2 - lat1) * LAT_M, (lon2 - lon1) * LAT_M * k)


def _parts(raw):
    """The raw answer split into its nodes, its ways, and the ways that are
    walls: roads whose pavements are ways of their own, fences, walls and
    hedges, and motorways and trunks, which nobody on foot may cross."""
    where = {}
    drawn = []
    beside, barriers = set(), set()
    for el in raw["elements"]:
        if el["type"] == "node":
            where[el["id"]] = (el["lat"], el["lon"])
            continue
        tags = el.get("tags", {})
        if tags.get("barrier") in BARRIERS or tags.get("highway") in FAST:
            barriers.add(el["id"])
        elif _beside(tags):
            beside.add(el["id"])
        if "nodes" in el:
            drawn.append((el.get("id"), el["nodes"]))
    return where, drawn, beside, barriers


def compile_graph(raw):
    """Overpass JSON into the arrays `Walk` runs on, without the ways that are
    walls; edges are undirected, since one-way streets are one-way only for
    traffic."""
    where, drawn, beside, barriers = _parts(raw)
    ways = [nodes for way, nodes in drawn
            if way not in beside and way not in barriers]

    used = {}
    lat, lon = [], []
    for nodes in ways:
        for n in nodes:
            if n in used or n not in where:
                continue
            used[n] = len(lat)
            lat.append(where[n][0])
            lon.append(where[n][1])

    heads, tails, costs = [], [], []
    for nodes in ways:
        prev = None
        for n in nodes:
            i = used.get(n)
            if i is None:
                continue
            if prev is not None:
                d = metres(lat[prev], lon[prev], lat[i], lon[i])
                heads.append(prev)
                tails.append(i)
                costs.append(d)
            prev = i

    lat = np.array(lat)
    lon = np.array(lon)
    # sorted by tail so a node's neighbours are one contiguous slice
    a = np.array(heads + tails, dtype=np.int32)
    b = np.array(tails + heads, dtype=np.int32)
    w = np.array(costs + costs, dtype=np.float32)
    order = np.argsort(a, kind="stable")
    a, b, w = a[order], b[order], w[order]
    start = np.searchsorted(a, np.arange(len(lat) + 1)).astype(np.int64)
    return lat, lon, b, w, start


def compile_walls(raw):
    """The walls as `(lat1, lon1, lat2, lon2)` segments: the ways a point
    cannot step over to reach its nearest footpath. A fence is split where a
    gate or a gap is drawn, so its absence is a way through."""
    where, drawn, beside, barriers = _parts(raw)
    out = []
    for way, nodes in drawn:
        if way not in beside and way not in barriers:
            continue
        for a, b in zip(nodes, nodes[1:]):
            if a in where and b in where:
                out.append((*where[a], *where[b]))
    return np.array(out, dtype=np.float64).reshape(-1, 4)


def save(path=CACHE, raw=None):
    """The graph and its walls, without the elevation `climb` adds."""
    raw = raw or fetch()
    lat, lon, to, w, start = compile_graph(raw)
    path.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(path, lat=lat, lon=lon, to=to, cost=w, start=start,
                        wall=compile_walls(raw), built=np.array([time.time()]),
                        kind=np.array(KIND))
    return path


def renew(path=CACHE, keep=0.9):
    """Refetches the graph and its heights beside the one held, then swaps it
    in. One with under `keep` of the nodes held is refused: that is Overpass
    cut short, not the city shrinking."""
    with files.replacing(path) as fresh:
        save(fresh)
        climb(fresh)
        if path.exists():
            with np.load(fresh) as a, np.load(path) as b:
                got, held = len(a["lat"]), len(b["lat"])
            if got < keep * held:
                raise ValueError(f"Overpass gave {got} footpath nodes, "
                                 f"against {held} held")


def age(path=CACHE):
    """Seconds since the graph was fetched; one fetched as other ways than
    `KIND`, or before that was noted, is due now."""
    with np.load(path) as z:
        if "kind" not in z.files or str(z["kind"]) != KIND:
            return math.inf
        return time.time() - float(z["built"][0])


def climbed(path=CACHE):
    with np.load(path) as z:
        return "ele" in z.files


def climb(path=CACHE, session=None):
    """Adds each node's elevation to a saved graph."""
    with np.load(path) as z:
        arrays = dict(z)
    arrays["ele"] = elevation(arrays["lat"], arrays["lon"], session)
    np.savez_compressed(path, **arrays)


class Spot(NamedTuple):
    """Where a point steps onto the footpaths: (`lat`, `lon`), `t` of the way
    along the edge from node `u` to node `v` that `edge` seconds walk, `off`
    seconds of walking from the point."""
    lat: float
    lon: float
    u: int
    v: int
    t: float
    edge: float
    off: float

    def ends(self):
        """Each end of the edge, with the seconds walked to it from the point."""
        return [(self.u, self.off + self.edge * self.t),
                (self.v, self.off + self.edge * (1 - self.t))]

    def along(self, other):
        """Seconds from this spot's point to the other's along their shared
        edge, which the graph cannot see, or inf if they are on different ones."""
        if {self.u, self.v} != {other.u, other.v}:
            return math.inf
        t = other.t if other.u == self.u else 1 - other.t
        return self.off + other.off + self.edge * abs(self.t - t)


STAND_TYPES = (float, float, np.int64, np.int64, float, float, float)


class Stands(NamedTuple):
    """Where each of many points steps onto the footpaths: `Spot`'s fields as
    arrays, with `u` -1 for a point off the graph."""
    lat: np.ndarray
    lon: np.ndarray
    u: np.ndarray
    v: np.ndarray
    t: np.ndarray
    edge: np.ndarray
    off: np.ndarray

    def spot(self, i):
        """The `i`th point's `Spot`, or None off the graph."""
        if self.u[i] < 0:
            return None
        return Spot(*(f[i].item() for f in self))

    def paced(self, pace):
        """The same points for somebody walking `pace` times as long."""
        return self._replace(edge=self.edge * pace, off=self.off * pace)

    def read(self, seen, spot=None):
        """Seconds to each point, from a `Walk.reach` that started at `spot`:
        through whichever end of its edge is nearer, or along the edge itself
        when it is the spot's own. inf off the graph and out of reach."""
        on = self.u >= 0
        u, v = np.where(on, self.u, 0), np.where(on, self.v, 0)
        out = np.minimum(seen[u] + self.off + self.edge * self.t,
                         seen[v] + self.off + self.edge * (1 - self.t))
        out[~on] = math.inf
        if spot is not None:
            shared = on & (((self.u == spot.u) & (self.v == spot.v))
                           | ((self.u == spot.v) & (self.v == spot.u)))
            for i in np.flatnonzero(shared).tolist():
                out[i] = min(out[i], spot.along(self.spot(i)))
        return out


def _main_network(to, start):
    """Which nodes are on the largest connected piece of the graph."""
    n = len(start) - 1
    graph = csr_matrix((np.ones(len(to)), to, start), shape=(n, n))
    _, piece = connected_components(graph, directed=False)
    return piece == np.argmax(np.bincount(piece))


class Walk:
    """A footpath graph, and the walks that start anywhere on it."""

    def __init__(self, lat, lon, to, cost, start, ele=None, wall=None):
        self.lat, self.lon = lat, lon
        self.to, self.cost, self.start = to, cost, start
        self.wall = (np.empty((0, 4), dtype=np.float64) if wall is None
                     else np.asarray(wall, dtype=np.float64).reshape(-1, 4))
        self.secs = cost.astype(float) / SPEED
        if ele is not None:
            tail = np.repeat(np.arange(len(lat)), np.diff(start))
            self.secs /= hill(ele[to].astype(float) - ele[tail], cost)
        # Only the largest connected piece is ever stood on: a plaza or a
        # platform mapped apart from its streets is a nearest edge that leads
        # nowhere, for a tap on the map and for a stop alike
        joined = _main_network(to, start)
        # what a walking time rests on, for a table of them to be checked against
        self.model = f"{SPEED} m/s, " + ("Tobler slopes" if ele is not None
                                         else "level")
        # and which footpaths it was walked on
        h = hashlib.blake2b(digest_size=16)
        for a in (lat, lon, to, cost, start, *(() if ele is None else (ele,)),
                  joined, self.wall):
            h.update(np.ascontiguousarray(a).tobytes())
        self.graph = h.hexdigest()
        self.pace = 1.0
        self.cell = 0.002   # degrees, about 200 m per grid cell
        self.grid = {}
        for i in np.flatnonzero(joined).tolist():
            self.grid.setdefault((int(lat[i] / self.cell),
                                  int(lon[i] / self.cell)), []).append(i)
        self.wgrid = {}
        for i, (a_lat, a_lon, b_lat, b_lon) in enumerate(self.wall.tolist()):
            for y in range(int(min(a_lat, b_lat) / self.cell),
                           int(max(a_lat, b_lat) / self.cell) + 1):
                for x in range(int(min(a_lon, b_lon) / self.cell),
                               int(max(a_lon, b_lon) / self.cell) + 1):
                    self.wgrid.setdefault((y, x), []).append(i)

    @classmethod
    def load(cls, path=CACHE):
        with np.load(path) as z:
            return cls(z["lat"], z["lon"], z["to"], z["cost"], z["start"],
                       z["ele"] if "ele" in z.files else None,
                       z["wall"] if "wall" in z.files else None)

    def paced(self, pace):
        """The graph for somebody walking `pace` times as long."""
        out = copy.copy(self)
        out.secs, out.pace = self.secs * pace, self.pace * pace
        return out

    def flat(self, metres):
        """Seconds to walk `metres` on the level."""
        return metres / SPEED * self.pace

    def near(self, lat, lon, within=150.0):
        """Every node within `within` metres, nearest first; empty means the
        point is off the graph."""
        r = int(within / (self.cell * LAT_M)) + 1
        cy, cx = int(lat / self.cell), int(lon / self.cell)
        found = []
        for y in range(cy - r, cy + r + 1):
            for x in range(cx - r, cx + r + 1):
                for i in self.grid.get((y, x), ()):
                    d = metres(lat, lon, self.lat[i], self.lon[i])
                    if d <= within:
                        found.append((d, i))
        found.sort()
        return found

    def _walls(self, lat, lon, within):
        """The wall segments around a point, close enough to block a join."""
        if not len(self.wall):
            return self.wall
        # a cell is narrower east to west than north to south, so a join up to
        # `within` long needs more cells across than along
        across = self.cell * LAT_M * cos_lat(lat)
        r = int(within / min(self.cell * LAT_M, across)) + 1
        cy, cx = int(lat / self.cell), int(lon / self.cell)
        found = set()
        for y in range(cy - r, cy + r + 1):
            for x in range(cx - r, cx + r + 1):
                found.update(self.wgrid.get((y, x), ()))
        return self.wall[sorted(found)]

    def crossed(self, walls, a, b):
        """Whether the straight line from `a` to `b` crosses one of `walls`,
        both (lat, lon) points. A line that only touches an end does not: a
        join along a pavement beside a fence is still clear. A join through
        the exact corner shared by two wall ways is likewise not blocked -
        measure zero, but reachable when the tap lines up with an
        axis-aligned fence."""
        if not len(walls):
            return False
        (a_lat, a_lon), (b_lat, b_lon) = a, b
        w1_lat, w1_lon, w2_lat, w2_lon = walls.T

        def orient(px, py, qx, qy, rx, ry):
            return (qx - px) * (ry - py) - (qy - py) * (rx - px)

        d1 = orient(a_lat, a_lon, b_lat, b_lon, w1_lat, w1_lon)
        d2 = orient(a_lat, a_lon, b_lat, b_lon, w2_lat, w2_lon)
        d3 = orient(w1_lat, w1_lon, w2_lat, w2_lon, a_lat, a_lon)
        d4 = orient(w1_lat, w1_lon, w2_lat, w2_lon, b_lat, b_lon)
        return bool(np.any(((d1 > 0) & (d2 < 0) | (d1 < 0) & (d2 > 0))
                           & ((d3 > 0) & (d4 < 0) | (d3 < 0) & (d4 > 0))))

    def attach(self, lat, lon, within=150.0):
        """The nearest point on any edge of a node within `within` metres, or
        None off the graph. Only that one, and straight to it: joining a point
        to every node in reach would let a walk cut across the block to any of
        them. A join that would step over a fence, a motorway, or a road with
        its pavement drawn apart is passed over for the nearest one that does
        not."""
        near = np.array([i for _, i in self.near(lat, lon, within)], dtype=np.int64)
        if not len(near):
            return None
        e = np.concatenate([np.arange(self.start[i], self.start[i + 1]) for i in near])
        u, v = np.repeat(near, np.diff(self.start)[near]), self.to[e]
        k = LAT_M * cos_lat(lat)
        ux, uy = (self.lon[u] - lon) * k, (self.lat[u] - lat) * LAT_M
        dx, dy = (self.lon[v] - lon) * k - ux, (self.lat[v] - lat) * LAT_M - uy
        t = np.clip(-(ux * dx + uy * dy) / np.maximum(dx * dx + dy * dy, 1e-9), 0, 1)
        dist = np.hypot(ux + t * dx, uy + t * dy)
        walls = self._walls(lat, lon, within)
        # the two directions of one segment tie in exact arithmetic, and the
        # last bit of a platform's hypot can put one a hair nearer. A
        # nanometre key makes the order the same in every language; a client
        # picks the direction, and its Tobler seconds, by the same rule.
        order = np.argsort(np.round(dist, 9), kind="stable")
        j = None
        for i in order.tolist():
            a, b, f = int(u[i]), int(v[i]), float(t[i])
            at = (float(self.lat[a] + f * (self.lat[b] - self.lat[a])),
                  float(self.lon[a] + f * (self.lon[b] - self.lon[a])))
            if not self.crossed(walls, (lat, lon), at):
                j = i
                break
        if j is None:
            # a yard fenced all round, with no gate drawn: the nearest edge,
            # as before the walls were known
            j = int(order[0])
        a, b, f = int(u[j]), int(v[j]), float(t[j])
        at = (float(self.lat[a] + f * (self.lat[b] - self.lat[a])),
              float(self.lon[a] + f * (self.lon[b] - self.lon[a])))
        return Spot(*at, a, b, f, float(self.secs[e[j]]),
                    self.flat(metres(lat, lon, *at)))

    def stands(self, lat, lon, within=150.0):
        """`attach` for each of many points, as `Stands`."""
        spots = [self.attach(float(a), float(o), within) for a, o in zip(lat, lon)]
        on = [s or Spot(math.nan, math.nan, -1, -1, 0.0, 0.0, 0.0) for s in spots]
        fields = list(zip(*on)) or [()] * len(Stands._fields)
        return Stands(*(np.array(f, dtype=d) for f, d in zip(fields, STAND_TYPES)))

    def reach(self, sources, limit_s, prev=False):
        """Seconds of walking from the nearest source to every node, inf past
        `limit_s`. `sources` are `(node, seconds already spent)`. With `prev`,
        also each node's predecessor on its shortest walk, out of range at a
        source and where no walk reaches."""
        head = {}
        for node, spent in sources:
            head[node] = min(spent, head.get(node, math.inf))
        n = len(self.lat)
        # one extra node with an edge to each source, as long as the walk
        # already spent getting there, starts them all in one search. A 0 s
        # edge is kept: sparse input takes stored entries as edges, whatever
        # their value
        graph = csr_matrix(
            (np.append(self.secs, list(head.values())),
             np.append(self.to, list(head)),
             np.append(self.start, self.start[-1] + len(head))),
            shape=(n + 1, n + 1))
        out = dijkstra(graph, indices=n, limit=limit_s,
                       return_predecessors=prev)
        return (out[0][:n], out[1][:n]) if prev else out[:n]

    def path(self, a, b, limit_s):
        """The footpath from `a` to `b` (both (lat, lon)) as (lat, lon) points,
        or just the two ends when no walk within `limit_s` joins them."""
        sa, sb = self.attach(*a), self.attach(*b)
        if sa is None or sb is None:
            return [a, b]
        best, prev = self.reach(sa.ends(), limit_s, prev=True)
        t, end = min((best[i] + s, i) for i, s in sb.ends())
        direct = sa.along(sb)
        if min(direct, t) == math.inf:
            return [a, b]
        if direct <= t:
            return [a, sa[:2], sb[:2], b]
        nodes = [end]
        while 0 <= (node := prev[nodes[-1]]) < len(self.lat):
            nodes.append(node)
        return [a, sa[:2], *((float(self.lat[i]), float(self.lon[i]))
                             for i in reversed(nodes)), sb[:2], b]


def load(path=CACHE):
    if not path.exists():
        raise FileNotFoundError(
            f"{path} is not there - run `python -m commuterlviv walk` once to "
            "fetch the footpaths from Overpass")
    return Walk.load(path)


def main(argv):
    """`python -m commuterlviv walk [--refresh]` - fetch and compile once."""
    if "--refresh" in argv or not CACHE.exists():
        print("asking Overpass for the footpaths, then the elevation of every "
              "node - a few minutes")
        renew()
    elif age() == math.inf:
        # a graph from before what the code asks for was noted: it can never
        # become one of this KIND in place, so refetch rather than keep it
        print("the held graph predates what this code asks for - refetching "
              "from Overpass, a few minutes")
        renew()
    elif climbed():
        print(f"{CACHE} already holds {len(load().lat)} nodes; --refresh to "
              "refetch")
        return
    else:
        print("fetching the elevation of every node")
        climb()
    w = load()
    print(f"{CACHE}: {len(w.lat)} nodes, {len(w.to) // 2} edges, "
          f"{CACHE.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":  # pragma: no cover - the CLI entry does this
    import sys
    main(sys.argv[1:])
