"""Close options: a way another beats only narrowly, offered when asked for,
and a report that keeps whether it was."""
import dataclasses
from types import SimpleNamespace

from commuterlviv import plan, replay
from commuterlviv.live import journeys, reports
from commuterlviv.live.state import Arrivals
from commuterlviv.plan.ranking import CLOSE_S, _rank

from . import city
from .streets import DOOR

NOW = city.at(city.SEARCH_AT)
KEEP = 8


def _one_ride(walk_s, boards, arr, veh, rides=1):
    """From the door: a walk to a stop, `rides` rides, a walk to the door."""
    legs = [plan.Leg("walk", NOW, NOW + walk_s, -1, 0)]
    for k in range(rides):
        legs.append(plan.Leg("ride", NOW + boards + k, NOW + arr - 60, k, k + 1,
                             "r", veh + k, False, "schedule"))
    legs.append(plan.Leg("walk", NOW + arr - 60, NOW + arr, rides, -1))
    return plan.Journey(tuple(legs), tuple(() for _ in legs))


# as the report "Where is 16?": А27 from a stop 210 s away at the door in 1620 s,
# А16 from one 306 s away, leaving after it and a minute later at the door
BEST = _one_ride(210.0, 240.0, 1620.0, veh=1)
NARROW = _one_ride(306.0, 360.0, 1680.0, veh=2)


def test_a_way_beaten_narrowly_is_offered_only_when_close_options_are_asked():
    assert _rank([BEST, NARROW], KEEP) == [BEST]
    assert _rank([BEST, NARROW], KEEP, close=True) == [BEST, NARROW]


def test_a_way_beaten_by_more_than_close_or_riding_more_is_not_close():
    late = _one_ride(306.0, 360.0, 1620.0 + CLOSE_S + 60.0, veh=2)
    changing = _one_ride(306.0, 360.0, 1680.0, veh=2, rides=2)

    assert _rank([BEST, late], KEEP, close=True) == [BEST]
    assert _rank([BEST, changing], KEEP, close=True) == [BEST]


def test_close_options_keep_every_option_of_a_search_without_them(planner):
    arrivals = city.arrivals(planner.cat, NOW, city.SEARCH_VEH, 1, NOW + 300)
    end = city._point(city.LENGTH)

    usual = planner.journeys(DOOR, end, arrivals, NOW, None, True)
    close = planner.journeys(DOOR, end, arrivals, NOW, None, True, close=True)

    # a backup is marked with its place in the list once it is listed itself,
    # which close options can make it, so the marks are left out
    assert usual and all(_unmarked(j) in map(_unmarked, close) for j in usual)


def _unmarked(journey):
    """`journey` with no backup marked as a listed option (`ranking._listed`)."""
    return dataclasses.replace(journey, backups=tuple(
        tuple(dataclasses.replace(b, option=-1) for b in backs)
        for backs in journey.backups))


def test_a_report_keeps_what_its_search_left_out_and_whether_it_was_close(tmp_path):
    search = {"from": [49.8, 24.0], "to": [49.81, 24.04], "t": NOW, "asked": NOW,
              "speed": None, "hurry": None, "avoid": frozenset({"tram"}),
              "close": True, "timetable": False, "answer": {"options": []},
              "arrivals": Arrivals(NOW),
              "cat": SimpleNamespace(tag="t", stops=["s0"], routes=["r1"])}

    got = reports.read(tmp_path / reports.write(search, "", "u", tmp_path))

    assert (got["avoid"], got["close"], got["timetable"]) == (["tram"], True, False)


def _tracked(journey, veh=99):
    """The same journey ridden on a tracked vehicle."""
    legs = tuple(
        dataclasses.replace(leg, veh=veh, live=True, confidence="live")
        if leg.kind == "ride" else leg
        for leg in journey.legs)
    return dataclasses.replace(journey, legs=legs)


def test_a_timetable_way_does_not_beat_a_tracked_one_out_of_the_list():
    tracked = _tracked(_one_ride(306.0, 360.0, 1680.0, veh=2))

    # BEST is sooner at the door with less walking, on every score but the one
    # that matters: it rests on the timetable alone
    assert _rank([BEST, tracked], KEEP) == [BEST, tracked]


def test_the_best_tracked_way_is_offered_when_timetable_ways_fill_the_list():
    ways = [_one_ride(walk, 240.0 + 60.0 * i, 1620.0 + 80.0 * i, veh=i + 1)
            for i, walk in enumerate((300.0, 200.0, 100.0))]
    tracked = _tracked(_one_ride(400.0, 600.0, 1900.0, veh=9))

    picked = _rank([*ways, tracked], 2)

    assert picked[-1] is tracked


def test_without_the_timetable_no_ride_rests_on_it(planner):
    arrivals = city.arrivals(planner.cat, NOW, city.SEARCH_VEH, 1, NOW + 300)
    end = city._point(city.LENGTH)

    found, _ = planner.search(DOOR, end, arrivals, NOW, timetable=False)

    assert found["options"]
    rides = [leg for option in found["options"] for leg in option["legs"]
             if leg["kind"] == "ride"]
    # tracked rides are still offered; only timetable ones are gone
    assert rides
    assert all(leg["confidence"] in ("live", "terminus") for leg in rides)


def _ridden(planner, monkeypatch, wait):
    """The rides offered without the timetable to somebody leaving `wait` s
    after NOW, one vehicle being tracked then."""
    monkeypatch.setattr(journeys.time, "time", lambda: NOW)
    arrivals = city.arrivals(planner.cat, NOW, city.SEARCH_VEH, 1, NOW + 300)

    found, _ = planner.search(DOOR, city._point(city.LENGTH), arrivals,
                              NOW + wait if wait else None, timetable=False)

    assert found["options"]
    return [leg for option in found["options"] for leg in option["legs"]
            if leg["kind"] == "ride"]


def test_a_later_day_rides_the_timetable_though_it_is_off(planner, monkeypatch):
    rides = _ridden(planner, monkeypatch, 24 * 3600)

    assert rides
    assert {leg["confidence"] for leg in rides} == {"schedule"}


def test_leaving_later_rides_the_timetable_only_past_the_predictions(
        planner, monkeypatch):
    rides = _ridden(planner, monkeypatch, 40 * 60)

    assert rides
    assert all(leg["live"] or leg["dep"] >= NOW + replay.HORIZON for leg in rides)


def test_leaving_now_never_rides_the_timetable_when_it_is_off(planner, monkeypatch):
    rides = _ridden(planner, monkeypatch, 0)

    assert rides
    assert all(leg["confidence"] in ("live", "terminus") for leg in rides)
