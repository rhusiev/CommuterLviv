/// The reader for the binary map frames. The constants must stay identical to
/// `commuterlviv/live/wire.py`: a frame carries no box of its own. Ten bytes
/// per vehicle, read into flat typed lists with no per-vehicle allocation.
library;

import 'dart:typed_data';

const version = 1;
const snapshot = 0;
const delta = 1;

/// The encodable box's south-west corner and size, in degrees. `snapshot.dart`
/// decodes its positions with these, so the two readers cannot drift.
const lat0 = 49.7;
const lon0 = 23.85;
const dLat = 0.3;
const dLon = 0.45;
const wireScale = 65535.0;

const _lat0 = lat0;
const _lon0 = lon0;
const _dLat = dLat;
const _dLon = dLon;
const _scale = wireScale;

const _row = 10;
const _header = 10; // u8 kind, u8 version, u32 t, u16 n, u16 gone

/// Bit 0: the position is extrapolated rather than reported.
const staleFlag = 1;

/// Bit 1: the vehicle is under way, so its direction is worth drawing.
const movingFlag = 2;

/// Bit 2: the feed calls the vehicle low floor. Without it, unknown - the feed
/// names next to no bus either way.
const lowFloorFlag = 4;

/// Bit 3: standing still mid-route for over five minutes (`STUCK_S`).
const stuckFlag = 8;

class Frame {
  Frame({
    required this.kind,
    required this.t,
    required this.ids,
    required this.routes,
    required this.lats,
    required this.lons,
    required this.headings,
    required this.flags,
    required this.gone,
  });

  final int kind;
  final int t;
  final Uint16List ids;
  final Uint16List routes;

  /// Doubles, not floats: near 50 degrees a float32 steps by about 4e-6 and the
  /// wire quantum is 4.6e-6, so a float32 would throw away most of the precision
  /// the ten-byte row was paying for.
  final Float64List lats;
  final Float64List lons;
  final Float64List headings;
  final Uint8List flags;
  final Uint16List gone;

  int get n => ids.length;
}

Frame decode(Uint8List buf) {
  final v = ByteData.sublistView(buf);
  final kind = v.getUint8(0);
  final got = v.getUint8(1);
  if (got != version) {
    throw FormatException('frame version $got, expected $version');
  }
  final t = v.getUint32(2, Endian.little);
  final n = v.getUint16(6, Endian.little);
  final m = v.getUint16(8, Endian.little);

  final ids = Uint16List(n);
  final routes = Uint16List(n);
  final lats = Float64List(n);
  final lons = Float64List(n);
  final headings = Float64List(n);
  final flags = Uint8List(n);

  for (var i = 0; i < n; i++) {
    final o = _header + i * _row;
    ids[i] = v.getUint16(o, Endian.little);
    routes[i] = v.getUint16(o + 2, Endian.little);
    lons[i] = _lon0 + v.getUint16(o + 4, Endian.little) / _scale * _dLon;
    lats[i] = _lat0 + v.getUint16(o + 6, Endian.little) / _scale * _dLat;
    headings[i] = v.getUint8(o + 8) * 360 / 256;
    flags[i] = v.getUint8(o + 9);
  }

  final gone = Uint16List(m);
  final go = _header + n * _row;
  for (var i = 0; i < m; i++) {
    gone[i] = v.getUint16(go + i * 2, Endian.little);
  }

  return Frame(
    kind: kind,
    t: t,
    ids: ids,
    routes: routes,
    lats: lats,
    lons: lons,
    headings: headings,
    flags: flags,
    gone: gone,
  );
}
