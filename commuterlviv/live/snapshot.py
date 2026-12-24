"""One binary public body per epoch, identical for every rider.

The socket serves each client its own slice; this serves the whole city at
once: every vehicle and, per stop, the soonest arrivals inside the horizon.
No query and no report hold: the body depends only on the epoch, so it is
serialised once and every rider reads the same bytes.

Layout, all little-endian: magic `CLVL` (4 bytes), version u8 (1), epoch u32
(unix seconds), catalog tag length u8 plus tag bytes (the catalog's ETag, so
a client knows which city the indexes refer to), vehicle count u16, stop
count u16, then the vehicles - the existing `wire.ROW` rows, 10 bytes each,
filtered by `wire.inbox` so every row decodes - then the stops: per stop
with rows, `stop` u16, `n` u8, then `n` rows of `route` u16, `veh` u16,
`t_offset` u16 (seconds past the epoch, 0 to the horizon) and `flags` u8
(bit 0 planned, bit 1 low floor, bit 2 stuck, bit 3 silent, bit 4 ends the
trip: the stop is the last of the vehicle's trip). At most `per_stop` soonest
rows per stop that leave and as many that end a trip, within `horizon_s`;
sorted by stop, then time. Rows outside the horizon or the u16 fields are
dropped, not clipped.
"""
import struct

import numpy as np

from . import state, wire

VERSION = 1
MAGIC = b"CLVL"
HORIZON_S = 2700.0    # the model's own 45-minute forecast horizon
PER_STOP = 4          # arrivals kept per stop: the budget below is sized on it

PLANNED, LOW_FLOOR, STUCK, SILENT, ENDS = 1, 2, 4, 8, 16

HEAD = struct.Struct("<4sBI")
COUNTS = struct.Struct("<HH")
STOP = struct.Struct("<HB")
ROW = struct.Struct("<HHHB")
ARR = np.dtype([("route", "u2"), ("veh", "u2"), ("t", "u2"), ("flags", "u1")])


def encode(epoch, cat_tag, positions, arrivals, *, horizon_s=HORIZON_S,
           per_stop=PER_STOP):
    """The epoch's body. `positions` and `arrivals` are the engine's
    snapshots; `epoch` their unix second and `cat_tag` the catalog's ETag."""
    tag = cat_tag.encode("ascii")
    if len(tag) > 255:
        raise ValueError(f"catalog tag {len(tag)} bytes, over the u8 length")
    veh = wire.inbox(positions.veh)
    rows = np.zeros(len(veh), wire.ROW)
    rows["id"] = veh["id"]
    rows["route"] = veh["route"]
    x, y, heading = wire._cell(veh)
    rows["x"], rows["y"], rows["heading"] = x, y, heading
    rows["flags"] = veh["flags"]

    flags = dict(zip(positions.veh["id"].tolist(),
                     positions.veh["flags"].tolist()))
    eta = arrivals.eta
    off = np.rint(eta["t"].astype("f8") - epoch).astype("i8") \
        if len(eta) else np.zeros(0, "i8")
    keep = ((off >= 0) & (off <= horizon_s)
            & (eta["stop"] <= 0xFFFF) & (eta["route"] <= 0xFFFF)
            & (eta["veh"] <= 0xFFFF)) if len(eta) else np.zeros(0, bool)
    idx = np.lexsort((off[keep], eta["stop"][keep])) if len(eta) else np.zeros(0, "i8")
    stops, counts = np.unique(eta["stop"][keep][idx], return_counts=True) \
        if len(eta) else (np.zeros(0, "u2"), np.zeros(0, "i8"))

    out = [HEAD.pack(MAGIC, VERSION, int(epoch)), bytes([len(tag)]), tag,
           COUNTS.pack(len(rows), len(stops)), rows.tobytes()]
    ends = eta["ends"][keep].astype(bool) if len(eta) else np.zeros(0, bool)
    at = 0
    for stop, n in zip(stops.tolist(), counts.tolist()):
        # Rows that end a trip are counted apart: at a terminus they would
        # crowd every departure out of the stop, and the alighting stop of a
        # ride still needs them
        held = idx[at:at + n]
        at += n
        chosen = np.concatenate((held[~ends[held]][:per_stop],
                                 held[ends[held]][:per_stop]))
        take = held[np.isin(held, chosen)]
        out.append(STOP.pack(int(stop), len(take)))
        for r in eta[keep][take]:
            f = flags.get(int(r["veh"]), 0)
            out.append(ROW.pack(int(r["route"]), int(r["veh"]),
                                int(round(float(r["t"]) - epoch)),
                                (PLANNED if r["planned"] else 0)
                                | (ENDS if r["ends"] else 0)
                                | (LOW_FLOOR if f & state.LOW_FLOOR else 0)
                                | (STUCK if f & state.STUCK else 0)
                                | (SILENT if f & state.STALE else 0)))
    return b"".join(out)


def decode(buf):
    """The reader the tests use, and the reference for the clients' own:
    `(epoch, tag, vehicles, stops)`, where `vehicles` is a `wire.ROW` array
    and `stops` a list of `(stop, ARR array)` with offsets past the epoch."""
    magic, version, epoch = HEAD.unpack_from(buf, 0)
    if magic != MAGIC:
        raise ValueError(f"snapshot magic {magic!r}, expected {MAGIC!r}")
    if version != VERSION:
        raise ValueError(f"snapshot version {version}, expected {VERSION}")
    n_tag = buf[HEAD.size]
    tag = bytes(buf[HEAD.size + 1:HEAD.size + 1 + n_tag]).decode("ascii")
    at = HEAD.size + 1 + n_tag
    n_veh, n_stops = COUNTS.unpack_from(buf, at)
    at += COUNTS.size
    vehicles = np.frombuffer(buf, wire.ROW, n_veh, at)
    at += vehicles.nbytes
    stops = []
    for _ in range(n_stops):
        stop, n = STOP.unpack_from(buf, at)
        at += STOP.size
        rows = np.frombuffer(buf, ARR, n, at)
        at += rows.nbytes
        stops.append((stop, rows.copy()))
    if at != len(buf):
        raise ValueError(f"snapshot has {len(buf) - at} trailing bytes")
    return epoch, tag, vehicles.copy(), stops
