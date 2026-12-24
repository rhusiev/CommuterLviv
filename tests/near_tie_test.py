"""Which other vehicles a search offers beside an option's: an earlier bus at
the door with it, the option's rival boarded at the stop at hand, and a stop's
next bus when its soonest is the option's. Each case is the shape of a
production report, on the made-up city's line with made-up vehicles."""
import dataclasses

import numpy as np

from commuterlviv import plan
from commuterlviv.live.state import ETA, Arrivals
from commuterlviv.plan.ranking import _rank
from commuterlviv.plan.scan import _Profile

from . import city
from .streets import DOOR

NOW = city.at(city.SEARCH_AT)
END = city._point(city.LENGTH)
# 400 m along the road: 100 m short of Stop 1, 400 m past Stop 0
BETWEEN = city._point(city.GAP_M - 100.0)


def _arrivals(cat, runs):
    """The boards at NOW with each vehicle of `runs` calling at
    `(stop number, seconds after NOW)` in turn."""
    rows = [(cat.stop_i[f"s{stop}"], cat.route_i[city.ROUTE], veh, NOW + after, 0, 0)
            for veh, calls in runs.items() for stop, after in calls]
    eta = np.sort(np.array(rows, ETA), order="stop")
    start = np.searchsorted(eta["stop"], np.arange(len(cat.stops) + 1))
    return Arrivals(NOW, eta, start)


def _line(first, at, leg):
    """Calls from Stop `first` to the end of the line, at `at` s after NOW and
    `leg` s apart."""
    return [(stop, at + (stop - first) * leg) for stop in range(first, city.STOPS)]


def _firsts(planner, origin, runs, close=False):
    """Per option, its first ride's vehicle and the stop it boards at."""
    found = planner.journeys(origin, END, _arrivals(planner.cat, runs), NOW,
                             None, True, close=close, timetable=False)
    rides = (next((leg for leg in j.legs if leg.kind == "ride"), None)
             for j in found)
    return [(leg.veh, planner.cat.stops[leg.a]) for leg in rides if leg]


def test_an_earlier_bus_at_the_door_with_the_option_is_offered_beside_it(planner):
    # as on 2026-12-20: А51 leaving 310 s before Тр38, 15 s behind it at the door
    slow = _line(0, 60.0, 250.0)                  # at the end at 1060
    fast = _line(0, 660.0, (1045.0 - 660.0) / 4)  # at the end at 1045

    got = _firsts(planner, city._point(0.0), {1: slow, 2: fast})

    assert got == [(2, "s0"), (1, "s0")]


def test_an_earlier_bus_well_behind_at_the_door_is_not(planner):
    slow = _line(0, 60.0, 265.0)                  # at the end at 1120
    fast = _line(0, 660.0, (1045.0 - 660.0) / 4)

    got = _firsts(planner, city._point(0.0), {1: slow, 2: fast})

    assert got == [(2, "s0")]


def test_a_near_tie_boards_where_its_bus_calls_closest_to_the_origin(planner):
    # as on 2026-12-17: А92 a near tie of А47 at a stop a walk away, though it
    # calls at the one at hand 10 s after А47
    rival = [(0, 500.0), *_line(1, 600.0, 100.0)]  # at the end at 900
    option = _line(1, 590.0, 90.0)                  # at the end at 860

    got = _firsts(planner, BETWEEN, {1: rival, 2: option})

    assert got == [(2, "s1"), (1, "s1")]


def test_a_stop_whose_soonest_bus_is_the_option_offers_its_next_as_close(planner):
    # as on 2026-12-17: А92 two minutes after А47 at the stop at hand, at the
    # door within CLOSE_S of it, and gone from the other stop before the walk
    # there ends
    option = _line(1, 200.0, 100.0)                 # at the end at 500
    later = [(0, 250.0), *_line(1, 350.0, 100.0)]   # at the end at 650
    runs = {1: option, 2: later}

    assert _firsts(planner, BETWEEN, runs) == [(1, "s1")]
    assert _firsts(planner, BETWEEN, runs, close=True) == [(1, "s1"), (2, "s1")]


def test_a_close_option_is_a_free_bus_a_taken_one_overtakes(planner):
    # leaving 480 s before the option and 120 s behind it at the door: no near
    # tie, but within CLOSE_S, and kept by no profile, as the option beats it
    option = _line(1, 600.0, 100.0)               # at the end at 900
    overtaken = _line(1, 120.0, 300.0)            # at the end at 1020
    runs = {1: option, 2: overtaken}

    assert _firsts(planner, BETWEEN, runs) == [(1, "s1")]
    assert _firsts(planner, BETWEEN, runs, close=True) == [(1, "s1"), (2, "s1")]


def test_with_nothing_taken_a_stop_offers_what_the_scan_gives_from_it(
        planner, monkeypatch):
    # `_soonest_free` reads every boarding, `options` the profile: where no
    # vehicle is taken they must agree, ways and order. Checked on each scan
    # a close search builds, from each stop its origin walks to
    real, seen = _Profile.close, []

    def checked(scan, access, now, found):
        for u, t in access.items():
            assert scan._soonest_free(u, t, now, set()) == \
                scan.options({u: t}, now)
            seen.append(u)
        return real(scan, access, now, found)

    monkeypatch.setattr(_Profile, "close", checked)
    arrivals = city.arrivals(planner.cat, NOW, city.SEARCH_VEH, 1, NOW + 300)
    for origin in (BETWEEN, city._point(0.0), DOOR):
        planner.journeys(origin, END, arrivals, NOW, None, True, close=True)

    assert seen


def test_a_ride_is_not_moved_to_board_past_where_it_is_left():
    # One trip: Stop 0 to Stop 1 in no time, then on to Stop 2. A ride off at
    # Stop 1 cannot board at Stop 1, though the hop from there leaves no later
    # than the one it is left from. Only the hops, boardings and trips the
    # move reads are set: building a whole profile cannot place a hop of no
    # running time before a change near the origin on the made-up line
    scan = object.__new__(_Profile)
    # latest first, a trip's later hop first on a tie
    scan.hops = ([1, 0], [2, 1], [NOW + 100, NOW + 100], [NOW + 200, NOW + 100],
                 [0, 0])
    scan.trips = [("r", 1, float("inf"))]
    scan.trust = {}
    scan.boards = [(1, NOW + 100, 0), (0, NOW + 100, 1)]
    scan.at_stop = scan.on_trip = None
    way = ((1, 1, 0.0),)
    found = [(scan._journey(0, 60.0, NOW, way), way)]

    assert scan.reboarded({0: 60.0, 1: 0.0}, NOW, found) == found


def _ride(boards, arr):
    """A ride from the stop at the origin, `boards` and `arr` s after NOW."""
    return plan.Journey((plan.Leg("ride", NOW + boards, NOW + arr, 0, -1, "r", 1,
                                  True, "live"),), ((),))


def test_a_near_tie_boarded_later_nearer_the_origin_stays_one():
    option, rival = _ride(590.0, 860.0), _ride(600.0, 900.0)
    tied = dataclasses.replace(rival, tied_at=NOW + 500.0)

    assert _rank([option, rival], 8) == [option]
    assert _rank([option, tied], 8) == [option, tied]
