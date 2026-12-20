"""The offline bundle and the planner's answers on the made-up city, as the
clients' ports are checked against: one file both the Dart and the TypeScript
planner tests read. Writes `tests/plan_cases.json`.

Each case is a search the local planner must answer exactly as the server's
does - same options, order, legs, stops, backups and times. `pts` is left out:
where a leg is drawn is a rendering concern, and the ports draw from the same
walk graph separately.

The bundle carries the planner's constants, and this test checks them against
the modules, so a changed limit breaks here before it silently changes what a
client computes.
"""
import datetime
import json
import os
from pathlib import Path

import pytest

from commuterlviv import localtime, plan
from commuterlviv.plan import bundled
from commuterlviv.live.state import Arrivals

from . import city
from .streets import DOOR

NOW = city.at(city.SEARCH_AT)
OUT = Path(__file__).parent.parent / "tests" / "plan_cases.json"


def _answer_from_bundle(planner, bundle, case):
    """The server's answer on the bundle's own data: the contract the client
    ports are held to, walk times included."""
    answer, _ = bundled.answer(
        planner, bundle, origin=tuple(case["from"]), dest=tuple(case["to"]),
        at=case["at"], speed=case["speed"], hurry=case["hurry"],
        avoid=frozenset(case["avoid"]), close=case["close"])
    return bundled.strip_pts(answer)


def _cases():
    end = city._point(city.LENGTH)
    middle = city._point(city.GAP_M * (city.STOPS // 2))
    near = city._point(city.GAP_M)
    out = [
        ("door to the far end", DOOR, end, NOW, 4.5, None, (), False),
        ("door to the far end, hurrying", DOOR, end, NOW, 4.5, 10.0, (),
         False),
        ("door to the far end, walking fast", DOOR, end, NOW, 6.5, None, (),
         False),
        ("door to the far end, leaving later", DOOR, end, NOW + 1800, 4.5,
         None, (), False),
        ("door to the far end, close options", DOOR, end, NOW, 4.5, None, (),
         True),
        ("door to the middle stop", DOOR, middle, NOW, 4.5, None, (), False),
        ("door to the next stop", DOOR, near, NOW, 4.5, None, (), False),
        ("door to the door", DOOR, DOOR, NOW, 4.5, None, (), False),
        ("door to the far end, no buses", DOOR, end, NOW, 4.5, None, ("bus",),
         False),
        ("from the start of the road", city._point(0.0), end, NOW, 4.5, None,
         (), False),
        ("off the footpaths at the door", DOOR, (city.LAT + 0.02, city.LON),
         NOW, 4.5, None, (), False),
        ("past the far end, off the footpaths", city._point(city.LENGTH + 200),
         end, NOW, 4.5, None, (), False),
        ("door to the far end at night", DOOR, end, city.at(city.NIGHT), 4.5,
         None, (), False),
    ]
    return out


@pytest.fixture
def fixture_data(planner):
    bundle = planner.bundle(NOW)
    assert bundle["v"] == 2
    assert bundle["planner"]["v"] == 2
    constants = bundle["planner"]["constants"]
    assert constants == {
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
    }
    _, midnight = plan._seconds_since_midnight(NOW)
    day = datetime.datetime.fromtimestamp(midnight, localtime.TZ).date()
    cases = []
    for name, origin, dest, at, speed, hurry, avoid, close in _cases():
        case = {
            "name": name,
            "from": list(origin),
            "to": list(dest),
            "at": at,
            "speed": speed,
            "hurry": hurry,
            "avoid": list(avoid),
            "close": close,
        }
        case["answer"] = _answer_from_bundle(planner, bundle, case)
        cases.append(case)
    departures = [
        {"route": route, "stop": stop, "now": now,
         "dep": planner.departures(route, stop, now)}
        for route, stop, now in [
            ("r1", "s0", NOW), ("r1", "s2", NOW), ("r1", "s4", NOW),
            ("r1", "s0", city.at(city.NIGHT)),
        ]
    ]
    return {
        "now": NOW,
        "midnight": midnight,
        "days": [(day + datetime.timedelta(days=d)).isoformat()
                 for d in (-1, 0, 1)],
        "bundle": bundle,
        "catalog": json.loads(planner.cat.body),
        "cases": cases,
        "departures": departures,
    }


def test_the_committed_fixture_is_current(fixture_data):
    """The clients read the committed file, so a server change that moves an
    answer must regenerate it in the same commit. `REGEN_PLAN_CASES=1 pytest
    tests/plan_cases_test.py` rewrites it; the default run only compares."""
    committed = json.loads(OUT.read_text())
    if os.environ.get("REGEN_PLAN_CASES"):
        OUT.write_text(json.dumps(fixture_data, separators=(",", ":")))
        return

    assert fixture_data["bundle"]["v"] == 2
    assert any(case["answer"]["options"] for case in fixture_data["cases"])
    assert fixture_data["days"][1] ==         datetime.datetime(2026, 10, 5).date().isoformat()
    for case in fixture_data["cases"]:
        for opt in case["answer"]["options"]:
            assert all("pts" not in leg for leg in opt["legs"])
    assert committed == fixture_data, (
        "tests/plan_cases.json is stale; regenerate it with "
        "REGEN_PLAN_CASES=1 pytest tests/plan_cases_test.py"
    )


def test_the_local_answer_is_stable_across_runs(planner, fixture_data):
    """The same search twice, as the fixture carries it: nothing in a scheduled
    search depends on the wall clock."""
    case = fixture_data["cases"][0]

    once = _answer_from_bundle(planner, fixture_data["bundle"], case)
    twice = _answer_from_bundle(planner, fixture_data["bundle"], case)

    assert once == case["answer"]
    assert twice == once


def test_a_scheduled_search_stands_on_the_timetable(planner):
    end = city._point(city.LENGTH)
    answer, _ = planner.search(DOOR, end, None, NOW, 4.5, None, frozenset(),
                               False)

    confidences = {leg.get("confidence") for opt in answer["options"]
                   for leg in opt["legs"] if leg["kind"] == "ride"}
    assert confidences <= {"schedule"}
    assert all(leg.get("live") is False for opt in answer["options"]
               for leg in opt["legs"] if leg["kind"] == "ride")


def test_a_search_with_live_arrivals_still_answers_the_same_shape(planner):
    """S4's snapshot feeds the same search; with none, the timetable alone is
    enough (the parity contract the clients are held to)."""
    end = city._point(city.LENGTH)
    answer, _ = planner.search(DOOR, end, Arrivals(NOW), NOW, 4.5, None,
                               frozenset(), False)

    assert answer["options"]


def test_an_off_graph_stop_keeps_the_bundle_valid_json(planner):
    """Two stops in Lviv are off the walked graph. Their step-on point has no
    coordinates (`u` -1), and NaN is not JSON: a client's parser would refuse
    the whole bundle. The stop's own latitude and longitude go instead."""
    import numpy as np

    stands = planner.transfers.stands
    at = stands._replace(
        lat=np.where(np.arange(len(stands.lat)) == 0, np.nan, stands.lat),
        lon=np.where(np.arange(len(stands.lon)) == 0, np.nan, stands.lon),
        u=np.where(np.arange(len(stands.u)) == 0, -1, stands.u))
    transfers = plan.Transfers(
        at, planner.transfers.to, planner.transfers.cost,
        planner.transfers.start, "", "", "")
    saved, planner.transfers = planner.transfers, transfers
    try:
        bundle = planner.bundle(NOW)
    finally:
        planner.transfers = saved

    assert bundle["at"]["u"][0] == -1
    assert bundle["at"]["lat"][0] == planner.tt.lat[0]
    # the strictest guard: no NaN or Infinity anywhere in the body
    json.dumps(bundle, allow_nan=False)


def test_the_parity_tool_writes_the_same_shape(planner, tmp_path):
    """`python -m commuterlviv plan --parity` writes what a client's port is
    measured against on the real city; on the made-up one it must agree with
    the committed fixture's shape."""
    from commuterlviv.plan.cli import _write_parity

    out = tmp_path / "parity.json"
    _write_parity(planner, out, 3, NOW)
    got = json.loads(out.read_text())

    assert got["bundle"]["v"] == 2
    assert got["days"] == ["2026-10-04", "2026-10-05", "2026-10-06"]
    assert len(got["cases"]) == 3
    for case in got["cases"]:
        assert set(case) == {"name", "from", "to", "at", "speed", "hurry",
                             "avoid", "close", "answer"}
        for opt in case["answer"]["options"]:
            assert all("pts" not in leg for leg in opt["legs"])


def test_the_offline_tag_names_the_whole_plan(planner, monkeypatch):
    """The tag is over the body without `built`: trips, calendar, versions and
    the planner's constants all move it, so a client is never told 304 while
    holding a timetable the server no longer plans with."""
    from commuterlviv.live import journeys as live

    same = live.Planner(planner.tt, planner.walk, planner.transfers,
                        planner.cat)
    assert same.offline_tag == planner.offline_tag

    monkeypatch.setattr(live, "PLANNER_VERSION", 99)
    other = live.Planner(planner.tt, planner.walk, planner.transfers,
                         planner.cat)
    assert other.offline_tag != planner.offline_tag
