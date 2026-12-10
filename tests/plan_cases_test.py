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
from pathlib import Path
from types import SimpleNamespace

import numpy as np
import pytest

from commuterlviv import gtfs, localtime, plan
from commuterlviv.live.state import Arrivals

from . import city
from .streets import DOOR

NOW = city.at(city.SEARCH_AT)
OUT = Path(__file__).parent.parent / "tests" / "plan_cases.json"


def _stripped(answer):
    """The answer as the clients compare it: every leg without its points."""
    options = []
    for opt in answer["options"]:
        legs = [{k: v for k, v in leg.items() if k != "pts"}
                for leg in opt["legs"]]
        options.append({**opt, "legs": legs})
    return {"t": answer["t"], "options": options}


class _Day:
    """A timetable stand-in built from the bundle; identity hashing, as
    `Timetable.on` caches by the timetable."""


def _bundle_city(planner, bundle):
    """The city as a client reads it from the bundle: the rounded footpaths,
    the transfer table, the stops and the calendar. Planning on this is what
    exact parity means, since no client has the full-precision originals."""
    from commuterlviv import walk as footpaths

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
    transfers = plan.Transfers(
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
        plan.Pattern(p["r"], [stop_i[s] for s in p["s"]],
                     np.array(p["t"], dtype=np.float64),
                     np.array(p["v"], dtype=np.int32))
        for p in bundle["patterns"]]
    tt = _Day()
    tt.patterns = patterns
    tt.services = list(bundle["services"])
    tt.calendar = cal
    tt.stops = list(bundle["stopIds"])
    tt.stop_i = stop_i
    tt.net = planner.tt.net
    tt.lat = np.array([planner.tt.lat[stop_i[s]] for s in bundle["stopIds"]])
    tt.lon = np.array([planner.tt.lon[stop_i[s]] for s in bundle["stopIds"]])
    tt.by_route = {}
    for pat in patterns:
        tt.by_route.setdefault(pat.route, []).append(pat)
    from commuterlviv.plan.timetable import _day
    tt.on = lambda midnight: _day(tt, midnight)
    return walk, transfers, tt


def _answer_from_bundle(planner, bundle, case):
    """The server's planned answer on the bundle's own data: the contract the
    client ports are held to, walk times included."""
    walk, transfers, tt = _bundle_city(planner, bundle)
    saved = (planner.tt, planner.walk, planner.transfers)
    planner.tt, planner.walk, planner.transfers = tt, walk, transfers
    try:
        ways = planner.journeys(
            tuple(case["from"]), tuple(case["to"]), None, case["at"],
            case["speed"], True, case["hurry"], frozenset(case["avoid"]),
            case["close"])
        answer = {"t": case["at"], "options": [
            planner.wire(j, None, lambda leg: planner._between(leg, None))
            for j in ways]}
    finally:
        planner.tt, planner.walk, planner.transfers = saved
    return _stripped(answer)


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
        ("door to the far end at night", DOOR, end, city.at(city.NIGHT), 4.5,
         None, (), False),
    ]
    return out


@pytest.fixture
def fixture_data(planner):
    bundle = planner.bundle(NOW)
    assert bundle["v"] == 2
    assert bundle["planner"]["v"] == 1
    constants = bundle["planner"]["constants"]
    assert constants == {
        "changeAhead": list(plan.CHANGE_AHEAD),
        "changeSlack": list(plan.CHANGE_SLACK),
        "backupWindow": plan.BACKUP_WINDOW,
        "grace": plan.GRACE,
        "hurryWalkM": plan.HURRY_WALK_M,
        "nearTie": plan.NEAR_TIE,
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
        "cases": cases,
        "departures": departures,
    }


def test_the_fixture_is_written_and_reread(fixture_data):
    OUT.write_text(json.dumps(fixture_data, separators=(",", ":")))
    reread = json.loads(OUT.read_text())

    assert reread["bundle"]["v"] == 2
    assert any(case["answer"]["options"] for case in reread["cases"])
    assert reread["days"][1] == datetime.datetime(2026, 10, 5).date().isoformat()
    for case in reread["cases"]:
        for opt in case["answer"]["options"]:
            assert all("pts" not in leg for leg in opt["legs"])


def test_the_local_answer_is_stable_across_runs(planner, fixture_data):
    """The same search twice, as the fixture carries it: nothing in a scheduled
    search depends on the wall clock."""
    case = fixture_data["cases"][0]

    once = _answer_from_bundle(planner, fixture_data["bundle"], case)
    twice = _answer_from_bundle(planner, fixture_data["bundle"], case)

    assert once == case["answer"]
    assert twice == once


def test_the_bundle_answer_is_the_full_answer_up_to_walk_rounding(planner,
                                                                  fixture_data):
    """The bundle rounds a footpath's coordinates and seconds, so a walk can
    land on the other side of a whole second. Everything a ride decides - the
    options, their order, stops, rides and rides' times - must still agree
    with the full-precision search, and no walk may move by more than a
    second."""
    for case in fixture_data["cases"]:
        full, _ = planner.search(
            tuple(case["from"]), tuple(case["to"]), None, case["at"],
            case["speed"], case["hurry"], frozenset(case["avoid"]),
            case["close"])
        full = _stripped(full)
        packed = case["answer"]
        assert len(full["options"]) == len(packed["options"]), case["name"]
        for want, got in zip(full["options"], packed["options"]):
            for key in ("dep", "rides", "live", "confidence", "backup",
                        "aboard", "hurry"):
                assert want.get(key) == got.get(key), (case["name"], key)
            # a walk-only option's arrival is its walk's, rounded with it
            slack = 1 if want["legs"][-1]["kind"] == "walk" else 0
            assert abs(want["arr"] - got["arr"]) <= slack, case["name"]
            for a, b in zip(want["legs"], got["legs"]):
                assert (a["kind"], a["a"], a["b"]) == \
                    (b["kind"], b["a"], b["b"]), case["name"]
                if a["kind"] == "walk":
                    assert abs(a["arr"] - b["arr"]) <= 1, case["name"]
                else:
                    for key in ("dep", "arr", "route", "veh", "live"):
                        assert a[key] == b[key], (case["name"], key)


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
