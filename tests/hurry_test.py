"""Journeys caught only by hurrying to the first stop, on the made-up city:
from the door up the side street to the middle stop, then out along the road
to the end of the line."""
import math

import numpy as np
import pytest

from commuterlviv import plan
from commuterlviv.plan import scan
from commuterlviv.live import app
from commuterlviv.live.state import Arrivals

from . import city
from .streets import DOOR, MIDDLE

NOW = city.at(city.SEARCH_AT)
VEH = city.SEARCH_VEH
END = city._point(city.LENGTH)
USUAL_KMH = 5.0
# fast enough to halve the walk to the middle stop
HURRY_KMH = 2 * USUAL_KMH
# s a vehicle leaves before somebody walking at the usual pace gets there:
# within GRACE, then past it and caught only at the hurry pace
WAVED_S = plan.GRACE / 2
RUN_FOR_S = 30.0


def _arrivals(cat, at_middle):
    """Vehicle VEH on its way out, at the middle stop at `at_middle` and on to
    the end of the line at the timetable's pace."""
    return city.arrivals(cat, NOW, VEH, MIDDLE, at_middle)


def _walk_to_middle(planner, now=NOW):
    """s walked from the door to the middle stop at USUAL_KMH."""
    found = planner.journeys(DOOR, END, _arrivals(planner.cat, 0), now,
                             USUAL_KMH, True)
    middle = planner.tt.stop_i[f"s{MIDDLE}"]
    walk = next(j.legs[0] for j in found if j.rides and j.legs[0].b == middle)
    return walk.arr - walk.dep


def _search(planner, before_s, hurry=None, now=NOW):
    """The options on the wire with VEH leaving the middle stop `before_s`
    before somebody walking there at the usual pace gets there."""
    at = int(now + _walk_to_middle(planner, now) - before_s)
    found, ways = planner.search(DOOR, END, _arrivals(planner.cat, at), now,
                                 USUAL_KMH, hurry)
    return found["options"], ways


def _on_veh(options):
    return [o for o in options if any(x.get("veh") == VEH for x in o["legs"])]


def test_a_tracked_bus_missed_by_less_than_the_grace_is_a_hurry_option(planner):
    options, _ = _search(planner, WAVED_S)

    caught = _on_veh(options)
    assert caught and all(o.get("hurry") for o in caught)
    walk, ride = caught[0]["legs"][:2]
    assert walk["arr"] == ride["dep"]


def test_a_bus_the_usual_walk_catches_needs_no_hurrying(planner):
    options, _ = _search(planner, -RUN_FOR_S)

    caught = _on_veh(options)
    assert caught and not any(o.get("hurry") for o in caught)


def test_a_bus_missed_by_more_than_the_grace_needs_a_hurry_pace(planner):
    calm, _ = _search(planner, RUN_FOR_S)
    hurried, _ = _search(planner, RUN_FOR_S, HURRY_KMH)

    assert _on_veh(calm) == []
    caught = _on_veh(hurried)
    assert caught and all(o.get("hurry") for o in caught)
    walk, ride = caught[0]["legs"][:2]
    assert walk["arr"] <= ride["dep"]


AT_MIDDLE = city._point(MIDDLE * city.GAP_M)


def _due_at_middle(planner, ago_s, origin):
    """The options on the wire from `origin` with VEH predicted at the middle
    stop `ago_s` before the search."""
    found, _ = planner.search(origin, END,
                              _arrivals(planner.cat, int(NOW - ago_s)), NOW,
                              USUAL_KMH, None)
    return found["options"]


def test_a_bus_due_at_the_stop_just_before_the_search_is_offered_beside_it(
        planner):
    caught = _on_veh(_due_at_middle(planner, plan.AT_STOP_S / 2, AT_MIDDLE))

    assert caught and all(o.get("hurry") for o in caught)
    walk, ride = caught[0]["legs"][:2]
    assert ride["dep"] < NOW and walk["dep"] <= walk["arr"] <= NOW


def test_a_bus_due_at_the_stop_longer_ago_is_gone(planner):
    late = _due_at_middle(planner, plan.AT_STOP_S + plan.GRACE, AT_MIDDLE)

    assert _on_veh(late) == []


def test_a_bus_due_at_the_stop_just_before_the_search_is_gone_further_off(
        planner):
    # the door is a side street's walk from the middle stop
    assert _on_veh(_due_at_middle(planner, plan.AT_STOP_S / 2, DOOR)) == []


class _Stub:
    """Just the `options` call `hurrying` makes on the profile."""
    def __init__(self, j):
        self.j = j

    def options(self, access, now):
        return [(self.j, ("way",))]


def _waved(walk_s, hurry, ride_dep):
    """A journey walking to stop 7 at `hurry` times `walk_s` and riding a
    tracked bus that leaves `ride_dep` s after now, 5 s before it gets there."""
    ride = plan.Leg("ride", ride_dep, ride_dep + 600, 7, 9, "r1", 1, True,
                    "live")
    walk = plan.Leg("walk", 0.0, walk_s * hurry - plan.GRACE, -1, 7)
    return plan.Journey((walk, ride))


def test_a_wave_at_the_end_of_a_long_run_is_not_a_hurry_option():
    # 1000 s of walking at the usual pace, past the 576 s dash cap, and a
    # tracked bus leaving 5 s before the hurried walk gets there: waving does
    # not make it a hurry option
    j = _waved(walk_s=1000.0, hurry=0.5, ride_dep=495.0)

    assert scan._Profile.hurrying(_Stub(j), {7: 1000.0}, 0.5, 0.0, [], 576.0,
                                  math.inf, 0.0) == []


def test_a_wave_at_the_end_of_a_short_run_is_still_a_hurry_option():
    j = _waved(walk_s=400.0, hurry=0.5, ride_dep=195.0)

    got = scan._Profile.hurrying(_Stub(j), {7: 400.0}, 0.5, 0.0, [], 576.0,
                                 math.inf, 0.0)

    assert len(got) == 1 and got[0][0].hurry


def test_a_wave_without_a_hurry_pace_keeps_the_long_walk():
    # no hurry pace: the walk is the same one the traveller would take anyway
    j = _waved(walk_s=1000.0, hurry=1.0, ride_dep=995.0)

    got = scan._Profile.hurrying(_Stub(j), {7: 1000.0}, 1.0, 0.0, [], 576.0,
                                 math.inf, 0.0)

    assert len(got) == 1 and got[0][0].hurry


def test_a_journey_that_loses_to_walking_unhurried_is_not_offered_at_all():
    # five minutes of running to catch a ride reaching the door in 34 minutes,
    # where walking takes 35: unhurried the journey takes 39 and nobody takes
    # it. The same journey arriving in 25 does not lose to the walk
    assert not scan._worth_hurrying(walk_s=600.0, cap_s=640.0, hurry=0.5,
                                    duration=2040.0, ceiling=2100.0)
    assert scan._worth_hurrying(walk_s=600.0, cap_s=640.0, hurry=0.5,
                                duration=1500.0, ceiling=2100.0)


def test_a_walk_past_the_dash_is_not_hurried_whatever_it_catches():
    assert not scan._worth_hurrying(walk_s=900.0, cap_s=640.0, hurry=0.5,
                                    duration=1000.0, ceiling=math.inf)


def test_a_scheduled_bus_is_not_caught_by_waving(planner):
    first = city.at(city.FLEET[0][2]) + MIDDLE * city.LEG_S
    walked = _walk_to_middle(planner)
    # the soonest scheduled run leaving the middle stop after NOW
    runs = np.ceil((NOW + walked - first) / city.HEADWAY_S)
    dep = first + runs * city.HEADWAY_S
    now = dep - walked + WAVED_S
    empty = _arrivals(planner.cat, 0)
    empty = Arrivals(now, empty.eta[:0], np.zeros_like(empty.start))

    found, _ = planner.search(DOOR, END, empty, now, USUAL_KMH)

    assert not any(o.get("hurry") for o in found["options"])


def test_hurry_options_leave_the_calm_ones_be(planner):
    calm, _ = _search(planner, RUN_FOR_S)
    hurried, _ = _search(planner, RUN_FOR_S, HURRY_KMH)

    assert [o for o in hurried if not o.get("hurry")] == calm


def test_a_backup_of_a_hurried_ride_walks_at_the_usual_pace(planner):
    options, ways = _search(planner, WAVED_S)
    option = next(k for k, o in enumerate(options) if o.get("hurry"))
    leg = next(k for k, x in enumerate(options[option]["legs"])
               if x.get("backups"))

    at = int(NOW + _walk_to_middle(planner) - WAVED_S)
    got = planner.backup(DOOR, END, _arrivals(planner.cat, at), USUAL_KMH, None,
                         ways[option], leg, 0)

    assert "hurry" not in got
    walk = got["legs"][0]
    assert walk["arr"] - walk["dep"] == pytest.approx(_walk_to_middle(planner),
                                                      abs=1)


@pytest.mark.parametrize("raw, kmh", [
    (None, None), ("", None), ("9", 9.0), ("x", None), ("0.1", None),
    (str(app.HURRY_KMH[1] + 1), None),
])
def test_the_plan_endpoint_reads_the_hurry_pace(raw, kmh):
    got, why = app._kmh(raw, "hurry", app.HURRY_KMH)

    assert got == kmh
    assert (why is None) == (kmh is not None or not raw)
