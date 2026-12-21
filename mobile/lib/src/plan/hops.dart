/// The hops a scan reads: every trip cut into stop-to-stop connections, and
/// the corridor of them a journey could ride. A Dart port of
/// `commuterlviv/plan/hops.py`, scheduled only: no live trips, `trust` is
/// always empty.
library;

import 'dart:math';

import 'timetable.dart';

/// Every hop between consecutive stops leaving at [now] or later and arriving
/// by [hi]: (from, to, departure, arrival, trip), latest first.
class Hops {
  const Hops(this.from, this.to, this.dep, this.arr, this.trip);

  final List<int> from;
  final List<int> to;
  final List<double> dep;
  final List<double> arr;

  /// Trip index into the companion route list.
  final List<int> trip;

  int get length => from.length;

  bool get isEmpty => from.isEmpty;
}

/// Every hop of the day's trips between [now] and [hi], latest first, with
/// each trip's feed route id. Routes nothing has been seen on are only ever
/// read with `quiet`, and none of a vehicle type in [avoid]: filtered where
/// the hops are made, so it costs nothing. [routeType] maps a feed route id
/// to its vehicle type (`bus`, `tram`, `trolleybus`). None leaves before
/// [timetableFrom].
///
/// Ties keep a trip's later hop first, which a hop of no running time needs.
(Hops, List<String>) connections(
  List<Pattern> patterns,
  Map<String, String> routeType,
  double now,
  double midnight,
  double hi,
  Set<String> avoid, {
  double timetableFrom = double.negativeInfinity,
}) {
  final soonest = max(now, timetableFrom);
  final from = <int>[];
  final to = <int>[];
  final dep = <double>[];
  final arr = <double>[];
  final trip = <int>[];
  final routes = <String>[];
  for (final pat in patterns) {
    if (avoid.contains(routeType[pat.route])) continue;
    for (var r = 0; r < pat.times.length; r++) {
      final row = pat.times[r];
      if (row.first + midnight > hi || row.last + midnight < soonest) continue;
      routes.add(pat.route);
      final t = routes.length - 1;
      for (var k = 0; k + 1 < pat.stops.length; k++) {
        from.add(pat.stops[k]);
        to.add(pat.stops[k + 1]);
        dep.add(row[k] + midnight);
        arr.add(row[k + 1] + midnight);
        trip.add(t);
      }
    }
  }
  final keep = <int>[];
  for (var i = 0; i < from.length; i++) {
    if (dep[i] >= soonest && arr[i] <= hi) keep.add(i);
  }
  // Latest departure first; ties keep the later hop first. Python's
  // `lexsort((-keep, -dep))` is stable, so the index settles the rest.
  keep.sort((a, b) {
    final c = dep[b].compareTo(dep[a]);
    return c != 0 ? c : b.compareTo(a);
  });
  List<T> pick<T>(List<T> xs) => [for (final i in keep) xs[i]];
  return (Hops(pick(from), pick(to), pick(dep), pick(arr), pick(trip)), routes);
}

/// The hops a journey could ride: leaving a stop no sooner than it can be
/// reached from the origin, and reaching one from which the door is still in
/// reach by [hi]. Both are bounds - any number of rides, a change taking no
/// time - so nothing a journey could ride is lost.
Hops corridor(
  Hops hops,
  Iterable<(int, double)> Function(int stop, double limit) near,
  Map<int, double> egress,
  double cap,
  List<(int, double)> starts,
  double hi,
) {
  final cache = <int, List<(int, double)>>{};

  List<(int, double)> walked(int v) => cache.putIfAbsent(
    v,
    () => near(v, cap).where((e) => e.$2 <= cap).toList(),
  );

  void reach(Map<int, double> best, int v, double t, double sign) {
    final got = best[v];
    if (sign * (t - (got ?? -sign * double.infinity)) > 0) {
      best[v] = t;
      for (final (w, x) in walked(v)) {
        final gw = best[w];
        if (sign * (t - sign * x - (gw ?? -sign * double.infinity)) > 0) {
          best[w] = t - sign * x;
        }
      }
    }
  }

  final latest = <int, double>{
    for (final e in egress.entries)
      if (e.value <= cap) e.key: hi - e.value,
  };
  final useful = <int>{};
  for (var i = 0; i < hops.length; i++) {
    final u = hops.from[i];
    final v = hops.to[i];
    final d = hops.dep[i];
    final a = hops.arr[i];
    final t = hops.trip[i];
    if (useful.contains(t) || a <= (latest[v] ?? -double.infinity)) {
      useful.add(t);
      reach(latest, u, d, 1);
    }
  }
  final soonest = <int, double>{};
  for (final (u, d) in starts) {
    reach(soonest, u, d, -1);
  }
  final boarded = <int>{};
  for (var i = hops.length - 1; i >= 0; i--) {
    final u = hops.from[i];
    final v = hops.to[i];
    final d = hops.dep[i];
    final a = hops.arr[i];
    final t = hops.trip[i];
    if (boarded.contains(t) || d >= (soonest[u] ?? double.infinity)) {
      boarded.add(t);
      reach(soonest, v, a, -1);
    }
  }
  final keep = <int>[];
  for (var c = 0; c < hops.length; c++) {
    if ((soonest[hops.from[c]] ?? double.infinity) <= hops.dep[c] &&
        hops.arr[c] <= (latest[hops.to[c]] ?? -double.infinity)) {
      keep.add(c);
    }
  }
  List<T> pick<T>(List<T> xs) => [for (final i in keep) xs[i]];
  return Hops(
    pick(hops.from),
    pick(hops.to),
    pick(hops.dep),
    pick(hops.arr),
    pick(hops.trip),
  );
}
