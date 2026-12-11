// No widget test may share this file: the widget binding refuses real HTTP,
// and these tests talk to a socket on loopback.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/live.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/snapshot.dart';

const _patience = Duration(seconds: 5);

/// How long a vehicle slides to a new report, as `live.dart` eases it.
const _easeMs = 1200;

/// Completes once [met] holds after a change [live] announces.
Future<void> _until(Live live, bool Function() met) {
  final done = Completer<void>();
  void check() {
    if (met() && !done.isCompleted) done.complete();
  }

  live.addListener(check);
  return done.future
      .timeout(_patience)
      .whenComplete(() => live.removeListener(check));
}

void main() {
  late HttpServer server;
  late StreamIterator<WebSocket> sockets;
  late Api api;
  late Live live;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    sockets = StreamIterator(server.transform(WebSocketTransformer()));
    api = await Api.open();
    await api.setBase('http://${server.address.host}:${server.port}');
    live = Live(api, onRenewed: () {})..open();
  });

  tearDown(() async {
    live.dispose();
    await server.close(force: true);
  });

  Future<WebSocket> accepted() async {
    expect(await sockets.moveNext().timeout(_patience), isTrue);
    return sockets.current;
  }

  test('the vehicles going quiet is taken from the hello, '
      'then from each change the service sends', () async {
    final ws = await accepted();

    ws.add(jsonEncode({'type': 'hello', 'quiet': true}));
    await _until(live, () => live.quiet);
    ws.add(jsonEncode({'type': 'quiet', 'quiet': false}));
    await _until(live, () => !live.quiet);
  });

  test(
    'the vehicles going quiet is not known once the socket is down',
    () async {
      final ws = await accepted();
      ws.add(jsonEncode({'type': 'hello', 'quiet': true}));
      await _until(live, () => live.quiet);

      await ws.close();

      await _until(live, () => live.connection != Connection.live);
      expect(live.quiet, isFalse);
    },
  );

  test('a position frame says so, and asks for drawing as long as the '
      'slide it starts', () async {
    final ws = await accepted();
    final bytes =
        (jsonDecode(File('../tests/wire_frame.json').readAsStringSync())
                as Map<String, dynamic>)['bytes']
            as List<dynamic>;
    final moved = Completer<void>();
    live.moves.addListener(() {
      if (!moved.isCompleted) moved.complete();
    });
    final before = live.nowMs;

    ws.add(bytes.cast<int>());
    await moved.future.timeout(_patience);

    expect(live.easingUntil, greaterThanOrEqualTo(before + _easeMs));
    expect(live.easingUntil, lessThanOrEqualTo(live.nowMs + _easeMs));
  });

  test(
    'a snapshot fills the vehicles and arrivals at once, and says live',
    () async {
      await accepted();
      final epoch = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 30;
      live
        ..setRoutes([0, 1])
        ..applySnapshot(decodeSnapshot(_snapshot(epoch: epoch, tag: _snapTag)));

      expect(live.connection, Connection.live);
      expect(live.snapshotEpoch, epoch);
      expect(live.vehicles.keys, {7, 8});
      final veh = live.vehicles[7]!;
      expect(veh.route, 0);
      // Both ends where the snapshot put it, so it stands rather than slides
      expect((veh.lat0, veh.lon0), (veh.lat1, veh.lon1));
      expect((veh.h0, veh.h1), (90.0, 90.0));
      // The epoch's wall clock on the animation's own clock
      expect(veh.t0, closeTo(live.nowMs - 30000, 1500));
      expect(sample(veh, live.nowMs).lat, veh.lat1);
      final at3 = live.arrivals[3]!;
      expect(at3.map((a) => a.t), [epoch + 60, epoch + 120]);
      expect(at3.first.planned, isTrue);
      expect(at3.first.lowFloor, isTrue);
      expect(at3.last.doubt, Doubt.stuck);
      expect(live.easingUntil, greaterThan(live.nowMs));
    },
  );

  test('a snapshot draws only the routes watched, and a new watch '
      'refilters it', () async {
    await accepted();
    live.setRoutes([1]);
    live.applySnapshot(decodeSnapshot(_snapshot(tag: _snapTag)));

    expect(live.vehicles.keys, [8]);
    // The stops keep every arrival, watched or not
    expect(live.arrivals.keys, {3, 5});

    // Nothing watched draws nothing, as an empty socket watch sends none
    live.setRoutes([]);
    expect(live.vehicles, isEmpty);
  });

  test('a snapshot of another catalog renews instead of applying', () async {
    await accepted();
    var renewed = false;
    final quiet = Live(api, onRenewed: () => renewed = true);
    addTearDown(quiet.dispose);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('commuterlviv.catalog.tag', 'held');
    addTearDown(() => prefs.remove('commuterlviv.catalog.tag'));

    quiet
      ..setRoutes([])
      ..applySnapshot(decodeSnapshot(_snapshot(tag: 'served')));

    expect(renewed, isTrue);
    expect(quiet.vehicles, isEmpty);
    expect(quiet.arrivals, isEmpty);
    expect(quiet.snapshotEpoch, isNull);
  });
}

/// The tag the held catalog carries in the snapshot tests: null prefs read as
/// no catalog, which any snapshot matches.
const _snapTag = 'W/"abc123"';

/// A two-vehicle, two-stop body, as `snapshot_test.dart` builds it.
Uint8List _snapshot({int? epoch, required String tag}) => _encode(
  epoch: epoch ?? DateTime.now().millisecondsSinceEpoch ~/ 1000 - 30,
  tag: tag,
  veh: const [
    [7, 0, 1000, 2000, 64, 2],
    [8, 1, 3000, 4000, 128, 4],
  ],
  stops: const {
    3: [
      [0, 7, 60, 3],
      [1, 8, 120, 12],
    ],
    5: [
      [0, 7, 30, 8],
    ],
  },
);

Uint8List _encode({
  required int epoch,
  required String tag,
  required List<List<int>> veh,
  required Map<int, List<List<int>>> stops,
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
