"""`python -m commuterlviv plan`: build the transfer table once, try one
search, or write the scheduled answers a client's port is measured against."""
import datetime
import json
import random
import time
from itertools import zip_longest

from .. import localtime, network, walk as footpaths
from .cache import load
from .search import journeys
from .timetable import Timetable, _seconds_since_midnight
from .transfers import build_transfers


def main(argv):
    """`python -m commuterlviv plan --build` once, then
    `python -m commuterlviv plan LAT,LON LAT,LON` to try one, or
    `plan --parity OUT [--count 200]` for the clients' parity file."""
    net = network.load()
    if "--build" in argv:
        tt = Timetable(net)
        print(f"{len(tt.patterns)} patterns over {len(tt.stops)} stops")
        print("walking between every pair of stops")
        print(build_transfers(tt, footpaths.load()))
        return
    if "--parity" in argv:
        count = 200
        if "--count" in argv:
            count = int(argv[argv.index("--count") + 1])
        out = argv[argv.index("--parity") + 1]
        _parity(net, out, count)
        return
    if len(argv) < 2:
        print("usage: plan LAT,LON LAT,LON  |  plan --build  |  "
              "plan --parity OUT [--count N]")
        return
    origin, dest = [tuple(float(x) for x in a.split(",")) for a in argv[:2]]
    tt, walk, transfers = load(net)
    now = time.time()
    began = time.perf_counter()
    out = journeys(tt, walk, transfers, origin, dest, now)
    print(f"{len(out)} options in {1e3 * (time.perf_counter() - began):.0f} ms")
    for j in out:
        print(f"\n{_clock(j.dep)} -> {_clock(j.arr)}  "
              f"{(j.arr - j.dep) / 60:.0f} min, {j.rides} rides")
        for leg, backs in zip_longest(j.legs, j.backups, fillvalue=()):
            where = ("the door" if leg.b < 0
                     else net.stops[tt.stops[leg.b]]["name"])
            if leg.kind == "walk":
                print(f"  walk {(leg.arr - leg.dep) / 60:.0f} min to {where}")
            else:
                short = net.routes[leg.route]["short"]
                tag = "live" if leg.live else "timetable"
                print(f"  {_clock(leg.dep)} {short} to {where} "
                      f"({_clock(leg.arr)}, {tag})")
                for back in backs:
                    shorts = " > ".join(net.routes[r.route]["short"]
                                        for r in back.rides)
                    also = (f", option {back.option + 1}"
                            if back.option >= 0 else "")
                    print(f"    or {_clock(back.rides[0].dep)} {shorts}, "
                          f"at the door {_clock(back.arr)}{also}")


def _parity(net, out, count):
    """The same file `tests/plan_cases_test.py` writes on the made-up city,
    from the real one: the bundle, a seed-fixed set of searches and the
    server's scheduled answers. A client's port reads it with CLV_PLAN_CASES
    and must answer every case the same."""
    from ..live import journeys as live
    from ..live.state import Catalog

    tt, walk, transfers = load(net)
    planner = live.Planner(tt, walk, transfers, Catalog(net))
    _write_parity(planner, out, count, time.time())


def _write_parity(planner, out, count, now):
    """The parity file for a built planner, at a fixed `now`."""
    tt = planner.tt
    net = tt.net
    _, midnight = _seconds_since_midnight(now)
    day = datetime.datetime.fromtimestamp(midnight, localtime.TZ).date()
    bundle = planner.bundle(now)
    rng = random.Random(20261210)
    stops = [s for s in net.stops.values() if s["lat"]]
    cases = []
    for k in range(count):
        a, b = rng.sample(stops, 2)
        jitter = lambda s: (s["lat"] + rng.uniform(-0.0006, 0.0006),
                            s["lon"] + rng.uniform(-0.0006, 0.0006))
        origin, dest = jitter(a), jitter(b)
        at = now + rng.choice([0, 0, 300, 900, 1800, 3600])
        speed = rng.choice([4.5, 4.5, 5.0, 6.5])
        hurry = rng.choice([None, None, 10.0])
        close = rng.random() < 0.25
        answer, _ = planner.search(origin, dest, None, at, speed, hurry,
                                   frozenset(), close)
        cases.append({
            "name": f"{k}: {a['name']} to {b['name']}",
            "from": list(origin), "to": list(dest), "at": at,
            "speed": speed, "hurry": hurry, "avoid": [], "close": close,
            "answer": {"t": answer["t"], "options": [
                {**opt, "legs": [{k: v for k, v in leg.items() if k != "pts"}
                                 for leg in opt["legs"]]}
                for opt in answer["options"]]},
        })
        if (k + 1) % 25 == 0:
            print(f"{k + 1} of {count}")
    payload = {
        "now": now,
        "midnight": midnight,
        "days": [(day + datetime.timedelta(days=d)).isoformat()
                 for d in (-1, 0, 1)],
        "bundle": bundle,
        "cases": cases,
        "departures": [],
    }
    with open(out, "w") as fh:
        json.dump(payload, fh, separators=(",", ":"))
    print(f"{count} searches written to {out}")



def _clock(t):
    return datetime.datetime.fromtimestamp(t, localtime.TZ).strftime("%H:%M")
