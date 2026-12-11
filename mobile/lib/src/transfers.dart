/// The stop-to-stop footpath table and where stops step onto the footpaths,
/// as the offline bundle carries them. What the planner's transfer scan
/// reads; the full scan port builds on this.
library;

import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'walk.dart';

/// The transfer matrix: `to`/`cost` in CSR over `start`, `cost` in seconds of
/// walking. Mirrors `plan/transfers.py` (`Transfers.near`, `Transfers.paced`).
class Transfers {
  const Transfers({required this.to, required this.cost, required this.start});

  factory Transfers.fromJson(Map<String, dynamic> j) {
    final t = j['transfers'] as Map<String, dynamic>;
    return Transfers(
      to: [for (final x in t['to'] as List) (x as num).toInt()],
      cost: [for (final x in t['cost'] as List) (x as num).toDouble()],
      start: [for (final x in t['start'] as List) (x as num).toInt()],
    );
  }

  final List<int> to;
  final List<double> cost;
  final List<int> start;

  /// Stops the matrix holds: `start.length - 1`, in the bundle's `stopIds`
  /// order (the timetable's).
  int get length => start.length - 1;

  /// `(stop, seconds)` walked to from stop [i] within [limit] seconds, like
  /// `Transfers.near`. Empty off the table.
  Iterable<(int, double)> near(int i, [double limit = double.infinity]) sync* {
    if (i < 0 || i + 1 >= start.length) return;
    for (var k = start[i]; k < start[i + 1]; k++) {
      if (cost[k] <= limit) yield (to[k], cost[k]);
    }
  }

  /// The table for somebody walking [pace] times as long.
  Transfers paced(double pace) =>
      Transfers(to: to, cost: [for (final c in cost) c * pace], start: start);
}

/// Where points step onto the footpaths, as arrays: the bundle's `at`
/// (`Stands` in `commuterlviv/walk.py`), or one `Walk.stands` call.
class Stands {
  const Stands({
    required this.lat,
    required this.lon,
    required this.u,
    required this.v,
    required this.t,
    required this.edge,
    required this.off,
  });

  factory Stands.fromJson(Map<String, dynamic> j) {
    final at = j['at'] as Map<String, dynamic>;
    List<double> ds(String k) => [
      for (final x in at[k] as List) (x as num).toDouble(),
    ];
    List<int> ints(String k) => [
      for (final x in at[k] as List) (x as num).toInt(),
    ];
    return Stands(
      lat: ds('lat'),
      lon: ds('lon'),
      u: ints('u'),
      v: ints('v'),
      t: ds('t'),
      edge: ds('edge'),
      off: ds('off'),
    );
  }

  /// Each point stood on [walk]: -1 in [u] off the graph.
  factory Stands.stand(Walk walk, List<LatLng> points) {
    final spots = walk.stands(points);
    return Stands(
      lat: [for (final p in points) p.latitude],
      lon: [for (final p in points) p.longitude],
      u: [for (final s in spots) s?.u ?? -1],
      v: [for (final s in spots) s?.v ?? -1],
      t: [for (final s in spots) s?.t ?? 0],
      edge: [for (final s in spots) s?.edge ?? 0],
      off: [for (final s in spots) s?.off ?? 0],
    );
  }

  final List<double> lat;
  final List<double> lon;
  final List<int> u;
  final List<int> v;
  final List<double> t;
  final List<double> edge;
  final List<double> off;

  int get length => u.length;

  /// Seconds to each point from a [Walk.reach] that started at [spot]:
  /// through whichever end of its edge is nearer, or along the edge itself
  /// when it is the spot's own. Infinity off the graph and out of reach.
  /// Mirrors `Stands.read`.
  List<double> read(List<double> seen, Spot? spot) {
    final out = List<double>.filled(length, double.infinity);
    for (var i = 0; i < length; i++) {
      if (u[i] < 0) continue;
      final a = u[i] < seen.length ? seen[u[i]] : double.infinity;
      final b = v[i] < seen.length ? seen[v[i]] : double.infinity;
      var best = math.min(
        a + off[i] + edge[i] * t[i],
        b + off[i] + edge[i] * (1 - t[i]),
      );
      if (spot != null &&
          ((u[i] == spot.u && v[i] == spot.v) ||
              (u[i] == spot.v && v[i] == spot.u))) {
        // Along the shared edge itself, which the graph cannot see:
        // `Spot.along`, with the reach's start as self.
        final tp = u[i] == spot.u ? t[i] : 1 - t[i];
        final along = spot.off + off[i] + spot.edge * (spot.t - tp).abs();
        if (along < best) best = along;
      }
      out[i] = best;
    }
    return out;
  }
}
