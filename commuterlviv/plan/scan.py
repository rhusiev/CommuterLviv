"""The profile scan backwards from the door, and the slack a change needs."""
import bisect
import dataclasses
import math

import numpy as np

from .journey import Backup, Journey, Leg, _onward
from .ranking import _near, _score


# s of slack a change needs over and above the walk, by how far ahead it is:
# the forecasts of both vehicles miss by more the further out they are. Measured
# on a replay of 2026-09-16..21 (docs/service.md): each is where at most 15% of
# changes between two tracked vehicles broke (15% is chosen, not derived), at
# the middle of its band of 0-2/2-5/5-10/10-15/15-20/20-30/30-45 min ahead, and
# read between them. Copied into the clients' `follow`, for the pace hurrying needs
CHANGE_AHEAD = (60.0, 210.0, 450.0, 750.0, 1050.0, 1500.0, 2250.0)
CHANGE_SLACK = (60.0, 90.0, 150.0, 180.0, 210.0, 270.0, 300.0)
# the same, per whole second ahead, for the scan's inner loop; past the last
# band the slack stays at its last
_SLACK_BY_S = np.interp(np.arange(int(CHANGE_AHEAD[-1]) + 1), CHANGE_AHEAD,
                        CHANGE_SLACK).tolist()

# s after a ride's departure within which another way leaving its stop counts
# as a backup: missing the bus stings less when the next way is soon. Counted
# from the departure, not from the journey's arrival, so every option boarding
# at one stop at one time lists the same ways. Chosen, not derived
BACKUP_WINDOW = 2700.0

# s a tracked vehicle may leave before somebody walking to it gets there and
# still be caught, waving to its driver. Caught only by hurrying, all the
# same: better to hurry than to count on the driver. Chosen, not derived
GRACE = 10.0

# m the first stop may be away for an option only hurrying catches: a dash to
# a bus, not a run across the district. Past this the unhurried journey would
# not be offered at all, so catching it by running would send somebody on a
# route they would never take with time to spare. Chosen, not derived
HURRY_WALK_M = 800.0

# s a tracked vehicle may be predicted to have reached a stop before the search
# and still be caught by somebody within AT_STOP_M of that stop: a prediction is
# up to a minute old when searched with, and a bus stands at its stop a while.
# Caught only by hurrying, all the same. Both chosen, not derived
AT_STOP_S = 20.0
AT_STOP_M = 20.0


def _worth_hurrying(walk_s, cap_s, hurry, duration, ceiling):
    """Whether a journey only hurrying catches is offered.

    `walk_s` is the walk to the first stop at the usual pace and `cap_s` the
    longest such walk a hurry option may ask for (`HURRY_WALK_M`, in seconds at
    that pace): past it, the dash is a commute. `duration` is how long the
    journey takes hurrying and `hurry` the share of the walk that takes, so
    left unhurried it would start `walk_s * (1 - hurry)` earlier and take that
    much longer; it must still beat `ceiling`, the time walking the whole way,
    or nobody would take it with time to spare.
    """
    return walk_s <= cap_s and duration + walk_s * (1 - hurry) < ceiling


def change_slack(ahead):
    """Seconds of slack a change `ahead` s from now needs (`CHANGE_SLACK`)."""
    return _SLACK_BY_S[min(max(int(ahead), 0), len(_SLACK_BY_S) - 1)]


def _quickest(access, hurry):
    """`access`, stop -> seconds walked, as soon as hurrying and waving to the
    driver (GRACE) could get there."""
    return {u: max(t * hurry - GRACE, 0.0) for u, t in access.items()}


def _beside(access, at_stop):
    """The stops of `access` at most `at_stop` seconds away, each reached
    AT_STOP_S before now: a bus predicted there that recently may still stand
    at it."""
    return {u: -AT_STOP_S for u, t in access.items() if t <= at_stop}


class _Profile:
    """The search: a profile connection scan (Dibbelt, Pajor, Strasser and
    Wagner, 2013) run backwards from the door, in which every hop of every
    trip, latest first, learns the earliest door arrival from riding it in at
    most 1, 2 ... `rounds` rides, with every walk capped at each of `caps`
    (longest first) - one scan for all the caps, the i-th at slot
    `i * rounds + rides - 1` - and each stop keeps the departures worth
    boarding.

    Tracked vehicles ride at their predictions, and a scheduled departure a
    tracked vehicle is running is not boarded. A change needs the slack its
    time ahead of `now` does (`change_slack`).
    """

    def __init__(self, hops, trips, trust, transfers, egress, caps, rounds,
                 covered, now):
        self.now = now
        self.hops, self.trips, self.trust = hops, trips, trust
        self.transfers, self.egress = transfers, egress
        self.caps, self.rounds = caps, rounds
        self.n = n = len(caps) * rounds
        none = ((math.inf,) * n, (None,) * n)
        stay = {}       # trip -> per slot, door arrival riding on, and how
        # hop -> the same, how being (alighted, next (hop, slot), walked)
        self.via = {}
        # stop -> latest first: -departure, (door, hop)
        self.deps, self.profile = {}, {}
        self.steps = {}     # stop -> (walked, stop, caps allowing it)
        self.boards = []    # every (stop, departure, hop) boarded
        self.beside = {}    # stop -> see `_beside`
        # stop, and trip, -> its entries of `boards`, built when first asked
        self.at_stop = self.on_trip = None
        for c, (u, v, d, a, t) in enumerate(zip(*hops)):
            door, how = map(list, stay.get(t, none))
            self._alight(c, v, a, door, how)
            self._fewer(door, how)
            self._change(c, v, a, door, how)
            self._fewer(door, how)
            if door[rounds - 1] == math.inf:
                continue
            door, how = tuple(door), tuple(how)
            stay[t] = self.via[c] = door, how
            route, veh, _ = trips[t]
            if veh is not None or d > covered.get((u, route), -math.inf):
                self._board(u, d, c, door)

    def _alight(self, c, v, a, door, how):
        """Off hop `c` at `v` and on foot to the door: a first ride."""
        if (e := self.egress.get(v)) is None:
            return
        rounds = self.rounds
        for cap in range(sum(e <= x for x in self.caps)):
            if a + e < door[cap * rounds]:
                door[cap * rounds], how[cap * rounds] = a + e, (c, None, e)

    def _change(self, c, v, a, door, how):
        """Off hop `c` at `v` and onto the best departure worth boarding at a
        stop in reach: a ride more than that departure's."""
        rounds, deps, profile = self.rounds, self.deps, self.profile
        if (steps := self.steps.get(v)) is None:
            steps = self.steps[v] = sorted(
                (x, w, sum(x <= y for y in self.caps))
                for w, x in [(v, 0.0), *self.transfers.near(v, self.caps[0])])
        slack = change_slack(a - self.now)
        for walk, w, ok in steps:
            x = walk + slack
            # a slot of a shorter cap is never ahead of a longer one's
            if a + x >= door[(ok - 1) * rounds + 1]:
                break
            at = deps.get(w)
            if at is None or at[0] > -(a + x):
                continue
            then, hop = profile[w][bisect.bisect_right(at, -(a + x)) - 1]
            for i in range(ok * rounds):
                if i % rounds and then[i - 1] < door[i]:
                    door[i], how[i] = then[i - 1], (c, (hop[i - 1], i - 1), walk)

    def _fewer(self, door, how):
        """A slot no better than the one with a ride fewer takes that one."""
        rounds = self.rounds
        for i in range(self.n):
            if i % rounds and door[i - 1] <= door[i]:
                door[i], how[i] = door[i - 1], how[i - 1]

    def _board(self, u, d, c, door):
        """Hop `c`, leaving `u` at `d`, among the departures worth boarding
        there if it beats every later one in some slot."""
        self.boards.append((u, d, c))
        at, got = self.deps.setdefault(u, []), self.profile.setdefault(u, [])
        if got:
            last, hop = got[-1]
            best = tuple(map(min, door, last))
            if best == last:
                return
            hop = tuple(c if x < y else h for x, y, h in zip(door, last, hop))
            door = best
        else:
            hop = (c,) * self.n
        if at and at[-1] == -d:
            got[-1] = door, hop
        else:
            at.append(-d)
            got.append((door, hop))

    def chain(self, c, i):
        """The way boarding hop `c` at slot `i`: per ride, the hop boarded,
        the hop alighted from and the seconds walked after it."""
        out = []
        while c is not None:
            e, nxt, walked = self.via[c][1][i]
            out.append((c, e, walked))
            c, i = nxt or (None, 0)
        return tuple(out)

    def ride(self, c, e):
        dep_s, arr_s, dep_t, arr_t, trip_of = self.hops
        route, veh, turns = self.trips[trip_of[c]]
        if veh is None:
            confidence = self.trust.get(route, "schedule")
        else:
            confidence = "terminus" if dep_t[c] >= turns else "live"
        return Leg("ride", dep_t[c], arr_t[e], dep_s[c], arr_s[e], route, veh,
                   veh is not None, confidence)

    def options(self, access, now):
        """For each slot, the soonest door arrival from a stop the origin
        walks to, the shortest walk winning a tie, as a journey with its way."""
        best = {}
        for u, t in sorted(access.items(), key=lambda x: x[1]):
            at = self.deps.get(u)
            if at is None or at[0] > -(now + t):
                continue
            door, hop = self.profile[u][bisect.bisect_right(at, -(now + t)) - 1]
            for i in range(sum(t <= x for x in self.caps) * self.rounds):
                if door[i] < best.get(i, (math.inf,))[0]:
                    best[i] = door[i], u, t, hop[i]
        found = {}
        for i, (_, u, t, c) in best.items():
            way = self.chain(c, i)
            if (u, way) not in found:
                found[(u, way)] = self._journey(u, t, now, way), way
        return list(found.values())

    def hurrying(self, access, hurry, now, found, cap, ceiling, at_stop):
        """The options only hurrying to the first stop catches, as `options`
        gives them: read at the stops reached at `hurry` times the walk of
        `access`, and GRACE sooner, then kept where the first ride leaves
        before the usual walk gets there. One that only GRACE catches must
        ride a tracked vehicle, the only kind known to the second. Each walks
        to its stop at the hurried pace, so a little after the ride leaves for
        one GRACE catches.

        A candidate is kept only when the dash is within `cap` seconds at the
        usual pace and the journey would still beat walking the whole way
        (`ceiling`) unhurried (`_worth_hurrying`). A ride only GRACE catches
        is the same walk ten seconds short, so neither rules it out - unless
        the walk itself is hurried, when it is a dash like any other. So is
        one standing at a stop somebody is beside, at most `at_stop` seconds
        away, which may be predicted there a little before `now` (`_beside`).
        Those are searched apart: as the soonest at the door from any stop,
        a way only the usual walk catches would hide them.
        """
        taken = {way for _, way in found}
        out = []
        for j, way in [*self.options(_quickest(access, hurry), now),
                       *self.options(_beside(access, at_stop), now)]:
            walk, ride, *rest = j.legs
            quick = now + access[walk.b] * hurry
            if way in taken or ride.dep >= now + access[walk.b]:
                continue
            worth = _worth_hurrying(access[walk.b], cap, hurry,
                                    j.arr - j.dep, ceiling)
            if ride.dep < quick:
                if ride.confidence != "live":
                    continue
                if hurry < 1 and not worth:
                    continue
            elif not worth:
                continue
            walk = dataclasses.replace(walk, arr=quick)
            taken.add(way)
            out.append((dataclasses.replace(j, legs=(walk, ride, *rest),
                                            hurry=True), way))
        return out

    def near(self, access, now, found):
        """Per option of `found`, soonest first, a near tie of it (`_near`) as
        `options` gives journeys: the soonest at the door counting the minutes
        walked. It rides no vehicle an option or an earlier near tie rides, as
        that is no other way should the vehicle be late."""
        firsts = sorted((j for j, _ in found if j.rides), key=_score)
        trip_of, ways = self.hops[4], self._earlier(access, now, firsts)
        taken = {trip_of[c] for _, way in found for c, *_ in way}
        out = []
        for o in firsts:
            near = [(_hurried(j), n) for n, (j, way) in enumerate(ways)
                    if _near(o, j.boards, j.arr)
                    and not any(trip_of[c] in taken for c, *_ in way)]
            if near:
                out.append(ways[min(near)[1]])
                taken.update(trip_of[c] for c, *_ in out[-1][1])
        return out

    def close(self, access, now, found):
        """Per stop the origin walks to, its own soonest ways on vehicles no
        way of `found` rides (`_soonest_free`), soonest first, each kept where
        it rides no vehicle one kept before it rides: from a stop `options`
        passed over, on another vehicle, they are what `_rank` keeps when
        beaten narrowly. A stop whose soonest way rides an option's vehicle offers
        its next free one, as on the report of 2026-12-17: А47 the option at the
        stop at hand, А92 there two minutes later was offered nowhere."""
        trip_of = self.hops[4]
        taken = {trip_of[c] for _, way in found for c, *_ in way}
        ways = [x for u, t in access.items()
                for x in self._soonest_free(u, t, now, taken)]
        out = []
        for j, way in sorted(ways, key=lambda x: _score(x[0])):
            trips = {trip_of[c] for c, *_ in way}
            if trips and not trips & taken:
                out.append((j, way))
                taken |= trips
        return out

    def _soonest_free(self, u, t, now, taken):
        """Per slot, the soonest way to the door from `u`, `t` s away, riding
        no trip of `taken`, as `options` gives journeys. Read off every
        boarding at `u`, not its profile: the profile keeps no departure a
        later one beats, and a free bus a taken one beats is the one wanted.
        A tie at the door goes to the later departure, then to the hop the
        scan met first, as the profile breaks it, so with nothing taken this
        is what `options({u: t})` gives."""
        trip_of = self.hops[4]
        catchable = [(d, c) for d, c in self._boarding_at(u) if d >= now + t]
        ways = {}
        for i in range(sum(t <= x for x in self.caps) * self.rounds):
            ranked = sorted((self.via[c][0][i], -d, c) for d, c in catchable)
            for arr, _, c in ranked:
                if arr == math.inf:
                    break
                way = self.chain(c, i)
                if not any(trip_of[h] in taken for h, *_ in way):
                    ways.setdefault(way, None)
                    break
        return [(self._journey(u, t, now, way), way) for way in ways]

    def _boarding_at(self, u):
        """Every (departure, hop) boarded at stop `u`."""
        if self.at_stop is None:
            self.at_stop = {}
            for w, d, c in self.boards:
                self.at_stop.setdefault(w, []).append((d, c))
        return self.at_stop.get(u, ())

    def reboarded(self, access, now, found):
        """Each of `found`, as `options` gives journeys, its first vehicle
        boarded instead at the stop the origin walks least to, among those it
        calls at before it is left and leaves after the walk there; as it was
        where none walks less, or where the move would make it a bus waited
        for with rides added (`_waits`). The door is reached as before, and
        `tied_at` keeps when it left where it was found, so `_rank` judges it
        as it was found. On the report of 2026-12-17 А92 was a near tie of
        А47 boarded a minute's walk away, though it called at the stop at
        hand 12 s after А47.

        Not for a search from on board: there the first walk starts at the
        vehicle's next stop, and the change onto the moved ride would need
        the slack `_on` checks it against."""
        dep_s, _, _, _, trip_of = self.hops
        leaves, out = self._leaves(), []
        for j, way in found:
            (c, e, walked), *rest = way
            # hops are latest first and a trip's later hop first on a tie,
            # so its hops boarded no later than `e` are those from `e` on:
            # a time test would pass a hop of no running time after it
            best = min(((access[u], h) for u, d, h in self._trip_boards(trip_of[c])
                        if h >= e and u in access and now + access[u] <= d),
                       default=None)
            if best is None or best[0] >= access[dep_s[c]]:
                out.append((j, way))
                continue
            moved = ((best[1], e, walked), *rest)
            if self._waits(moved, leaves):
                out.append((j, way))
                continue
            got = self._journey(dep_s[best[1]], best[0], now, moved)
            out.append((dataclasses.replace(got, tied_at=j.boards), moved))
        return out

    def _trip_boards(self, trip):
        """Every (stop, departure, hop) boarded on `trip`."""
        if self.on_trip is None:
            self.on_trip = {}
            trip_of = self.hops[4]
            for b in self.boards:
                self.on_trip.setdefault(trip_of[b[2]], []).append(b)
        return self.on_trip.get(trip, ())

    def _earlier(self, access, now, firsts):
        """Every way from a stop the origin walks to that is a near tie of one
        of `firsts`, but for those `_waits` says waited for a bus with rides
        added: boardings the options pass over, as they leave earlier and
        arrive later."""
        rounds, leaves, out = self.rounds, self._leaves(), {}
        for u, d, c in self.boards:
            if (t := access.get(u)) is None or d < now + t:
                continue
            door = self.via[c][0]
            for i in range(sum(t <= x for x in self.caps) * rounds):
                arr = door[i]
                if arr == math.inf or i % rounds and arr == door[i - 1] or \
                        not any(_near(o, d, arr) for o in firsts):
                    continue
                way = self.chain(c, i)
                if (u, way) not in out and not self._waits(way, leaves):
                    out[(u, way)] = self._journey(u, t, now, way), way
        return list(out.values())

    def _journey(self, u, t, now, way):
        """The walk from the origin to `u`, `t` seconds, then `way`."""
        rides = tuple(self.ride(c, e) for c, e, _ in way)
        return Journey((Leg("walk", now, now + t, -1, u),
                        *_onward(rides, tuple(w for *_, w in way))))

    def backed(self, found):
        """Each journey with, per leg, the other ways to the door from where the
        leg boards: leaving after the chosen departure, by at most
        BACKUP_WINDOW, and searched as the journey was.
        So a route parting from the chosen one short of the door counts, and so
        does one needing a change; the chosen route's next run counts, the
        chosen departure itself not, so a last bus of the day has none. Walks
        have none.

        Each sequence of routes counts once, at its soonest run. A way another
        beats - leaving no sooner, reaching the door no later, in no more rides,
        walking no more and riding no more of the journey's own vehicles - is
        left out: nobody changes twice to arrive with the bus they could have
        waited for. So is a way changing onto a vehicle that, before the way
        leaves it, calls at or a short walk beside a stop the way boarded at,
        no sooner than the way left there and walked over: that bus waited for,
        with rides added.
        """
        after = {}
        for j, _ in found:
            for leg in j.legs:
                if leg.kind == "ride":
                    after[leg.a] = min(leg.dep, after.get(leg.a, math.inf))
        ways = {u: {} for u in after}
        rounds, leaves = self.rounds, self._leaves()
        for u, d, c in self.boards:
            if d <= after.get(u, math.inf):
                continue
            door = self.via[c][0]
            for i, arr in enumerate(door):
                if arr == math.inf or i % rounds and arr == door[i - 1]:
                    continue
                way = self.chain(c, i)
                if not self._waits(way, leaves):
                    ways[u].setdefault(way, (d, arr, sum(w for *_, w in way)))
        return [dataclasses.replace(j, backups=self._backups(j, way, ways))
                for j, way in found]

    def _leaves(self):
        """When each (trip, stop) boarding leaves."""
        trip_of = self.hops[4]
        return {(trip_of[c], u): d for u, d, c in self.boards}

    def _waits(self, way, leaves):
        """Whether a later ride of `way` could have been boarded, short of
        where it is left, at or beside a stop an earlier one boards, after
        leaving then and walking over: `leaves` holds when each (trip, stop)
        boarding left."""
        dep_s, _, dep_t, _, trip_of = self.hops
        return any(dep_t[b] + x <= leaves.get((trip_of[c], w), -math.inf)
                   <= dep_t[e]
                   for k, (c, e, _) in enumerate(way)
                   for b, *_ in way[:k]
                   for w, x in self._beside(dep_s[b]))

    def _beside(self, u):
        """`u` and the stops within the shortest walk cap of it, each with the
        seconds walked there."""
        if (got := self.beside.get(u)) is None:
            got = self.beside[u] = [(u, 0.0), *self.transfers.near(u, self.caps[-1])]
        return got

    def _backups(self, j, way, ways):
        trip_of = self.hops[4]
        mine = dict(zip((trip_of[c] for c, *_ in way),
                        (i for i, leg in enumerate(j.legs) if leg.kind == "ride")))
        out = []
        for leg in j.legs:
            runs = {}
            for back, (d, arr, walked) in ways.get(leg.a, {}).items():
                if leg.kind == "ride" and \
                        leg.dep < d <= leg.dep + BACKUP_WINDOW:
                    routes = tuple(self.trips[trip_of[c]][0] for c, *_ in back)
                    runs.setdefault(routes, []).append((d, arr, walked, back))
            scored = []
            for held in runs.values():
                first = min(held)[0]
                for d, arr, walked, back in held:
                    if d == first:
                        planned = tuple(mine.get(trip_of[c], -1)
                                        for c, *_ in back)
                        scored.append(((d, arr, len(back), walked,
                                        sum(i >= 0 for i in planned)),
                                       back, planned))
            # whatever beats a way sorts before it, so the kept ones are
            # all it needs checking against
            scored.sort(key=lambda s: (-s[0][0], s[0][1:]))
            kept = []
            for s in scored:
                if not any(_beats(k[0], s[0]) for k in kept):
                    kept.append(s)
            out.append(tuple(
                Backup(tuple(self.ride(c, e) for c, e, _ in back), score[1],
                       tuple(w for *_, w in back), planned)
                for score, back, planned in sorted(kept)))
        return tuple(out)


def _hurried(j):
    """Door arrival plus the seconds walked, which settles near ties."""
    return j.arr + j.walking


def _beats(a, b):
    """Whether backup score `a` - departure, door arrival, rides, seconds
    walked, rides on the journey's vehicles - is another than `b` and nowhere
    worse, leaving later being better."""
    return a != b and a[0] >= b[0] and all(x <= y for x, y in zip(a[1:], b[1:]))
