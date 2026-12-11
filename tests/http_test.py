"""The service end to end over HTTP and its websocket: a made-up feed polled
in real time, a user registered, the map and the boards read as a client would."""
import dataclasses
import json
import time
from types import SimpleNamespace

import pytest
from starlette.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from commuterlviv import network
from commuterlviv.live import admin, app, journeys, quiet, wire

from . import city, service

ORIGIN = "http://testserver"
WAIT_S = 15.0
NEAR_DEG = 1e-3
CLIENT = ("127.0.0.1", 50000)     # the peer the app sees; it stores it as an inet


@pytest.fixture
def feed(monkeypatch, tmp_path):
    return service.isolate(monkeypatch, tmp_path)


@pytest.fixture
def judged(feed, monkeypatch):
    """A planner whose timetable `quiet.judge` finds the vehicles quiet for;
    to be asked for before `client`, which starts the service."""
    tt = object()
    monkeypatch.setattr(journeys.Planner, "maybe",
                        classmethod(lambda *a: SimpleNamespace(tt=tt)))
    monkeypatch.setattr(quiet, "judge", lambda reporting, got, now: got is tt)


@pytest.fixture
def client(feed, net, database):
    """The service over the city, signed in as nobody."""
    st = service.settings_for(database, ORIGIN)
    with TestClient(app.build(st, net), base_url=ORIGIN, client=CLIENT) as c:
        yield c


def _signed_in(client, name):
    r = client.post("/api/register", headers={"Origin": ORIGIN},
                    json={"username": service.username(name),
                          "password": service.PASSWORD})
    assert r.status_code == 200, r.text
    return {"x-csrf-token": client.cookies["lp_csrf"], "Origin": ORIGIN}


def _until(get, ok):
    deadline = time.monotonic() + WAIT_S
    while not ok(got := get()):
        assert time.monotonic() < deadline, f"gave up waiting; last {got}"
        time.sleep(0.2)
    return got


def _last_stop(client):
    """The index the catalog gives the line's far stop."""
    stops = [s["id"] for s in client.get("/api/catalog").json()["stops"]]
    return stops.index(f"s{city.STOPS - 1}")


def test_health_is_public_and_says_how_to_register(client):
    r = client.get("/api/health")

    assert r.status_code == 200
    assert r.json()["registration"] == "open"
    # what a client asks before anyone is signed in: can it go on as a guest?
    assert r.json()["accounts"] is True


def test_the_data_needs_a_session(client):
    assert client.get("/api/catalog").status_code == 401


def test_an_operator_reads_the_nights_skipped_stops_in_the_status(client, database):
    name = service.username("operator")
    client.post("/api/register", headers={"Origin": ORIGIN},
                json={"username": name, "password": service.PASSWORD})
    assert admin.run(admin.operator(name, st=service.settings_for(database, ORIGIN)))
    found = {"at": 1790000000, "stops": [{"route": "А1", "stop": "s2"}]}
    client.app.state.skipped = found

    r = client.get("/api/status")

    assert r.status_code == 200, r.text
    assert r.json()["skipped"] == found


def test_registering_needs_the_apps_origin(client):
    r = client.post("/api/register", headers={"Origin": "https://evil.example"},
                    json={"username": "mallory", "password": service.PASSWORD})

    assert r.status_code == 403


@pytest.mark.parametrize("allowed", [True, False])
def test_a_password_is_changed_only_where_the_service_allows_it(
        feed, net, database, allowed):
    st = dataclasses.replace(service.settings_for(database, ORIGIN),
                             password_change=allowed)
    with TestClient(app.build(st, net), base_url=ORIGIN, client=CLIENT) as c:
        headers = _signed_in(c, "changer")

        said = c.get("/api/me").json()["password_change"]
        r = c.post("/api/password", headers=headers,
                   json={"old": service.PASSWORD, "new": service.PASSWORD + "-new"})

    assert said is allowed
    assert r.status_code == (200 if allowed else 403), r.text


@pytest.mark.parametrize(("sent", "status", "said"), [
    (b"not json", 400, "Expected JSON"),
    (b"[]", 400, "Expected an object"),
    (b" " * (app.MAX_BODY + 1), 413, "Request too large"),
], ids=["not json", "not an object", "too large"])
def test_a_body_that_is_not_a_small_json_object_is_refused(client, sent, status, said):
    headers = _signed_in(client, "sender")

    r = client.post("/api/pins", headers=headers, content=sent)

    assert (r.status_code, r.json()) == (status, {"error": said})


@pytest.mark.parametrize(("path", "sent", "said"), [
    ("/api/password", {"old": "not it", "new": service.PASSWORD + "-new"},
     "The current password is wrong"),
    ("/api/password", {"old": service.PASSWORD, "new": "short"},
     "The password must be between"),
    ("/api/pins", {"pins": 5}, "Pins must be a list"),
    ("/api/places", {"places": [{"name": "home"}]}, "A place needs a lat and a lon"),
    ("/api/sets", {"name": "", "routes": []}, "A name must be 1 to"),
    ("/api/sets", {"name": "home", "routes": ["nope"]}, "No such route: 'nope'"),
], ids=["wrong password", "short password", "pins", "place", "set name", "set route"])
def test_a_refusal_is_said_as_a_sentence(client, path, sent, said):
    headers = _signed_in(client, "refused")

    r = client.post(path, headers=headers, json=sent)

    assert r.status_code == 400 and r.json()["error"].startswith(said), r.text


def test_a_refused_registration_is_said_as_a_sentence(client):
    def register(username):
        return client.post("/api/register", headers={"Origin": ORIGIN},
                           json={"username": username, "password": service.PASSWORD})

    name = service.username("twice")

    bad = register("no spaces allowed")
    first, again = register(name), register(name)

    assert bad.json()["error"].startswith("A username must be 3-32 characters")
    assert first.status_code == 200, first.text
    assert again.json() == {"error": "That username is taken"}


@pytest.mark.parametrize(("refused", "said"), [
    (lambda: app._departure("soon"), "At must be a unix time in seconds"),
    (lambda: app._departure(str(time.time() + 10 ** 9)), "At must be within the next"),
    (lambda: app._kmh("99", "speed", app.WALK_KMH), "Speed must be between"),
], ids=["at not a time", "at too far", "speed"])
def test_a_refused_plan_is_said_as_a_sentence(refused, said):
    value, why = refused()

    assert value is None and why.startswith(said)


def test_the_catalog_lists_the_citys_routes_and_stops(client):
    _signed_in(client, "catalog")

    cat = client.get("/api/catalog").json()

    assert [r["id"] for r in cat["routes"]] == [city.ROUTE]
    assert sorted(s["id"] for s in cat["stops"]) == [f"s{i}" for i in range(city.STOPS)]


def test_an_unchanged_catalog_is_revalidated_without_a_body(client):
    _signed_in(client, "etag")
    tag = client.get("/api/catalog").headers["etag"]

    r = client.get("/api/catalog", headers={"if-none-match": tag})

    assert r.status_code == 304 and not r.content


def test_the_boards_show_the_bus_coming(client, feed):
    _signed_in(client, "boards")
    last = _last_stop(client)

    due = _until(lambda: client.get(f"/api/arrivals?stops={last}").json(),
                 lambda j: j["stops"][str(last)])

    row = due["stops"][str(last)][0]
    # an untrained model times the road by its priors, not by the timetable
    assert feed.start < row["t"] <= feed.start + city.LENGTH / city.SPEED + city.ETA_TOL_S
    ahead = client.get(f"/api/vehicle?veh={row['veh']}").json()["stops"]
    assert ahead and all(a["route"] == row["route"] for a in ahead)


def test_an_id_of_other_digits_is_refused_rather_than_failing(client):
    _signed_in(client, "digits")
    # "²" is a digit to `str.isdigit` but `int` cannot read it
    r = client.get("/api/vehicle?veh=\u00b2")
    assert r.status_code == 400, r.text


@pytest.mark.parametrize(("ask", "status"), [
    ("route=0&stop=999", 400),
    ("route=0", 400),
    ("route=0&stop=0", 503),
], ids=["no such stop", "no stop", "no planner"])
def test_departures_are_refused_without_a_line_stop_or_planner(client, ask, status):
    _signed_in(client, "departures")

    r = client.get(f"/api/departures?{ask}")

    assert r.status_code == status and r.json()["error"], r.text


def test_traffic_gives_a_number_or_none_per_street_piece(client):
    _signed_in(client, "traffic")
    pieces = client.get("/api/traffic/streets").json()["lines"]

    now = client.get("/api/traffic").json()

    assert len(now["ratio"]) == len(pieces)
    assert all(r is None or r > 0 for r in now["ratio"])


def test_an_unsafe_request_needs_the_csrf_token(client):
    headers = _signed_in(client, "csrf")

    refused = client.post("/api/logout", headers={"Origin": ORIGIN})
    taken = client.post("/api/logout", headers=headers)

    assert refused.status_code == 403
    assert taken.status_code == 200
    assert client.get("/api/catalog").status_code == 401


def test_renaming_a_set_onto_another_is_refused_and_a_missing_one_not_found(client):
    headers = _signed_in(client, "sets")
    made = [client.post("/api/sets", headers=headers,
                        json={"name": name, "routes": [city.ROUTE]}).json()
            for name in ("home", "work")]
    missing = "00000000-0000-0000-0000-000000000000"

    clash = client.put(f"/api/sets/{made[0]['id']}", headers=headers,
                       json={"name": "work", "routes": [city.ROUTE]})
    gone = client.put(f"/api/sets/{missing}", headers=headers,
                      json={"name": "gym", "routes": [city.ROUTE]})
    renamed = client.put(f"/api/sets/{made[0]['id']}", headers=headers,
                         json={"name": "gym", "routes": [city.ROUTE]})

    assert clash.status_code == 400
    assert gone.status_code == 404
    assert renamed.status_code == 200 and renamed.json()["name"] == "gym"


def test_the_socket_says_hello_then_draws_the_bus_and_its_board(client):
    _signed_in(client, "socket")
    last = _last_stop(client)

    with client.websocket_connect("/ws", headers={"Origin": ORIGIN}) as ws:
        hello = json.loads(ws.receive_text())
        assert hello["type"] == "hello" and hello["stops"] == city.STOPS
        ws.send_text(json.dumps({"type": "routes", "routes": [0]}))
        ws.send_text(json.dumps({"type": "stops", "stops": [last]}))
        frames, boards = [], []
        deadline = time.monotonic() + WAIT_S
        while not (any(len(f[2]) for f in frames)
                   and any(b[str(last)] for b in boards)):
            assert time.monotonic() < deadline
            msg = ws.receive()
            if msg.get("bytes"):
                frames.append(wire.decode(msg["bytes"]))
            elif (text := json.loads(msg["text"]))["type"] == "arrivals":
                boards.append(text["stops"])
        # the test client cancels the service the moment the block is left, which
        # races its own teardown; so the socket is closed and seen to be let go
        ws.close()
        _until(lambda: len(client.app.state.hub.clients), lambda n: n == 0)

    _, _, rows, _ = next(f for f in frames if len(f[2]))
    lat, lon = wire.latlon(rows)
    assert lat[0] == pytest.approx(city.LAT, abs=NEAR_DEG)
    assert city.LON - NEAR_DEG < lon[0] < city.LON + city.LENGTH / network.KX + NEAR_DEG


def test_the_socket_says_when_the_vehicles_have_gone_quiet(judged, client):
    _signed_in(client, "quiet")

    with client.websocket_connect("/ws", headers={"Origin": ORIGIN}) as ws:
        told = [json.loads(ws.receive_text())]
        deadline = time.monotonic() + WAIT_S
        while not told[-1].get("quiet"):
            assert time.monotonic() < deadline
            if text := ws.receive().get("text"):
                told.append(json.loads(text))
        ws.close()
        _until(lambda: len(client.app.state.hub.clients), lambda n: n == 0)

    assert told[-1]["type"] in ("hello", "quiet")


def test_a_socket_without_a_session_is_closed(client):
    with (pytest.raises(WebSocketDisconnect) as closed,
          client.websocket_connect("/ws", headers={"Origin": ORIGIN}) as ws):
        ws.receive_text()

    assert closed.value.code == 4401
