"""The city as the offline bundle carries it, and what the planner answers on
it. A client sees the rounded footpaths, the transfer table and the timetable
from the bundle, never the full-precision originals, so strict parity is
measured here. Used by the plan CLI's parity file and the tests that write the
clients' fixture."""
import numpy as np

from .. import gtfs
from .. import walk as footpaths
from . import timetable as _timetable
from .timetable import Pattern
from .transfers import Transfers


class Day:
    """A timetable stand-in built from the bundle; identity hashing, as
    `Timetable.on` caches by the timetable."""


def city(bundle, net):
    """The bundle's `walk`, `transfers` and timetable view, read the way a
    client reads it: rounded coordinates and seconds included."""
    w = bundle["walk"]
    walk = footpaths.Walk(
        np.array(w["lat"], dtype=np.float64),
        np.array(w["lon"], dtype=np.float64),
        np.array(w["to"], dtype=np.int32),
        np.array(w["secs"], dtype=np.float64) * footpaths.SPEED,
        np.array(w["start"], dtype=np.int64),
        wall=np.array(w["wall"], dtype=np.float64).reshape(-1, 4),
    )
    # the bundle's secs are what a client walks by; the cost above only made
    # the constructor, which divides by SPEED
    walk.secs = np.array(w["secs"], dtype=np.float64)

    at = bundle["at"]
    stands = footpaths.Stands(*(
        np.array(at[k], dtype=dtype) for k, dtype in
        zip(("lat", "lon", "u", "v", "t", "edge", "off"),
            footpaths.STAND_TYPES)))
    tr = bundle["transfers"]
    transfers = Transfers(
        stands, np.array(tr["to"], dtype=np.int32),
        np.array(tr["cost"], dtype=np.float64),
        np.array(tr["start"], dtype=np.int64), "", "", "")

    cal = gtfs.Calendar()
    cal.weekly = {s: (set(days), first, last)
                  for s, (days, first, last) in
                  bundle["calendar"]["weekly"].items()}
    cal.changed = {d: dict(rows)
                   for d, rows in bundle["calendar"]["changed"].items()}
    stop_i = {s: i for i, s in enumerate(bundle["stopIds"])}
    patterns = [
        Pattern(p["r"], [stop_i[s] for s in p["s"]],
                np.array(p["t"], dtype=np.float64),
                np.array(p["v"], dtype=np.int32))
        for p in bundle["patterns"]]
    tt = Day()
    tt.patterns = patterns
    tt.services = list(bundle["services"])
    tt.calendar = cal
    tt.stops = list(bundle["stopIds"])
    tt.stop_i = stop_i
    tt.net = net
    tt.lat = np.array([net.stops[s]["lat"] for s in bundle["stopIds"]])
    tt.lon = np.array([net.stops[s]["lon"] for s in bundle["stopIds"]])
    tt.by_route = {}
    for pat in patterns:
        tt.by_route.setdefault(pat.route, []).append(pat)
    tt.on = lambda midnight: _timetable._day(tt, midnight)
    return walk, transfers, tt


def answer(planner, bundle, *, origin, dest, at, speed, hurry, avoid,
           close):
    """`Planner.search` as a client would answer it from `bundle`: the options
    without their drawn points, plus the journeys behind them. `hurry` is in
    km/h, as the wire takes it; `Planner.journeys` turns it into the share of
    the walk's time."""
    walk, transfers, tt = city(bundle, planner.tt.net)
    saved = (planner.tt, planner.walk, planner.transfers)
    planner.tt, planner.walk, planner.transfers = tt, walk, transfers
    try:
        ways = planner.journeys(origin, dest, None, at, speed, True, hurry,
                                avoid, close)
        options = [planner.wire(j, None,
                                lambda leg: planner._between(leg, None))
                   for j in ways]
    finally:
        planner.tt, planner.walk, planner.transfers = saved
    return {"t": at, "options": options}, ways


def strip_pts(answer):
    """The answer as the clients compare it: every leg without its points."""
    return {"t": answer["t"], "options": [
        {**opt, "legs": [{k: v for k, v in leg.items() if k != "pts"}
                         for leg in opt["legs"]]}
        for opt in answer["options"]]}
