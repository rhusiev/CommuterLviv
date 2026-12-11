/// Everything arriving over the socket. Widgets listen to [changes] for the
/// rare things; the painter reads [vehicles] directly every tick, so moving
/// vehicles cost a repaint rather than a rebuild.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';

import 'api.dart';
import 'models.dart';
import 'snapshot.dart' show Snapshot;
import 'wire.dart' as wire;

/// Eased between positions, which arrive every five seconds.
const _ease = Duration(milliseconds: 1200);

enum Connection { connecting, live, offline }

class Vehicle {
  Vehicle({
    required this.route,
    required this.flags,
    required this.lat0,
    required this.lon0,
    required this.lat1,
    required this.lon1,
    required this.h0,
    required this.h1,
    required this.t0,
  });

  int route;
  int flags;
  double lat0, lon0, lat1, lon1, h0, h1;
  int t0;

  bool get moving => flags & wire.movingFlag != 0;
  bool get stale => flags & wire.staleFlag != 0;
  bool get lowFloor => flags & wire.lowFloorFlag != 0;
}

/// Interpolated position. Heading takes the short way round, so turning past
/// north does not spin the long way.
({double lat, double lon, double heading}) sample(Vehicle v, int nowMs) {
  final k = ((nowMs - v.t0) / _ease.inMilliseconds).clamp(0.0, 1.0);
  final e = k * (2 - k); // ease-out: fastest on arrival, settling into place
  final dh = ((v.h1 - v.h0 + 540) % 360) - 180;
  return (
    lat: v.lat0 + (v.lat1 - v.lat0) * e,
    lon: v.lon0 + (v.lon1 - v.lon0) * e,
    heading: v.h0 + dh * e,
  );
}

class Live extends ChangeNotifier {
  /// [onRenewed] runs when the service has moved to a catalog other than the
  /// one held: every route and stop index is stale.
  Live(this._api, {required this.onRenewed});

  final Api _api;
  final VoidCallback onRenewed;
  final Map<int, Vehicle> vehicles = {};

  /// On [nowMs]'s clock: until when a vehicle still eases to its last report,
  /// so whoever draws them knows to keep drawing.
  int easingUntil = 0;

  /// Ticks on every position frame, which no widget otherwise hears of.
  final ValueNotifier<int> moves = ValueNotifier(0);

  Map<int, List<Arrival>> arrivals = {};
  Connection connection = Connection.connecting;

  /// The epoch of the snapshot last applied, unix seconds; null while none
  /// is held, so the map can say how live its vehicles are.
  int? snapshotEpoch;

  /// The snapshot applied, kept so a changed watch refilters from it.
  Snapshot? _heldSnapshot;
  int _heldT0 = 0;

  /// Too few vehicles report for the trips the timetable has running - during
  /// an air raid alert, say, or when the feed fails. Unknown while the socket
  /// is down, so false then.
  bool quiet = false;

  IOWebSocketChannel? _ws;
  StreamSubscription<dynamic>? _sub;
  List<int> _routes = const [];
  List<int> _stops = const [];
  Duration _backoff = const Duration(milliseconds: 500);
  Timer? _retry;
  bool _closed = false;
  final Stopwatch _clock = Stopwatch()..start();

  /// A stopwatch, so a clock correction cannot jump mid-animation.
  int get nowMs => _clock.elapsedMilliseconds;

  void open() {
    _closed = false;
    _connect();
  }

  @override
  void dispose() {
    _closed = true;
    _retry?.cancel();
    _sub?.cancel();
    _ws?.sink.close();
    moves.dispose();
    super.dispose();
  }

  void setRoutes(List<int> routes) {
    _routes = routes;
    final held = _heldSnapshot;
    if (held != null) {
      // A snapshot held replaces the whole city, so a changed watch is
      // refiltered from it rather than cleared.
      _fill(held);
    } else {
      vehicles.clear();
    }
    _send({'type': 'routes', 'routes': routes});
    notifyListeners();
  }

  void setStops(List<int> stops) {
    _stops = stops;
    _send({'type': 'stops', 'stops': stops});
  }

  /// The polled snapshot in private mode, where the socket stays shut: every
  /// vehicle at once, so what is held is replaced, not eased into. A 304
  /// answers null and keeps the data held. The map draws only the routes
  /// watched, as the socket's watch would have sent, while the stops keep
  /// every arrival named for them.
  void applySnapshot(Snapshot s) {
    final held = _api.catalogTag;
    if (held != null && s.tag != held) {
      onRenewed();
      return;
    }
    // The epoch's wall clock on this stopwatch: the animation's own `t0`.
    final ageMs = DateTime.now().millisecondsSinceEpoch - s.epoch * 1000;
    _heldT0 = nowMs - (ageMs < 0 ? 0 : ageMs);
    _heldSnapshot = s;
    _fill(s);
    arrivals = s.arrivals;
    snapshotEpoch = s.epoch;
    connection = Connection.live;
    easingUntil = nowMs + _ease.inMilliseconds;
    moves.value++;
    notifyListeners();
  }

  /// The poll failed: say so, keeping the last snapshot for the next tick.
  void markOffline() {
    connection = Connection.offline;
    notifyListeners();
  }

  /// The held snapshot's vehicles, drawn only for the routes watched - as the
  /// socket's watch would have sent, and none when nothing is watched - while
  /// the stops keep every arrival.
  void _fill(Snapshot s) {
    final watched = _routes.toSet();
    vehicles.clear();
    for (var i = 0; i < s.n; i++) {
      if (!watched.contains(s.routes[i])) continue;
      vehicles[s.ids[i]] = Vehicle(
        route: s.routes[i],
        flags: s.flags[i],
        lat0: s.lats[i],
        lon0: s.lons[i],
        lat1: s.lats[i],
        lon1: s.lons[i],
        h0: s.headings[i],
        h1: s.headings[i],
        t0: _heldT0,
      );
    }
  }

  void _send(Object msg) => _ws?.sink.add(jsonEncode(msg));

  Future<void> _connect() async {
    if (_closed) return;
    // Private mode sends no watch: the socket would name the lines followed
    if (_api.searchMode == SearchMode.private) {
      connection = Connection.offline;
      notifyListeners();
      return;
    }
    try {
      final socket = await WebSocket.connect(
        _api.socketUri().toString(),
        headers: _api.socketHeaders,
      );
      if (_closed) {
        await socket.close();
        return;
      }
      final ws = IOWebSocketChannel(socket);
      _ws = ws;
      _backoff = const Duration(milliseconds: 500);
      connection = Connection.live;
      notifyListeners();
      _sub = ws.stream.listen(
        _message,
        onDone: () => _dropped(ws),
        onError: (_) => _dropped(ws),
        cancelOnError: true,
      );
    } catch (_) {
      _dropped(null);
    }
  }

  void _dropped(IOWebSocketChannel? which) {
    if (which != null && _ws != which) return;
    _ws = null;
    _sub?.cancel();
    _sub = null;
    connection = _closed ? Connection.offline : Connection.connecting;
    quiet = false;
    notifyListeners();
    if (_closed) return;
    _retry = Timer(_backoff, _connect);
    final next = _backoff * 2;
    _backoff = next > const Duration(seconds: 15)
        ? const Duration(seconds: 15)
        : next;
  }

  void _message(dynamic data) {
    if (data is String) {
      _text(data);
    } else if (data is List<int>) {
      _frame(data is Uint8List ? data : Uint8List.fromList(data));
    }
  }

  void _text(String raw) {
    final Object? msg;
    try {
      msg = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (msg is! Map) return;
    if (msg['type'] == 'hello') {
      // The filters are indexes into the held catalog, so they wait for the
      // hello to say the service still numbers by it
      final held = _api.catalogTag;
      final now = msg['catalog'];
      if (now is String && held != null && now != held) {
        onRenewed();
        return;
      }
      _send({'type': 'routes', 'routes': _routes});
      if (_stops.isNotEmpty) _send({'type': 'stops', 'stops': _stops});
      _quiet(msg);
      return;
    }
    if (msg['type'] == 'quiet') return _quiet(msg);
    if (msg['type'] != 'arrivals') return;
    arrivals = {
      for (final e in (msg['stops'] as Map<String, dynamic>).entries)
        int.parse(e.key): [
          for (final a in e.value as List)
            Arrival.fromJson(a as Map<String, dynamic>),
        ],
    };
    notifyListeners();
  }

  void _quiet(Map<dynamic, dynamic> msg) {
    quiet = msg['quiet'] == true;
    notifyListeners();
  }

  void _frame(Uint8List buf) {
    final wire.Frame f;
    try {
      f = wire.decode(buf);
    } on FormatException {
      return;
    }
    final now = nowMs;
    if (f.kind == wire.snapshot) vehicles.clear();
    for (var i = 0; i < f.n; i++) {
      final had = vehicles[f.ids[i]];
      if (had == null) {
        vehicles[f.ids[i]] = Vehicle(
          route: f.routes[i],
          flags: f.flags[i],
          lat0: f.lats[i],
          lon0: f.lons[i],
          lat1: f.lats[i],
          lon1: f.lons[i],
          h0: f.headings[i],
          h1: f.headings[i],
          t0: now,
        );
      } else {
        final at = sample(had, now);
        had
          ..lat0 = at.lat
          ..lon0 = at.lon
          ..h0 = at.heading
          ..lat1 = f.lats[i]
          ..lon1 = f.lons[i]
          ..h1 = f.headings[i]
          ..t0 = now
          ..route = f.routes[i]
          ..flags = f.flags[i];
      }
    }
    if (f.kind == wire.delta) {
      for (final id in f.gone) {
        vehicles.remove(id);
      }
    }
    easingUntil = now + _ease.inMilliseconds;
    moves.value++;
    // Moves alone change nothing a widget shows; the painter hears of them
    if (f.kind == wire.snapshot || f.gone.isNotEmpty) notifyListeners();
  }
}
