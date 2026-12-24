/// The reader for the anonymous live snapshot: one public body per epoch,
/// identical for every rider. The layout is written in
/// `commuterlviv/live/snapshot.py`, all little-endian: magic `CLVL` (4
/// bytes), version u8 (1), epoch u32 (unix seconds), catalog tag length u8
/// plus tag bytes, vehicle count u16, stop count u16, then the vehicles - the
/// same ten-byte `wire.ROW` rows `wire.dart` reads - then the stops: per stop
/// `stop` u16, `n` u8, then `n` rows of `route` u16, `veh` u16, `t_offset` u16
/// (seconds past the epoch) and `flags` u8 (bit 0 planned, bit 1 low floor,
/// bit 2 stuck, bit 3 silent, bit 4 ends the trip).
library;

import 'dart:typed_data';

import 'models.dart';
import 'wire.dart' as wire;

const snapshotVersion = 1;

/// Arrival flag bits, as `snapshot.py` packs them.
const plannedFlag = 1;
const lowFloorSnapFlag = 2;
const stuckSnapFlag = 4;
const silentSnapFlag = 8;
const endsSnapFlag = 16;

const _magic = [0x43, 0x4c, 0x56, 0x4c]; // CLVL
const _head = 9; // 4 magic, u8 version, u32 epoch
const _row = 10; // wire.ROW, as in wire.dart
const _arrival = 7; // u16 route, u16 veh, u16 t offset, u8 flags

class Snapshot {
  Snapshot({
    required this.epoch,
    required this.tag,
    required this.ids,
    required this.routes,
    required this.lats,
    required this.lons,
    required this.headings,
    required this.flags,
    required this.arrivals,
  });

  /// Unix seconds the body was encoded for.
  final int epoch;

  /// The catalog's ETag, naming which city the indexes refer to.
  final String tag;

  final Uint16List ids;
  final Uint16List routes;

  /// Decoded with the same box as `wire.dart`, never duplicated here.
  final Float64List lats;
  final Float64List lons;
  final Float64List headings;
  final Uint8List flags;

  /// By catalog stop index, each arrival's `t` already past the epoch.
  final Map<int, List<Arrival>> arrivals;

  int get n => ids.length;
}

Snapshot decodeSnapshot(Uint8List buf) {
  if (buf.length < _head + 1 + 4) {
    throw const FormatException('snapshot body is shorter than its header');
  }
  for (var i = 0; i < 4; i++) {
    if (buf[i] != _magic[i]) {
      throw FormatException(
        'snapshot magic ${buf.sublist(0, 4)}, expected CLVL',
      );
    }
  }
  final v = ByteData.sublistView(buf);
  final got = v.getUint8(4);
  if (got != snapshotVersion) {
    throw FormatException('snapshot version $got, expected $snapshotVersion');
  }
  final epoch = v.getUint32(5, Endian.little);
  final tagLen = v.getUint8(_head);
  if (_head + 1 + tagLen + 4 > buf.length) {
    throw const FormatException('snapshot body ends inside its header');
  }
  final tagBytes = buf.sublist(_head + 1, _head + 1 + tagLen);
  for (final b in tagBytes) {
    if (b > 127) {
      throw const FormatException('snapshot catalog tag is not ASCII');
    }
  }
  final tag = String.fromCharCodes(tagBytes);
  var at = _head + 1 + tagLen;
  final nVeh = v.getUint16(at, Endian.little);
  final nStops = v.getUint16(at + 2, Endian.little);
  at += 4;
  if (buf.length < at + nVeh * _row) {
    throw const FormatException('snapshot body ends inside its vehicles');
  }

  final ids = Uint16List(nVeh);
  final routes = Uint16List(nVeh);
  final lats = Float64List(nVeh);
  final lons = Float64List(nVeh);
  final headings = Float64List(nVeh);
  final flags = Uint8List(nVeh);
  for (var i = 0; i < nVeh; i++) {
    final o = at + i * _row;
    ids[i] = v.getUint16(o, Endian.little);
    routes[i] = v.getUint16(o + 2, Endian.little);
    lons[i] =
        wire.lon0 +
        v.getUint16(o + 4, Endian.little) / wire.wireScale * wire.dLon;
    lats[i] =
        wire.lat0 +
        v.getUint16(o + 6, Endian.little) / wire.wireScale * wire.dLat;
    headings[i] = v.getUint8(o + 8) * 360 / 256;
    flags[i] = v.getUint8(o + 9);
  }
  at += nVeh * _row;

  final arrivals = <int, List<Arrival>>{};
  for (var s = 0; s < nStops; s++) {
    if (buf.length < at + 3) {
      throw const FormatException('snapshot body ends inside its stops');
    }
    final stop = v.getUint16(at, Endian.little);
    final n = v.getUint8(at + 2);
    at += 3;
    if (buf.length < at + n * _arrival) {
      throw const FormatException('snapshot body ends inside its arrivals');
    }
    final rows = <Arrival>[];
    for (var i = 0; i < n; i++) {
      final o = at + i * _arrival;
      final f = v.getUint8(o + 6);
      rows.add(
        Arrival(
          route: v.getUint16(o, Endian.little),
          veh: v.getUint16(o + 2, Endian.little),
          t: epoch + v.getUint16(o + 4, Endian.little),
          planned: f & plannedFlag != 0,
          ends: f & endsSnapFlag != 0,
          lowFloor: f & lowFloorSnapFlag != 0,
          doubt: f & stuckSnapFlag != 0
              ? Doubt.stuck
              : f & silentSnapFlag != 0
              ? Doubt.silent
              : null,
        ),
      );
    }
    at += n * _arrival;
    arrivals[stop] = rows;
  }
  if (at != buf.length) {
    throw FormatException('snapshot has ${buf.length - at} trailing bytes');
  }
  return Snapshot(
    epoch: epoch,
    tag: tag,
    ids: ids,
    routes: routes,
    lats: lats,
    lons: lons,
    headings: headings,
    flags: flags,
    arrivals: arrivals,
  );
}
