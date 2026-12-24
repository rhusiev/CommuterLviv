/// The snapshot decoder against a body built here, field by field, the way
/// `commuterlviv/live/snapshot.py` writes it.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/snapshot.dart';

const _epoch = 1790000000;
const _tag = 'W/"abc123"';

/// One body: magic, version, epoch, tag, counts, ten-byte vehicle rows, then
/// per stop its arrivals. Each vehicle row is
/// `[id, route, x, y, heading, flags]`, each arrival
/// `[route, veh, offset, flags]`.
Uint8List _body({
  int epoch = _epoch,
  String tag = _tag,
  List<List<int>> veh = const [
    [7, 0, 1000, 2000, 64, 2],
    [8, 1, 3000, 4000, 128, 4],
  ],
  Map<int, List<List<int>>> stops = const {
    3: [
      [0, 7, 60, 3],
      [1, 8, 120, 12],
    ],
    5: [
      [0, 7, 30, 8],
    ],
  },
}) {
  final out = BytesBuilder();
  out.add(const [0x43, 0x4c, 0x56, 0x4c, 1]); // CLVL, version 1
  out.add(
    (ByteData(4)..setUint32(0, epoch, Endian.little)).buffer.asUint8List(),
  );
  out.addByte(tag.length);
  out.add(tag.codeUnits);
  out.add(
    (ByteData(4)
          ..setUint16(0, veh.length, Endian.little)
          ..setUint16(2, stops.length, Endian.little))
        .buffer
        .asUint8List(),
  );
  for (final r in veh) {
    out.add(
      (ByteData(10)
            ..setUint16(0, r[0], Endian.little)
            ..setUint16(2, r[1], Endian.little)
            ..setUint16(4, r[2], Endian.little)
            ..setUint16(6, r[3], Endian.little)
            ..setUint8(8, r[4])
            ..setUint8(9, r[5]))
          .buffer
          .asUint8List(),
    );
  }
  for (final e in stops.entries) {
    out.add(
      (ByteData(3)
            ..setUint16(0, e.key, Endian.little)
            ..setUint8(2, e.value.length))
          .buffer
          .asUint8List(),
    );
    for (final a in e.value) {
      out.add(
        (ByteData(7)
              ..setUint16(0, a[0], Endian.little)
              ..setUint16(2, a[1], Endian.little)
              ..setUint16(4, a[2], Endian.little)
              ..setUint8(6, a[3]))
            .buffer
            .asUint8List(),
      );
    }
  }
  return out.toBytes();
}

void main() {
  test('a snapshot decodes to its epoch, tag, rows and arrivals', () {
    final s = decodeSnapshot(_body());

    expect(s.epoch, _epoch);
    expect(s.tag, _tag);
    expect(s.ids, [7, 8]);
    expect(s.routes, [0, 1]);
    expect(s.lats[0], closeTo(49.7 + 2000 / 65535 * 0.3, 1e-12));
    expect(s.lons[0], closeTo(23.85 + 1000 / 65535 * 0.45, 1e-12));
    expect(s.lats[1], closeTo(49.7 + 4000 / 65535 * 0.3, 1e-12));
    expect(s.lons[1], closeTo(23.85 + 3000 / 65535 * 0.45, 1e-12));
    expect(s.headings, [90.0, 180.0]);
    expect(s.flags, [2, 4]);

    final at3 = s.arrivals[3]!;
    expect(at3, hasLength(2));
    expect(at3[0].route, 0);
    expect(at3[0].veh, 7);
    expect(at3[0].t, _epoch + 60);
    expect(at3[0].planned, isTrue);
    expect(at3[0].lowFloor, isTrue);
    expect(at3[0].doubt, isNull);
    expect(at3[1].route, 1);
    expect(at3[1].veh, 8);
    expect(at3[1].t, _epoch + 120);
    expect(at3[1].planned, isFalse);
    expect(at3[1].lowFloor, isFalse);
    // Stuck wins where both doubts are set
    expect(at3[1].doubt, Doubt.stuck);

    final at5 = s.arrivals[5]!;
    expect(at5, hasLength(1));
    expect(at5[0].t, _epoch + 30);
    expect(at5[0].doubt, Doubt.silent);
  });

  test('an arrival row says it ends its trip only when bit 4 is set', () {
    final s = decodeSnapshot(
      _body(
        stops: const {
          3: [
            [0, 7, 60, 16 | 1],
            [0, 7, 90, 2],
          ],
        },
      ),
    );

    final at3 = s.arrivals[3]!;
    expect(at3[0].ends, isTrue);
    expect(at3[0].planned, isTrue);
    expect(at3[1].ends, isFalse);
    expect(decodeSnapshot(_body()).arrivals[3]!.any((a) => a.ends), isFalse);
  });

  test('a snapshot with no vehicles or stops decodes to empty maps', () {
    final s = decodeSnapshot(_body(veh: const [], stops: const {}));

    expect(s.n, 0);
    expect(s.arrivals, isEmpty);
  });

  test('a body from another magic or version is refused, not misread', () {
    final wrongMagic = _body()..[0] = 0x58; // XLVL
    expect(() => decodeSnapshot(wrongMagic), throwsFormatException);

    final wrongVersion = _body()..[4] = 2;
    expect(() => decodeSnapshot(wrongVersion), throwsFormatException);
  });

  test('a body that ends early or runs long is refused', () {
    final short = _body().sublist(0, 20);
    expect(() => decodeSnapshot(short), throwsFormatException);
    // A tag longer than the body left must be a FormatException, not a
    // RangeError that escapes the poller.
    final cut = _body();
    cut[9] = 200;
    expect(() => decodeSnapshot(cut), throwsFormatException);

    final cutStops = _body().sublist(0, _body().length - 3);
    expect(() => decodeSnapshot(cutStops), throwsFormatException);

    final long = BytesBuilder()
      ..add(_body())
      ..addByte(0);
    expect(() => decodeSnapshot(long.toBytes()), throwsFormatException);
  });

  test('the shared production fixture decodes as the server wrote it', () {
    final body = File('../tests/snapshot_frame.bin').readAsBytesSync();
    final s = decodeSnapshot(body);

    expect(s.epoch, 1791180600);
    expect(s.tag, 'W/"fixture"');
    expect(s.ids, [7, 9]);
    expect(s.routes, [3, 4]);
    expect(s.flags, [1, 12]);
    final first = s.arrivals[0]!;
    expect(first.singleWhere((a) => a.veh == 7).planned, isTrue);
    expect(first.singleWhere((a) => a.veh == 7).doubt, Doubt.silent);
    expect(first.singleWhere((a) => a.veh == 9).lowFloor, isTrue);
    expect(first.singleWhere((a) => a.veh == 9).doubt, Doubt.stuck);
    expect(s.arrivals[1]!.single.t, 1791180600 + 300);
  });
}
