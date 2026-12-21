"""The journey planner, as the service holds it.

Optional: without `data/walk.npz` and `data/transfers.npz` the endpoint answers
503 and everything else is untouched. `arrange` builds them once in the
background; COMMUTERLVIV_BUILD_PLANNER=false leaves that to the operator.

This is also where `plan`'s stop numbering is translated into the catalog's,
which is what the wire uses.
"""
import asyncio
import dataclasses
import datetime
import gzip
import hashlib
import json
import math
import time
from itertools import zip_longest

import numpy as np
import requests

from .. import localtime, network, plan, replay, walk as footpaths
from ..logs import brief
from . import geometry

DETAIL = 4.0    # m a drawn leg may stray from the real line
HURRIED = 1     # the leg a hurried journey hurries to: the ride after its first walk
USUAL_KMH = footpaths.SPEED * 3.6   # the pace the footpaths are timed at, in km/h
# the offline bundle's format, as `bundle` writes it and the phone reads it;
# bump when a key changes meaning, and say so in docs/service.md
BUNDLE_VERSION = 2
# the planner semantics the bundle's constants describe; a client that plans
# from the bundle refuses one it does not know
PLANNER_VERSION = 2
# a walk is drawn along the footpath found within its timed seconds times
# DRAWN_SLACK, plus DRAWN_EXTRA s
DRAWN_SLACK = 1.5
DRAWN_EXTRA = 60.0


class Planner:
    def __init__(self, tt, walk, transfers, cat):
        self.tt, self.walk, self.transfers, self.cat = tt, walk, transfers, cat
        self.stop_i = [cat.stop_i.get(s, -1) for s in tt.stops]
        self.route_i = cat.route_i
        net = tt.net
        self.rides = {}     # route -> every distinct (shape, stop ids, dist)
        for trip, key in net.pattern_of.items():
            ids, dist, _ = net.trip_stops[trip]
            self.rides.setdefault(net.trip_route[trip], {})[key] = \
                (key[0], ids, dist)
        # the offline bundle, serialised once: built beside the planner, so a
        # renewed city swaps both together. The tag hashes the body without
        # `built`, which changes every construction: trips, times, calendar,
        # the format versions and the planner constants all move it. Gzip is
        # precomputed here too, so a download never compresses on the loop.
        doc = self.bundle(time.time())
        doc["built"] = 0
        canonical = json.dumps(doc, separators=(",", ":"), allow_nan=False,
                               sort_keys=True).encode()
        doc["built"] = int(time.time())
        self.offline_tag = f'W/"{hashlib.blake2b(canonical, digest_size=16).hexdigest()}"'
        self.offline_body = json.dumps(
            doc, separators=(",", ":"), allow_nan=False).encode()
        self.offline_gzip = gzip.compress(self.offline_body, compresslevel=6)

    @classmethod
    def maybe(cls, net, cat, log):
        """The planner, or None with a line in the log saying what is missing."""
        try:
            tt, walk, transfers = plan.load(net)
        except FileNotFoundError as e:
            log(f"no journey planner: {e}")
            return None
        return cls(tt, walk, transfers, cat)

    def search(self, origin, dest, arrivals, now=None, speed=None,
               hurry=None, avoid=frozenset(), close=False, timetable=True):
        """Ranked journeys, on the wire, and as `plan` found them. Call it
        from a worker thread: a city-wide search is half a second of Python.
        `speed` is how fast the traveller walks on the level, in km/h,
        `walk.SPEED` by default, and `hurry` how fast they would rather walk
        than miss a bus, `speed` by default. No ride is on a vehicle type in
        `avoid` ("bus", "tram", "trolleybus"), but a ride already on board.
        With `close`, ways beaten only narrowly are offered too.

        A `now` in the future still gets the vehicles being tracked: the search
        keeps only their arrivals that lie ahead of it, so a trip starting in
        ten minutes rides the same predictions an immediate one does. Past the
        model's horizon there are none left and the timetable takes over, which
        is also where judging a route quiet stops meaning anything.
        """
        asked = time.time()
        now = asked if now is None else now
        found = self.journeys(origin, dest, arrivals, now, speed,
                              now <= asked + replay.HORIZON, hurry, avoid,
                              close, timetable, later=now > asked)
        path, between = self._drawing(origin, dest, arrivals, speed, hurry)
        options = [self.wire(j, path, between) for j in found]
        return {"t": now, "options": options}, found

    def departures(self, route, stop, now):
        """The timetable's departures of `route` from `stop` (feed ids) on the
        service day `now` falls in, with yesterday's still running past
        midnight but none of tomorrow's: Unix seconds, soonest first. A
        pattern that ends at `stop` arrives there, on the way the other way
        round, so it does not count."""
        tt = self.tt
        i = tt.stop_i.get(stop)
        if i is None:
            return []
        midnight = localtime.midnight(now)
        today = datetime.datetime.fromtimestamp(midnight, localtime.TZ).date()
        days = [(today - datetime.timedelta(days=1), -localtime.DAY_S),
                (today, 0.0)]
        runs = [(np.array([tt.calendar.runs(sv, d) for sv in tt.services],
                          dtype=bool), shift) for d, shift in days]
        out = set()
        for pat in tt.by_route.get(route, ()):
            for col in np.flatnonzero(pat.stops[:-1] == i):
                for running, shift in runs:
                    at = pat.times[running[pat.service], col] + shift
                    out.update((at[at >= 0] + midnight).astype(int).tolist())
        return sorted(out)

    def bundle(self, now):
        """The static city for offline use: timetable, transfers and the
        digests they were built from, as JSON the phone keeps on disk. Times
        are seconds since the service day's midnight, stops and routes feed
        ids, services index into `services`. The phone answers departures from
        this exactly the way `departures` does from the timetable."""
        tt = self.tt
        cal = tt.calendar
        return {
            "v": BUNDLE_VERSION,
            "built": int(now),
            "timetable": tt.version,
            "catalog": self.cat.tag,
            "stopsDigest": self.transfers.stops,
            "graph": self.transfers.graph,
            "model": self.transfers.model,
            "services": list(tt.services),
            "calendar": {
                "weekly": {s: [sorted(days), first, last]
                           for s, (days, first, last) in cal.weekly.items()},
                "changed": {d: dict(rows)
                            for d, rows in cal.changed.items()},
            },
            "stopIds": list(tt.stops),
            # The local planner's own limits and tie-breaks: a client keeps
            # them in code and checks them against these, so a server that
            # changes how it plans names a new PLANNER_VERSION
            "planner": {
                "v": PLANNER_VERSION,
                "walkKmh": USUAL_KMH,
                "constants": {
                    "changeAhead": list(plan.CHANGE_AHEAD),
                    "changeSlack": list(plan.CHANGE_SLACK),
                    "backupWindow": plan.BACKUP_WINDOW,
                    "grace": plan.GRACE,
                    "hurryWalkM": plan.HURRY_WALK_M,
                    "nearTie": plan.NEAR_TIE,
                    "sameDoor": plan.SAME_DOOR,
                    "longTie": plan.LONG_TIE,
                    "closeS": plan.CLOSE_S,
                    "detour": plan.DETOUR,
                    "firstWalk": plan.FIRST_WALK,
                    "longestWalk": plan.LONGEST_WALK,
                    "rounds": plan.ROUNDS,
                    "walkCaps": list(plan.WALK_CAPS),
                    "transferCap": plan.TRANSFER_CAP,
                    "keep": plan.KEEP,
                },
            },
            "patterns": [
                {"r": pat.route,
                 "s": [tt.stops[i] for i in pat.stops.tolist()],
                 "t": pat.times.tolist(),
                 "v": pat.service.tolist()}
                for pat in tt.patterns
            ],
            "transfers": {
                "to": self.transfers.to.tolist(),
                "cost": self.transfers.cost.tolist(),
                "start": self.transfers.start.tolist(),
            },
            "at": self._at(),
            "walk": {
                # centimetre-rounded: 1e-6 degrees is ~10 cm here, far under
                # the 150 m an attach reaches. secs is the search's edge
                # weight: metres at 1.25 m/s bent by Tobler slopes, so the
                # phone needs no elevation or hill function
                "lat": [round(float(x), 6) for x in self.walk.lat.tolist()],
                "lon": [round(float(x), 6) for x in self.walk.lon.tolist()],
                "to": self.walk.to.tolist(),
                "secs": [round(float(x), 2) for x in self.walk.secs.tolist()],
                "start": self.walk.start.tolist(),
                "wall": [[round(float(x), 6) for x in seg]
                         for seg in self.walk.wall.tolist()],
            },
        }

    def _at(self):
        """Where each stop steps onto the footpaths, as JSON. A stop off the
        graph has no step-on point (`u` -1): its latitude and longitude are
        then the stop's own, since NaN is not JSON and a client's parser
        refuses the whole bundle."""
        stands = self.transfers.stands
        out = {k: getattr(stands, k).tolist() for k in
               ("lat", "lon", "u", "v", "t", "edge", "off")}
        for i, u in enumerate(out["u"]):
            if u < 0:
                out["lat"][i] = float(self.tt.lat[i])
                out["lon"][i] = float(self.tt.lon[i])
        return out

    def backup(self, origin, dest, arrivals, speed, hurry_kmh, j, leg, n):
        """Journey `j` taking the `n`-th backup of its `leg`-th leg as sent,
        on the wire as an option is: its legs up to the stop that one boards,
        then the backup's. None when `j` has no such backup."""
        if not 0 <= leg < len(j.backups):
            return None
        backs = self._sent(j.backups[leg])
        if not 0 <= n < len(backs):
            return None
        kept = j.legs[:leg]
        hurry = j.hurry and leg > HURRIED
        if j.hurry and not hurry:
            # the next bus needs no hurrying to
            walk = kept[0]
            kept = (dataclasses.replace(
                walk, arr=walk.dep + (walk.arr - walk.dep) /
                _hurry(speed, hurry_kmh)), *kept[1:])
        way = plan.Journey((*kept, *backs[n].legs()), j.backups[:leg],
                           j.aboard and leg > 0, hurry)
        return self.wire(way, *self._drawing(origin, dest, arrivals, speed,
                                             hurry_kmh))

    def _drawing(self, origin, dest, arrivals, speed, hurry=None):
        """What `wire` draws legs and lists the stops of rides with."""
        walk = self._paced(speed)[0]
        # a hurried walk is shorter in time than the usual one along it
        stretch = 1.0 / _hurry(speed, hurry)
        # options share their first and last walks, so each is drawn once
        paths = {}

        def path(leg):
            key = (leg.kind, leg.route, leg.a, leg.b)
            if key not in paths:
                paths[key] = self._path(leg, origin, dest, arrivals, walk,
                                        stretch)
            return paths[key]

        def between(leg):
            return self._between(leg, arrivals)

        return path, between

    def journeys(self, origin, dest, arrivals, now, speed, assess, hurry=None,
                 avoid=frozenset(), close=False, timetable=True, later=False):
        """`plan.journeys` for somebody walking at `speed`, and at `hurry` to
        catch a bus. With `timetable` off, only tracked vehicles are ridden,
        except on a journey leaving `later` than now: no vehicle can be tracked
        yet for a departure past the predictions, so those are the timetable's.
        """
        walk, transfers = self._paced(speed)
        timetable_from = -math.inf
        if not timetable:
            timetable_from = math.inf if not later else replay.HORIZON + (
                time.time() if arrivals is None else arrivals.t)
        return plan.journeys(self.tt, walk, transfers, origin, dest, now,
                             arrivals=arrivals, catalog=self.cat, assess=assess,
                             hurry=_hurry(speed, hurry), avoid=avoid,
                             close=close, timetable_from=timetable_from)

    def _paced(self, speed):
        if speed is None:
            return self.walk, self.transfers
        pace = USUAL_KMH / speed
        return self.walk.paced(pace), self.transfers.paced(pace)

    def wire(self, j, path=None, between=None):
        """`j` as sent; without `path`, its legs are not drawn, and without
        `between` its rides do not say where they call on the way. One
        starting on board says it is already being ridden."""
        legs = j.legs
        if j.hurry:
            # at the stop as the bus leaves, should GRACE be what catches it
            walk, ride = legs[0], legs[HURRIED]
            legs = (dataclasses.replace(walk, arr=min(walk.arr, ride.dep)),
                    *legs[1:])
        out = {"dep": int(j.dep), "arr": int(j.arr), "rides": j.rides,
               "live": j.live, "confidence": j.confidence,
               "backup": j.backup,
               "legs": [self._leg(x, path, between, b) for x, b in
                        zip_longest(legs, j.backups, fillvalue=())]}
        if j.aboard:
            out["aboard"] = True
        if j.hurry:
            out["hurry"] = True
        return out

    def _leg(self, leg, path, between, backups):
        out = {"kind": leg.kind, "dep": int(leg.dep), "arr": int(leg.arr),
               "a": self.stop_i[leg.a] if leg.a >= 0 else -1,
               "b": self.stop_i[leg.b] if leg.b >= 0 else -1,
               "pts": path(leg) if path else []}
        if leg.kind == "ride":
            out["route"] = self.route_i.get(leg.route, -1)
            out["veh"] = leg.veh
            out["live"] = leg.live
            out["confidence"] = leg.confidence
            stops = between(leg) if between else None
            if stops is not None:
                out["stops"] = stops
            out["backups"] = [
                {"rides": [self._ride(r, p >= 0)
                           for r, p in zip(b.rides, b.planned)],
                 "arr": int(b.arr), "walk": int(b.walk), "option": b.option}
                for b in self._sent(backups)]
        return out

    def _sent(self, backups):
        """The backups the wire carries: those on routes the catalog has."""
        return [b for b in backups
                if all(r.route in self.route_i for r in b.rides)]

    def _ride(self, r, planned):
        return {"route": self.route_i[r.route], "dep": int(r.dep),
                "arr": int(r.arr), "a": self.stop_i[r.a], "b": self.stop_i[r.b],
                "live": r.live, "planned": planned}

    def _where(self, i, end):
        if i < 0:
            return end
        s = self.tt.net.stops[self.tt.stops[i]]
        return s["lat"], s["lon"]

    def _path(self, leg, origin, dest, arrivals, walk, stretch=1.0):
        """Where the leg goes: the footpath walked, or the stretch of the
        route's line between boarding and alighting. A walk may have been
        timed up to `stretch` times faster than `walk` goes."""
        return geometry.points(geometry.simplify(
            self._line(leg, origin, dest, arrivals, walk, stretch), DETAIL))

    def _line(self, leg, origin, dest, arrivals, walk, stretch=1.0):
        a, b = self._where(leg.a, origin), self._where(leg.b, dest)
        if leg.kind == "walk":
            limit = (leg.arr - leg.dep) * stretch * DRAWN_SLACK + DRAWN_EXTRA
            return network.to_xy(*np.array(walk.path(a, b, limit)).T)
        stretch = self._stretch(leg.route, leg.a, leg.b)
        if stretch is not None:
            return self._shape(*stretch)
        # A tracked vehicle keeps its wire id across the trips it runs next,
        # so one ride can span two patterns and no single shape covers it:
        # draw each stretch on its own shape, hopping straight only between
        # shapes (a layover at a terminus, usually the same place twice).
        seq = self._live_seq(leg, arrivals)
        if seq is not None:
            return np.vstack([self._piece(leg.route, u, v)
                              for u, v in zip(seq, seq[1:])])
        return network.to_xy(*np.array([a, b]).T)

    def _live_seq(self, leg, arrivals):
        """The vehicle's timetable-stop indexes in arrival order, cut to this
        ride; None when the ride is not a tracked vehicle's to draw."""
        if leg.veh is None or arrivals is None:
            return None
        seq = []
        for r in arrivals.of(int(leg.veh)):
            i = self.tt.stop_i.get(self.cat.stops[int(r["stop"])])
            if i is not None:
                seq.append(i)
        try:
            i0 = seq.index(leg.a)
            i1 = seq.index(leg.b, i0 + 1)
        except ValueError:
            return None
        return seq[i0:i1 + 1]

    def _piece(self, route, u, v):
        """The shape between two timetable stops, or straight across when no
        pattern runs one to the other."""
        stretch = self._stretch(route, u, v)
        if stretch is not None:
            return self._shape(*stretch)
        a, b = self._where(u, None), self._where(v, None)
        return network.to_xy(*np.array([a, b]).T)

    def _stretch(self, route, u, v):
        """The first of the route's patterns calling at timetable stop `u` and
        later at `v`: its (shape, stop ids, dist) and where in them the two
        are, or None."""
        at, to = self.tt.stops[u], self.tt.stops[v]
        for sid, ids, dist in self.rides.get(route, {}).values():
            if at not in ids or to not in ids[ids.index(at) + 1:]:
                continue
            i = ids.index(at)
            return sid, ids, dist, i, ids.index(to, i + 1)
        return None

    def _shape(self, sid, ids, dist, i, j):
        d0, d1 = dist[i], dist[j]
        shape = self.tt.net.shapes[sid]
        inner = shape.xy[(shape.cum > d0) & (shape.cum < d1)]
        return np.vstack([shape.at(d0), inner, shape.at(d1)])

    def _between(self, leg, arrivals):
        """The catalog stops a ride calls at after boarding and before getting
        off, in order, from the same pattern its line is drawn along; None
        when nothing says."""
        stretch = self._stretch(leg.route, leg.a, leg.b)
        if stretch is not None:
            _, ids, _, i, j = stretch
            inner = [self.cat.stop_i.get(s, -1) for s in ids[i + 1:j]]
        else:
            seq = self._live_seq(leg, arrivals)
            if seq is None:
                return None
            inner = [self.stop_i[k] for k in seq[1:-1]]
        return [k for k in inner if k >= 0]


def _make(net, log):
    """The two files, built where they are missing or stale: minutes on a
    volume with no footpaths, seconds otherwise. Without the elevation tiles
    the city is walked as if it were flat, and they are asked for again the
    next time."""
    if not footpaths.CACHE.exists():
        log("planner: asking Overpass for the city's footpaths, once")
        footpaths.save()
    if not footpaths.climbed():
        log("planner: fetching the city's elevation, once")
        try:
            footpaths.climb()
        except requests.RequestException as exc:
            log("planner: walking on the level for now -", brief(exc))
    tt, walk = plan.Timetable(net), footpaths.load()
    try:
        why = plan.Transfers.load().stale(tt, walk)
    except FileNotFoundError:
        why = "there is none"
    if why:
        log(f"planner: walking between every pair of stops, once - {why}")
        plan.build_transfers(tt, walk)


def ready(net, cat, log, build=True):
    """The planner for this network, or None. With `build` its files are
    built first where they are missing or stale; blocking, so run it in a
    thread."""
    if build:
        _make(net, log)
    return Planner.maybe(net, cat, log)


async def arrange(state, net, cat, log):
    """Build what is missing in a thread, then install the planner on the app
    state. A failure here disables one endpoint and never the service; while
    it runs, `state.preparing` says the planner is on its way."""
    state.preparing = True
    try:
        planner = await asyncio.to_thread(ready, net, cat, log)
        # a renew that landed meanwhile installed a planner for the newer city
        if cat is state.svc.live.cat:
            state.planner = planner
    except Exception as exc:
        log("planner: giving up on this start -", brief(exc))
    finally:
        state.preparing = False
    if state.planner:
        log("planner: ready")


def _hurry(speed, hurry):
    """The share of the walk's time at `speed` it takes at `hurry`, both km/h
    or None for the usual."""
    usual = USUAL_KMH if speed is None else speed
    return 1.0 if hurry is None else min(usual / hurry, 1.0)
