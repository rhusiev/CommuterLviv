"""When a line leaves a stop today, by the timetable, for the open line's
hours and how often it runs."""
from . import city

NOW = city.at(city.SEARCH_AT)


def test_a_line_leaves_its_first_stop_on_every_trip_that_way(planner):
    got = planner.departures(city.ROUTE, "s0", NOW)

    out = sorted(city.at(dep) for trip, sid, dep in city.TRIPS + city.FLEET
                 if sid == "out")
    assert got == out


def test_a_trip_ending_at_the_stop_does_not_leave_it(planner):
    got = planner.departures(city.ROUTE, f"s{city.STOPS - 1}", NOW)

    assert got == [city.at(city.DEPARTS["t2"])]


def test_a_stop_or_route_the_timetable_lacks_has_no_departures(planner):
    assert planner.departures(city.ROUTE, "nowhere", NOW) == []
    assert planner.departures("no-such-route", "s0", NOW) == []


def test_the_offline_bundle_answers_departures_like_the_planner(planner):
    import datetime
    import json

    from commuterlviv import localtime

    bundle = json.loads(json.dumps(planner.bundle(NOW)))
    assert bundle["v"] == 2
    assert bundle["planner"]["v"] == 1
    assert bundle["catalog"] == planner.cat.tag

    def runs(service, day):
        key = day.strftime("%Y%m%d")
        changed = bundle["calendar"]["changed"].get(key, {})
        if service in changed:
            return changed[service]
        days, first, last = bundle["calendar"]["weekly"].get(service, [[], "", ""])
        return day.weekday() in days and first <= key <= last

    def from_bundle(route, stop, now):
        midnight = localtime.midnight(now)
        today = datetime.datetime.fromtimestamp(midnight).date()
        out = set()
        for pat in bundle["patterns"]:
            if pat["r"] != route or stop not in pat["s"][:-1]:
                continue
            col = pat["s"].index(stop)
            for day, shift in [(today - datetime.timedelta(days=1), -localtime.DAY_S),
                               (today, 0.0)]:
                running = [runs(sv, day) for sv in bundle["services"]]
                for t, sv in zip(pat["t"], pat["v"]):
                    at = t[col] + shift if running[sv] else -1
                    if at >= 0:
                        out.add(int(at + midnight))
        return sorted(out)

    for stop in ["s0", f"s{city.STOPS // 2}", f"s{city.STOPS - 1}"]:
        for at in [NOW, NOW + localtime.DAY_S]:
            assert from_bundle(city.ROUTE, stop, at) == \
                planner.departures(city.ROUTE, stop, at)
