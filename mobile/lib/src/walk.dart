/// The city on foot: the offline footpath graph, and the shortest walks on
/// it. A Dart port of `commuterlviv/walk.py` ([Walk] and [Spot]): the bundle
/// carries the graph with Tobler slopes already bent into [Walk.secs], so the
/// phone holds no elevation and no hill function. Pure logic, no I/O.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

/// Equirectangular distance in metres, exact enough over a city block. The
/// cosine of the mean latitude; the coordinates themselves stay in degrees.
double metres(double lat1, double lon1, double lat2, double lon2) {
  final k = _cosDeg((lat1 + lat2) / 2);
  final dLat = (lat2 - lat1) * Walk.latM;
  final dLon = (lon2 - lon1) * Walk.latM * k;
  return _hypot(dLat, dLon);
}

/// The cosine of a latitude in degrees, rounded to 12 decimals, as the
/// server's `walk.cos_lat` rounds it: the last bit of `cos` differs between
/// platforms, and a tie between two directions of a sloped segment then picks
/// a different one.
double _cosDeg(double degrees) =>
    (math.cos(degrees * (math.pi / 180)) * 1e12).roundToDouble() / 1e12;

/// `hypot(x, y)` rounded once, like the C library numpy calls: the two
/// directions of one segment tie in exact arithmetic, and the naive
/// `sqrt(x*x + y*y)` rounds twice and can put the reverse edge nearer,
/// which then walks the segment's directional Tobler seconds the wrong way.
/// The squares are exact in [BigInt]; the root is correctly rounded.
double _hypot(double x, double y) {
  if (x.isNaN || y.isNaN) return double.nan;
  final ax = x.abs();
  final ay = y.abs();
  if (ax.isInfinite || ay.isInfinite) return double.infinity;
  if (ax == 0.0) return ay;
  if (ay == 0.0) return ax;
  final (mx, ex) = _frexp(ax);
  final (my, ey) = _frexp(ay);
  final ex2 = 2 * ex;
  final ey2 = 2 * ey;
  final k = ex2 < ey2 ? ex2 : ey2;
  final s = (mx * mx << (ex2 - k)) + (my * my << (ey2 - k));
  final BigInt n;
  final int q;
  if (k.isEven) {
    n = s;
    q = k ~/ 2;
  } else {
    n = s << 1;
    q = (k - 1) ~/ 2;
  }
  // sqrt(n) * 2^q: the root of `n << 128` to the unit, the dropped 64 bits
  // plus the remainder settling the last bit below.
  const p = 64;
  final m = n << (2 * p);
  final r = _isqrt(m);
  final rem = m - r * r;
  final l = r.bitLength;
  var e2 = q + l - 1 - p;
  if (e2 > 1023) return double.infinity;
  if (e2 < -1022) {
    // Denormal range, only for tiny inputs, so scaling up is exact and the
    // way down rounds the single inexact step, as IEEE asks.
    const up = 600;
    return _hypot(ax * _pow2(up), ay * _pow2(up)) / _pow2(up);
  }
  final drop = l - 54;
  final kept = (r >> drop).toInt();
  final sticky =
      (r & ((BigInt.one << drop) - BigInt.one)) != BigInt.zero ||
      rem != BigInt.zero;
  var m53 = kept >> 1;
  if ((kept & 1) == 1 && (sticky || (m53 & 1) == 1)) {
    m53 += 1;
    if (m53 == (1 << 53)) {
      m53 = 1 << 52;
      e2 += 1;
      if (e2 > 1023) return double.infinity;
    }
  }
  final bits = ((e2 + 1023) << 52) | (m53 - (1 << 52));
  final bd = ByteData(8)..setUint64(0, bits);
  return bd.getFloat64(0);
}

/// [v] as an exact integer mantissa times a power of two.
(BigInt, int) _frexp(double v) {
  final bd = ByteData(8)..setFloat64(0, v);
  final u = bd.getUint64(0);
  final e = (u >> 52) & 0x7ff;
  final f = u & 0xFFFFFFFFFFFFF;
  if (e == 0) return (BigInt.from(f), -1074);
  return (BigInt.from(f | 0x10000000000000), e - 1075);
}

/// The floor of the square root of [n].
BigInt _isqrt(BigInt n) {
  if (n <= BigInt.zero) return BigInt.zero;
  var x = BigInt.one << ((n.bitLength + 1) >> 1);
  for (;;) {
    final y = (x + n ~/ x) >> 1;
    if (y >= x) {
      while (x * x > n) {
        x -= BigInt.one;
      }
      return x;
    }
    x = y;
  }
}

/// 2.0 raised to [s], exact.
double _pow2(int s) {
  final bd = ByteData(8)..setUint64(0, (1023 + s) << 52);
  return bd.getFloat64(0);
}

double _orient(
  double px,
  double py,
  double qx,
  double qy,
  double rx,
  double ry,
) => (qx - px) * (ry - py) - (qy - py) * (rx - px);

/// Where a point steps onto the footpaths: [at], `t` of the way along the
/// edge from node [u] to node [v] that [edge] seconds walk, [off] seconds of
/// walking from the point.
class Spot {
  const Spot({
    required this.at,
    required this.u,
    required this.v,
    required this.t,
    required this.edge,
    required this.off,
  });

  /// The point on the edge.
  final LatLng at;
  final int u;
  final int v;

  /// How far along the edge from [u] to [v], 0 to 1.
  final double t;

  /// Seconds walking the whole edge, and from the point to it.
  final double edge;
  final double off;

  /// Each end of the edge, with the seconds walked getting there from the
  /// point.
  List<(int, double)> ends() => [
    (u, off + edge * t),
    (v, off + edge * (1 - t)),
  ];

  /// Seconds from this spot's point to the other's along their shared edge,
  /// which the graph cannot see, or infinity on different edges.
  double along(Spot other) {
    if (!((u == other.u && v == other.v) || (u == other.v && v == other.u))) {
      return double.infinity;
    }
    final t2 = other.u == u ? other.t : 1 - other.t;
    return off + other.off + edge * (t - t2).abs();
  }
}

/// A footpath graph, and the walks that start anywhere on it.
class Walk {
  Walk({
    required this.lat,
    required this.lon,
    required this.to,
    required this.secs,
    required this.start,
    this.wall = const [],
    this.pace = 1.0,
  }) {
    // Only the largest connected piece is ever stood on: a plaza mapped
    // apart from its streets is a nearest edge that leads nowhere.
    final onMain = _mainComponent();
    for (var i = 0; i < lat.length; i++) {
      if (!onMain[i]) continue;
      final key = ((lat[i] / cell).toInt(), (lon[i] / cell).toInt());
      (_grid[key] ??= []).add(i);
    }
    for (var i = 0; i < wall.length; i++) {
      final seg = wall[i];
      final y0 = (math.min(seg[0], seg[2]) / cell).toInt();
      final y1 = (math.max(seg[0], seg[2]) / cell).toInt();
      final x0 = (math.min(seg[1], seg[3]) / cell).toInt();
      final x1 = (math.max(seg[1], seg[3]) / cell).toInt();
      for (var y = y0; y <= y1; y++) {
        for (var x = x0; x <= x1; x++) {
          (_wgrid[(y, x)] ??= []).add(i);
        }
      }
    }
  }

  /// Metres per degree of latitude.
  static const latM = 111320.0;

  /// Metres per second on the level, unhurried.
  static const speed = 1.25;

  /// Grid cell in degrees, about 200 m.
  static const cell = 0.002;

  final List<double> lat;
  final List<double> lon;

  /// Neighbours of node `i` are `to[start[i] .. start[i + 1]]`.
  final List<int> to;
  final List<int> start;

  /// Seconds walking each directed edge: metres at [speed] on the level,
  /// bent by Tobler slopes in the bundle.
  final List<double> secs;

  /// The segments a walk cannot step over, as (lat1, lon1, lat2, lon2).
  final List<List<double>> wall;

  /// How many times as long somebody walks: scales [secs] and [flat].
  final double pace;

  final Map<(int, int), List<int>> _grid = {};
  final Map<(int, int), List<int>> _wgrid = {};

  /// The bundle's `walk` map, with plain `List`/`num` casts.
  factory Walk.fromJson(Map<String, dynamic> j) => Walk(
    lat: [for (final x in j['lat'] as List) (x as num).toDouble()],
    lon: [for (final x in j['lon'] as List) (x as num).toDouble()],
    to: [for (final x in j['to'] as List) (x as num).toInt()],
    secs: [for (final x in j['secs'] as List) (x as num).toDouble()],
    start: [for (final x in j['start'] as List) (x as num).toInt()],
    wall: [
      for (final s in j['wall'] as List)
        [for (final x in s as List) (x as num).toDouble()],
    ],
  );

  /// The graph for somebody walking [pace] times as long.
  Walk paced(double pace) => Walk(
    lat: lat,
    lon: lon,
    to: to,
    secs: [for (final s in secs) s * pace],
    start: start,
    wall: wall,
    pace: pace * this.pace,
  );

  /// Seconds to walk [metres] on the level.
  double flat(double metres) => metres / speed * pace;

  /// Every node within [within] metres, nearest first; empty means the
  /// point is off the graph.
  List<(double, int)> near(double lat, double lon, {double within = 150.0}) {
    final r = (within / (cell * latM)).toInt() + 1;
    final cy = (lat / cell).toInt();
    final cx = (lon / cell).toInt();
    final found = <(double, int)>[];
    for (var y = cy - r; y <= cy + r; y++) {
      for (var x = cx - r; x <= cx + r; x++) {
        for (final i in _grid[(y, x)] ?? const <int>[]) {
          final d = metres(lat, lon, this.lat[i], this.lon[i]);
          if (d <= within) found.add((d, i));
        }
      }
    }
    found.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    return found;
  }

  /// Whether the straight line from [a] to [b] crosses one of [walls]. A
  /// line that only touches an end does not: joining along a pavement beside
  /// a fence is still clear.
  bool crossed(List<List<double>> walls, LatLng a, LatLng b) {
    for (final w in walls) {
      final d1 = _orient(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
        w[0],
        w[1],
      );
      final d2 = _orient(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
        w[2],
        w[3],
      );
      final d3 = _orient(w[0], w[1], w[2], w[3], a.latitude, a.longitude);
      final d4 = _orient(w[0], w[1], w[2], w[3], b.latitude, b.longitude);
      if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
          ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) {
        return true;
      }
    }
    return false;
  }

  /// The nearest point on any edge of a node within [within] metres, or null
  /// off the graph. Only that one, and straight to it: joining a point to
  /// every node in reach would cut across the block to any of them. A join
  /// that would step over a wall is passed over for the nearest one that
  /// does not.
  Spot? attach(double lat, double lon, {double within = 150.0}) {
    final nearNodes = near(lat, lon, within: within);
    if (nearNodes.isEmpty) return null;
    // Every directed edge out of a node in reach, in nearest-node order.
    final us = <int>[];
    final vs = <int>[];
    final es = <int>[];
    for (final (_, node) in nearNodes) {
      for (var e = start[node]; e < start[node + 1]; e++) {
        us.add(node);
        vs.add(to[e]);
        es.add(e);
      }
    }
    final k = latM * _cosDeg(lat);
    final here = LatLng(lat, lon);
    final ts = List<double>.filled(us.length, 0);
    final dists = List<double>.filled(us.length, 0);
    for (var i = 0; i < us.length; i++) {
      final ux = (this.lon[us[i]] - lon) * k;
      final uy = (this.lat[us[i]] - lat) * latM;
      final dx = (this.lon[vs[i]] - lon) * k - ux;
      final dy = (this.lat[vs[i]] - lat) * latM - uy;
      final t = (-(ux * dx + uy * dy) / math.max(dx * dx + dy * dy, 1e-9))
          .clamp(0.0, 1.0)
          .toDouble();
      ts[i] = t;
      final ex = ux + t * dx;
      final ey = uy + t * dy;
      dists[i] = _hypot(ex, ey);
    }
    final walls = _walls(lat, lon, within);
    // Nearest first, on distances rounded to nanometres: the last bit of a
    // platform's hypot differs and the two directions of one segment tie in
    // exact arithmetic. The server orders by the same key, and the candidate
    // index settles the ties that remain.
    double key(double d) => (d * 1e9).roundToDouble() / 1e9;
    final order = List<int>.generate(us.length, (i) => i)
      ..sort((a, b) {
        final c = key(dists[a]).compareTo(key(dists[b]));
        return c != 0 ? c : a.compareTo(b);
      });
    var pick = -1;
    for (final i in order) {
      final on = LatLng(
        this.lat[us[i]] + ts[i] * (this.lat[vs[i]] - this.lat[us[i]]),
        this.lon[us[i]] + ts[i] * (this.lon[vs[i]] - this.lon[us[i]]),
      );
      if (!crossed(walls, here, on)) {
        pick = i;
        break;
      }
    }
    // A yard fenced all round, with no gate drawn: the nearest edge, as
    // before the walls were known.
    if (pick == -1) pick = order.first;
    final u = us[pick];
    final v = vs[pick];
    final f = ts[pick];
    final on = LatLng(
      this.lat[u] + f * (this.lat[v] - this.lat[u]),
      this.lon[u] + f * (this.lon[v] - this.lon[u]),
    );
    return Spot(
      at: on,
      u: u,
      v: v,
      t: f,
      edge: secs[es[pick]],
      off: flat(metres(lat, lon, on.latitude, on.longitude)),
    );
  }

  /// [attach] for each of many points: null for a point off the graph.
  List<Spot?> stands(List<LatLng> points, {double within = 150.0}) => [
    for (final p in points) attach(p.latitude, p.longitude, within: within),
  ];

  /// Seconds of walking from the nearest source to every node, infinity past
  /// [limitS]. [sources] are (node, seconds already spent) pairs.
  List<double> reach(List<(int, double)> sources, double limitS) =>
      reachPrev(sources, limitS).seen;

  /// [reach], with each node's predecessor on its shortest walk too: past
  /// the last node for a source's own start, -1 where no walk within
  /// [limitS] reaches.
  ({List<double> seen, List<int> prev}) reachPrev(
    List<(int, double)> sources,
    double limitS,
  ) {
    final n = lat.length;
    final seen = List<double>.filled(n, double.infinity);
    final prev = List<int>.filled(n, -1);
    // One extra node with an edge to each source, as long as the walk
    // already spent getting there, starts them all in one search.
    final head = <int, double>{};
    for (final (node, spent) in sources) {
      final keep = head[node];
      if (keep == null || spent < keep) head[node] = spent;
    }
    final heap = _Heap();
    for (final entry in head.entries) {
      if (entry.value < seen[entry.key]) {
        seen[entry.key] = entry.value;
        prev[entry.key] = n;
        heap.push(entry.value, entry.key);
      }
    }
    while (!heap.isEmpty) {
      final (d, u) = heap.pop();
      if (d != seen[u] || d > limitS) continue;
      for (var e = start[u]; e < start[u + 1]; e++) {
        final nd = d + secs[e];
        if (nd < seen[to[e]]) {
          seen[to[e]] = nd;
          prev[to[e]] = u;
          heap.push(nd, to[e]);
        }
      }
    }
    for (var i = 0; i < n; i++) {
      if (seen[i] > limitS) {
        seen[i] = double.infinity;
        prev[i] = -1;
      }
    }
    return (seen: seen, prev: prev);
  }

  /// The footpath from [a] to [b] as points, or just the two ends when no
  /// walk within [limitS] joins them.
  List<LatLng> path(LatLng a, LatLng b, double limitS) {
    final sa = attach(a.latitude, a.longitude);
    final sb = attach(b.latitude, b.longitude);
    if (sa == null || sb == null) return [a, b];
    final (:seen, :prev) = reachPrev(sa.ends(), limitS);
    // The nearer end of b's edge, lower node on a tie, like the tuple min.
    var best = double.infinity;
    var end = -1;
    for (final (node, spent) in sb.ends()) {
      final cand = seen[node] + spent;
      if (cand < best || (cand == best && (end == -1 || node < end))) {
        best = cand;
        end = node;
      }
    }
    final direct = sa.along(sb);
    if (best.isInfinite && direct.isInfinite) return [a, b];
    if (direct <= best) return [a, sa.at, sb.at, b];
    final nodes = <int>[end];
    while (prev[nodes.last] >= 0 && prev[nodes.last] < lat.length) {
      nodes.add(prev[nodes.last]);
    }
    return [
      a,
      sa.at,
      for (var i = nodes.length - 1; i >= 0; i--)
        LatLng(lat[nodes[i]], lon[nodes[i]]),
      sb.at,
      b,
    ];
  }

  /// Which nodes are on the largest connected piece of the graph.
  List<bool> _mainComponent() {
    final root = List<int>.generate(lat.length, (i) => i);
    int find(int x) {
      while (root[x] != x) {
        root[x] = root[root[x]];
        x = root[x];
      }
      return x;
    }

    for (var u = 0; u < lat.length; u++) {
      for (var e = start[u]; e < start[u + 1]; e++) {
        root[find(u)] = find(to[e]);
      }
    }
    final size = <int, int>{};
    for (var i = 0; i < lat.length; i++) {
      final r = find(i);
      size[r] = (size[r] ?? 0) + 1;
    }
    var best = -1;
    var bestSize = -1;
    for (final entry in size.entries) {
      if (entry.value > bestSize ||
          (entry.value == bestSize && entry.key < best)) {
        best = entry.key;
        bestSize = entry.value;
      }
    }
    return [for (var i = 0; i < lat.length; i++) find(i) == best];
  }

  /// The wall segments around a point, close enough to block a join.
  List<List<double>> _walls(double lat, double lon, double within) {
    if (wall.isEmpty) return const [];
    // A cell is narrower east to west than north to south, so a join up to
    // `within` long needs more cells across than along.
    final across = cell * latM * _cosDeg(lat);
    final r = (within / math.min(cell * latM, across)).toInt() + 1;
    final cy = (lat / cell).toInt();
    final cx = (lon / cell).toInt();
    final found = <int>{};
    for (var y = cy - r; y <= cy + r; y++) {
      for (var x = cx - r; x <= cx + r; x++) {
        found.addAll(_wgrid[(y, x)] ?? const <int>[]);
      }
    }
    final order = found.toList()..sort();
    return [for (final i in order) wall[i]];
  }
}

/// A small binary heap of (distance, node) pairs, so [Walk.reach] needs no
/// new dependency.
class _Heap {
  final List<double> _dists = [];
  final List<int> _nodes = [];

  bool get isEmpty => _dists.isEmpty;

  void push(double d, int n) {
    _dists.add(d);
    _nodes.add(n);
    var i = _dists.length - 1;
    while (i > 0) {
      final parent = (i - 1) ~/ 2;
      if (_dists[parent] <= _dists[i]) break;
      _swap(parent, i);
      i = parent;
    }
  }

  (double, int) pop() {
    final top = (_dists.first, _nodes.first);
    final lastD = _dists.removeLast();
    if (_nodes.length > 1) {
      final lastN = _nodes.removeLast();
      _dists[0] = lastD;
      _nodes[0] = lastN;
      var i = 0;
      while (true) {
        final left = 2 * i + 1;
        final right = left + 1;
        var next = i;
        if (left < _dists.length && _dists[left] < _dists[next]) next = left;
        if (right < _dists.length && _dists[right] < _dists[next]) {
          next = right;
        }
        if (next == i) break;
        _swap(i, next);
        i = next;
      }
    } else {
      _nodes.removeLast();
    }
    return top;
  }

  void _swap(int a, int b) {
    final d = _dists[a];
    _dists[a] = _dists[b];
    _dists[b] = d;
    final n = _nodes[a];
    _nodes[a] = _nodes[b];
    _nodes[b] = n;
  }
}
