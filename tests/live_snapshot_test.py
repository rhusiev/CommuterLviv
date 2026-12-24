"""One binary public body per epoch, identical for every rider.

`encode`/`decode` round trip on made-up snapshots, the flag bits read off the
positions the way the socket's rows do, trimming past the horizon and past
`per_stop`, byte-identical bodies for the same state, and a synthetic
full-size city (1054 stops, 4 arrivals each, 600 vehicles) fitting the
60 KB budget. Over HTTP the endpoint answers 200 and a bodiless 304, takes
no query, holds nothing for a report and reads as a guest.
"""
import dataclasses
import time

import numpy as np
import pytest
from starlette.testclient import TestClient

from commuterlviv.live import app, snapshot, state, wire

from . import service
from .http_test import CLIENT, ORIGIN, WAIT_S, _until

EPOCH = 1790000000
TAG = 'W/"abc123def456"'
STOPS, PER_STOP, VEHICLES = 1054, 4, 600
BUDGET = 60_000


def _state(n_stops=3, n_veh=2, first=EPOCH + 60):
    veh = np.zeros(n_veh, state.VEH)
    for i in range(n_veh):
        veh[i] = (7 + i, 0, 49.84, 24.0 + i * 0.001, 90.0,
                  state.MOVING | state.LOW_FLOOR)
    rows = [(s % n_stops, 0, int(veh[s % n_veh]["id"]), first + s * 60, s % 2, 0)
            for s in range(n_stops * 2)]
    eta = np.array(rows, dtype=state.ETA)
    eta = eta[np.lexsort((eta["t"], eta["stop"]))]
    start = np.searchsorted(eta["stop"], np.arange(n_stops + 1))
    return (state.Positions(EPOCH, veh),
            state.Arrivals(EPOCH, eta, start.astype("i8")))


def test_the_body_round_trips():
    pos, arr = _state()
    epoch, tag, veh, stops = snapshot.decode(
        snapshot.encode(EPOCH, TAG, pos, arr))

    assert (epoch, tag) == (EPOCH, TAG)
    assert veh["id"].tolist() == [7, 8]
    assert [(s, r["t"].tolist()) for s, r in stops] == [
        (0, [60, 240]), (1, [120, 300]), (2, [180, 360])]
    assert all(r["route"].tolist() == [0] * len(r) for _, r in stops)


def test_the_flags_match_the_socket_rows():
    veh = np.zeros(3, state.VEH)
    veh[0] = (1, 0, 49.84, 24.0, 0.0, state.MOVING)
    veh[1] = (2, 0, 49.84, 24.0, 0.0, state.LOW_FLOOR | state.STALE)
    veh[2] = (3, 0, 49.84, 24.0, 0.0, state.STUCK)
    eta = np.array([(0, 0, 1, EPOCH + 10, 0, 0), (0, 0, 2, EPOCH + 20, 1, 0),
                    (0, 0, 3, EPOCH + 30, 0, 0)], dtype=state.ETA)
    arr = state.Arrivals(EPOCH, eta, np.array([0, 3], "i8"))
    _, _, _, stops = snapshot.decode(
        snapshot.encode(EPOCH, TAG, state.Positions(EPOCH, veh), arr))

    assert stops[0][1]["flags"].tolist() == [0, 1 | 2 | 8, 4]


def test_the_ends_bit_round_trips_beside_the_others():
    pos, _ = _state()
    eta = np.array([(0, 0, 7, EPOCH + 10, 0, 1), (0, 0, 7, EPOCH + 20, 1, 0),
                    (0, 0, 8, EPOCH + 30, 1, 1)], dtype=state.ETA)
    arr = state.Arrivals(EPOCH, eta, np.array([0, 3], "i8"))
    _, _, _, stops = snapshot.decode(snapshot.encode(EPOCH, TAG, pos, arr))

    flags = stops[0][1]["flags"]
    assert flags.tolist() == [snapshot.ENDS | 2, 1 | 2, snapshot.ENDS | 1 | 2]
    assert snapshot.ENDS == 16


def test_the_horizon_and_per_stop_trim():
    pos, _ = _state()
    rows = [(0, 0, 7, EPOCH + i * 60, 0, 0) for i in range(6)]
    rows.append((1, 0, 7, EPOCH + int(snapshot.HORIZON_S) + 60, 0, 0))
    eta = np.array(rows, dtype=state.ETA)
    arr = state.Arrivals(EPOCH, eta, np.array([0, 6, 7], "i8"))
    _, _, _, stops = snapshot.decode(
        snapshot.encode(EPOCH, TAG, pos, arr, per_stop=4))

    assert [s for s, _ in stops] == [0]
    assert stops[0][1]["t"].tolist() == [0, 60, 120, 180]


def test_rows_that_end_a_trip_crowd_no_departure_out():
    pos, _ = _state()
    rows = [(0, 0, 7, EPOCH + i * 60, 0, 1) for i in range(5)]
    rows.append((0, 0, 7, EPOCH + 600, 1, 0))
    eta = np.array(rows, dtype=state.ETA)
    arr = state.Arrivals(EPOCH, eta, np.array([0, 6], "i8"))
    _, _, _, stops = snapshot.decode(
        snapshot.encode(EPOCH, TAG, pos, arr, per_stop=4))

    assert stops[0][1]["t"].tolist() == [0, 60, 120, 180, 600]
    assert (stops[0][1]["flags"] & snapshot.ENDS).tolist() == [16] * 4 + [0]


def test_the_same_state_encodes_to_the_same_bytes():
    pos, arr = _state()

    assert snapshot.encode(EPOCH, TAG, pos, arr) == snapshot.encode(
        EPOCH, TAG, pos, arr)


def test_a_full_size_city_fits_the_budget():
    veh = np.zeros(VEHICLES, state.VEH)
    for i in range(VEHICLES):
        veh[i] = (i, i % 8, 49.84, 23.9 + i * 0.0005, float(i % 360),
                  state.MOVING)
    rows = [(s, 0, (s * PER_STOP + k) % VEHICLES, EPOCH + 60 * (k + 1), 0, 0)
            for s in range(STOPS) for k in range(PER_STOP)]
    eta = np.array(rows, dtype=state.ETA)
    start = np.searchsorted(eta["stop"], np.arange(STOPS + 1))
    body = snapshot.encode(EPOCH, TAG, state.Positions(EPOCH, veh),
                           state.Arrivals(EPOCH, eta, start.astype("i8")))

    assert len(body) <= BUDGET
    _, _, got_veh, got_stops = snapshot.decode(body)
    assert len(got_veh) == VEHICLES
    assert sum(len(r) for _, r in got_stops) == STOPS * PER_STOP


def test_the_body_carries_no_nan_or_infinity():
    pos, arr = _state()
    _, _, veh, stops = snapshot.decode(
        snapshot.encode(EPOCH, TAG, pos, arr))

    lat, lon = wire.latlon(veh)
    assert np.all(np.isfinite(lat)) and np.all(np.isfinite(lon))
    assert all(np.all(r["t"] <= snapshot.HORIZON_S) for _, r in stops)


@pytest.fixture
def open_client(feed, net, database, monkeypatch, tmp_path):
    from commuterlviv.live import journeys

    from . import streets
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
def feed(monkeypatch, tmp_path):
    return service.isolate(monkeypatch, tmp_path)


def test_a_guest_reads_the_epoch_and_revalidates(open_client):
    _until(lambda: open_client.app.state.svc.live.arrivals.t,
           lambda t: t != 0)
    _until(lambda: len(open_client.app.state.svc.live.positions.veh),
           lambda n: n > 0)

    deadline = time.monotonic() + WAIT_S
    while True:
        assert time.monotonic() < deadline, "the epoch kept turning over"
        raw = open_client.get("/api/live")
        assert raw.status_code == 200
        same = open_client.get("/api/live")
        if same.content != raw.content:
            continue      # the epoch turned over between the two reads
        assert open_client.get(
            "/api/live", headers={"If-None-Match": raw.headers["etag"]},
        ).status_code == 304
        break

    assert raw.headers["content-type"] == "application/octet-stream"
    assert raw.headers["cache-control"] == \
        "public, max-age=60, stale-while-revalidate=60"
    epoch, tag, veh, _ = snapshot.decode(raw.content)
    assert raw.headers["etag"] == f'W/"{epoch}-{len(raw.content)}"'
    assert tag == open_client.app.state.svc.live.cat.tag
    assert len(veh) > 0
    assert not open_client.app.state.recent.held

    assert open_client.get(
        "/api/live", headers={"If-None-Match": 'W/"1-1"'},
    ).status_code == 200
    assert open_client.get("/api/live?stops=0").status_code == 400
    assert not open_client.app.state.recent.held


def test_the_frame_serialises_once_per_epoch(monkeypatch):
    from commuterlviv.live.app import _live_frame
    from types import SimpleNamespace
    pos, arr = _state()
    live = SimpleNamespace(arrivals=arr, positions=pos,
                           cat=SimpleNamespace(tag=TAG))
    state_ = SimpleNamespace(svc=SimpleNamespace(live=live), live_epoch=0,
                             live_body=b"", live_etag="")
    calls = []
    real = snapshot.encode
    monkeypatch.setattr(snapshot, "encode",
                        lambda *a, **k: (calls.append(1), real(*a, **k))[1])

    assert _live_frame(state_)[0] == _live_frame(state_)[0]
    assert len(calls) == 1
    assert _live_frame(state_) is not None

    same = SimpleNamespace(arrivals=state.Arrivals(EPOCH + 60, arr.eta,
                                                   arr.start),
                           positions=pos, cat=live.cat)
    state_.svc = SimpleNamespace(live=same)
    _live_frame(state_)
    assert len(calls) == 2
    state_.svc = SimpleNamespace(
        live=SimpleNamespace(arrivals=state.Arrivals(0.0),
                             positions=state.Positions(0.0), cat=live.cat))
    assert _live_frame(state_) is None


def test_the_snapshot_waits_for_the_first_epoch(open_client):
    from types import SimpleNamespace
    app_state, svc = open_client.app.state, open_client.app.state.svc
    real, real_epoch = svc.live, app_state.live_epoch
    svc.live = SimpleNamespace(arrivals=state.Arrivals(0.0),
                               positions=state.Positions(0.0), cat=real.cat,
                               reporting=0, fix=lambda *a: False,
                               poll_done=lambda: None,
                               epoch=lambda *a: None)
    app_state.live_epoch = 0
    try:
        r = open_client.get("/api/live")
        assert r.status_code == 503
        assert r.json()["error"] == "The live data is getting ready"
    finally:
        svc.live = real
        app_state.live_epoch = real_epoch


def test_the_clients_shared_snapshot_fixture():
    """`tests/snapshot_frame.bin` is the contract both client decoders read:
    two vehicles, three arrivals, every flag bit. Do not regenerate it without
    updating the Dart and TypeScript tests that read the same file."""
    from pathlib import Path

    from commuterlviv.live import snapshot

    body = (Path(__file__).parent / "snapshot_frame.bin").read_bytes()
    epoch, tag, vehicles, stops = snapshot.decode(body)

    assert (epoch, tag) == (1791180600, 'W/"fixture"')
    assert [(int(v["id"]), int(v["route"]), int(v["flags"]))
            for v in vehicles] == [(7, 3, 1), (9, 4, 12)]
    assert [(stop, [(int(r["route"]), int(r["veh"]), int(r["t"]),
                     int(r["flags"])) for r in rows])
            for stop, rows in stops] == [
        (0, [(1, 7, 120, 9), (2, 9, 180, 6)]),
        (1, [(2, 9, 300, 6)]),
    ]

    # The encoder reproduces the same bytes from what the clients read. Cells
    # are encoded from their centres; the heading byte round-trips through
    # degrees exactly as the encoder writes it.
    veh = np.zeros(len(vehicles), state.VEH)
    veh["id"] = vehicles["id"]
    veh["route"] = vehicles["route"]
    veh["lat"] = wire.LAT0 + (vehicles["y"] + 0.5) / wire.SCALE * wire.DLAT
    veh["lon"] = wire.LON0 + (vehicles["x"] + 0.5) / wire.SCALE * wire.DLON
    veh["heading"] = vehicles["heading"] * 360.0 / 256.0
    veh["flags"] = vehicles["flags"]
    eta = np.array([
        (stop, r["route"], r["veh"], epoch + int(r["t"]),
         r["flags"] & snapshot.PLANNED, bool(r["flags"] & snapshot.ENDS))
        for stop, arrivals in stops for r in arrivals
    ], dtype=state.ETA)
    eta = eta[np.lexsort((eta["t"], eta["stop"]))]
    start = np.searchsorted(eta["stop"], np.arange(len(stops) + 1))
    assert snapshot.encode(
        epoch, tag, state.Positions(epoch, veh),
        state.Arrivals(epoch, eta, start.astype("i8"))) == body
