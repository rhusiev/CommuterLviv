"""City data with the account optional: a guest reads it but owns nothing.

With `REQUIRE_ACCOUNT` false a session-less caller reads every city-data
route and watches the socket, while the account and saved-data routes still
answer 401. With it true, the default, a guest is turned away as before.
"""
import contextlib
import dataclasses
import json
import time

import pytest
from starlette.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from commuterlviv import localtime
from commuterlviv.live import app, journeys, wire

from . import city, service, streets
from .http_test import CLIENT, ORIGIN, WAIT_S, _until
from .streets import DOOR


@pytest.fixture
def feed(monkeypatch, tmp_path):
    return service.isolate(monkeypatch, tmp_path)


@pytest.fixture
def open_client(feed, net, database, monkeypatch, tmp_path):
    """The service with the account optional and a real journey planner."""
    del feed
    monkeypatch.setattr(
        journeys.Planner, "maybe",
        classmethod(lambda cls, net, cat, log:
                    journeys.Planner(*streets.load(net, tmp_path), cat)))
    st = dataclasses.replace(service.settings_for(database, ORIGIN),
                             require_account=False)
    with TestClient(app.build(st, net), base_url=ORIGIN, client=CLIENT) as c:
        yield c


@pytest.fixture
def closed_client(feed, net, database):
    """The service as it ships: the city needs an account."""
    del feed
    st = service.settings_for(database, ORIGIN)
    assert st.require_account
    with TestClient(app.build(st, net), base_url=ORIGIN, client=CLIENT) as c:
        yield c


def _search_at():
    """The city's fleet is out at `SEARCH_AT`; the next such time the planner
    still takes (it refuses the past and past a month)."""
    now = time.time()
    at = localtime.midnight(now) + city.SEARCH_AT
    if at < now - app.PLAN_PAST_S + 60.0:
        at += localtime.DAY_S
    return at


def _plan_url():
    end = city._point(city.LENGTH)
    return (f"/api/plan?from={DOOR[0]},{DOOR[1]}&to={end[0]},{end[1]}"
            f"&at={_search_at()}")


def test_the_offline_bundle_revalidates_and_ships_gzip(open_client):
    raw = open_client.get("/api/offline",
                          headers={"Accept-Encoding": "identity"})

    assert raw.status_code == 200
    assert "content-encoding" not in raw.headers
    tag = raw.headers["etag"]
    assert open_client.get(
        "/api/offline",
        headers={"If-None-Match": tag, "Accept-Encoding": "identity"},
    ).status_code == 304

    gz = open_client.get(
        "/api/offline", headers={"Accept-Encoding": "gzip",
                                 "If-None-Match": tag})
    assert gz.status_code == 200
    assert gz.headers["content-encoding"] == "gzip"
    assert gz.headers["etag"] != tag
    assert gz.json() == raw.json()
    assert open_client.get(
        "/api/offline", headers={"If-None-Match": gz.headers["etag"]}
    ).status_code == 304


def test_the_offline_bundle_answers_503_without_a_planner(open_client):
    state = open_client.app.state
    saved, state.planner = state.planner, None
    try:
        assert open_client.get("/api/offline").status_code == 503
    finally:
        state.planner = saved


def test_a_guest_reads_the_city_but_owns_nothing(open_client):
    assert open_client.get("/api/health").status_code == 200
    assert open_client.get("/api/health").json()["accounts"] is False
    assert open_client.get("/api/catalog").status_code == 200
    assert open_client.get("/api/offline").status_code == 200

    found = open_client.get(_plan_url()).json()

    assert found["options"]
    assert "report" not in found
    assert not open_client.app.state.recent.held


@pytest.mark.parametrize("path", [
    "/api/me", "/api/pins", "/api/places", "/api/sets", "/api/status",
])
def test_a_guest_still_signs_in_for_theirs(open_client, path):
    assert open_client.get(path).status_code == 401


@pytest.mark.parametrize("method, path", [
    ("post", "/api/report"), ("post", "/api/pins"), ("post", "/api/password"),
    ("get", "/api/backup?report=x&option=0&leg=0&backup=0"),
])
def test_a_guest_still_signs_in_to_write_or_draw(open_client, method, path):
    said = getattr(open_client, method)(path, headers={"Origin": ORIGIN})

    assert said.status_code == 401


def test_a_guest_watches_routes_on_the_socket(open_client):
    with open_client.websocket_connect("/ws", headers={"Origin": ORIGIN}) as ws:
        hello = json.loads(ws.receive_text())
        assert hello["type"] == "hello" and hello["stops"] == city.STOPS
        ws.send_text(json.dumps({"type": "routes", "routes": [0]}))
        ws.send_text(json.dumps({"type": "stops", "stops": [0]}))
        frames, boards = [], []
        deadline = time.monotonic() + WAIT_S
        while not (any(len(f[2]) for f in frames) and boards):
            assert time.monotonic() < deadline
            msg = ws.receive()
            if msg.get("bytes"):
                frames.append(wire.decode(msg["bytes"]))
            elif (text := json.loads(msg["text"]))["type"] == "arrivals":
                boards.append(text["stops"])
        ws.close()
        _until(lambda: len(open_client.app.state.hub.clients),
               lambda n: n == 0)

    assert any(len(f[2]) for f in frames)
    assert boards


def test_a_guest_search_is_still_rate_limited(open_client, monkeypatch):
    monkeypatch.setattr(open_client.app.state.geocoder, "ready", lambda: True)
    monkeypatch.setattr(open_client.app.state.geocoder, "find", lambda q: [])
    said = [open_client.get("/api/search?q=Stop").status_code
            for _ in range(40)]

    assert said[:15] == [200] * 15
    assert 429 in said[15:]


def test_the_city_still_needs_an_account_by_default(closed_client):
    assert closed_client.get("/api/catalog").status_code == 401
    assert closed_client.get(_plan_url()).status_code == 401

    with (pytest.raises(WebSocketDisconnect) as closed,
          closed_client.websocket_connect("/ws", headers={"Origin": ORIGIN}) as ws):
        ws.receive_text()

    assert closed.value.code == 4401


def test_a_guest_cannot_keep_the_planner_busy(open_client):
    said = [open_client.get(_plan_url()).status_code for _ in range(11)]

    assert said[:10] == [200] * 10
    assert said[10] == 429


def test_one_address_holds_at_most_eight_guest_sockets(open_client):
    with contextlib.ExitStack() as stack:
        held = [stack.enter_context(
            open_client.websocket_connect("/ws", headers={"Origin": ORIGIN}))
            for _ in range(8)]
        for ws in held:
            assert json.loads(ws.receive_text())["type"] == "hello"
        with pytest.raises(WebSocketDisconnect) as closed:
            with open_client.websocket_connect(
                    "/ws", headers={"Origin": ORIGIN}) as ws:
                ws.receive_text()
        for ws in held:
            ws.close()
        _until(lambda: len(open_client.app.state.hub.clients),
               lambda n: n == 0)

    assert closed.value.code == 1013
