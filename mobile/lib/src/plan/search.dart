/// A search from a point to the door. A Dart port of
/// `commuterlviv/plan/search.py`, scheduled only: no tracked vehicles, so no
/// `Aboard`, no `LiveTrip`, no `_on`, `_off_first`, `_before` or `_rushed`.
/// Aboard and live planning stay on the server in this release.
library;

import 'package:latlong2/latlong.dart';

import '../transfers.dart';
import '../walk.dart';
import 'hops.dart' as hops;
import 'journey.dart';
import 'ranking.dart' as ranking;
import 'scan.dart';
import 'timetable.dart';

/// Rides per journey; a fourth round costs as much as the first three.
const rounds = 3;

/// Journeys one search offers.
const keep = 8;

/// Each walk also capped to this many seconds, in slots of the scan of their
/// own: the earliest arrival alone loses a ride from the door to a slightly
/// faster one behind a long walk. Both caps here are at the footpaths' pace;
/// a search paced slower or faster keeps the distances and scales the
/// seconds.
const walkCaps = [600.0, 300.0];

/// s past which the ends count as not joined on foot.
const longestWalk = 4 * 3600.0;

/// s: the first bound on walking the whole way is the straight line's time
/// times [detour], but never under [firstWalk].
const detour = 1.3;
const firstWalk = 300.0;

/// Longest stop-to-stop walk kept in the transfer table, in seconds at the
/// footpaths' pace; a search's own limit is the pure walk. Mirrors
/// `plan/transfers.py` (`TRANSFER_CAP`).
const transferCap = 900.0;

/// Ranked journeys from [origin] to [dest] (both points) leaving at [now],
/// which may be in the future.
///
/// [walk], [transfers] and [stands] are paced to the traveller; [hurry] is
/// the share of that walk's time the walk to the first stop takes when they
/// hurry, 1 for not at all. Nothing of a vehicle type in [avoid] is ridden.
/// With [closeWays], a way beaten only narrowly is offered too. No ride
/// leaves before [timetableFrom]: every one here rests on the timetable alone.
List<PJourney> planJourneys({
  required List<Pattern> patterns,
  required Walk walk,
  required Transfers transfers,
  required Stands stands,
  required Map<String, String> routeTypes,
  required LatLng origin,
  required LatLng dest,
  required double now,
  required double midnight,
  double hurry = 1.0,
  Set<String> avoid = const {},
  bool closeWays = false,
  double timetableFrom = double.negativeInfinity,
}) {
  final (walked, seen, here) = _walkThrough(walk, origin, dest);
  if (timetableFrom == double.infinity) return _onlyWalking(walked, now);
  final limit = walked ?? transferCap * walk.pace;
  final access = _atStops(seen, stands, limit, here);
  final there = walk.attach(dest.latitude, dest.longitude);
  final egress = there == null
      ? <int, double>{}
      : _atStops(_reach(walk, there, limit), stands, limit, there);
  if (access.isEmpty || egress.isEmpty) {
    return _onlyWalking(walked, now);
  }
  final paced = [for (final c in walkCaps) c * walk.pace];
  final caps = [
    limit,
    for (final c in paced)
      if (c < limit) c,
  ];
  // The latest arrival that counts: a backup leaves at most [backupWindow]
  // after a ride the whole walk bounds, and rides no slower than that walk.
  final hi = now + backupWindow + (walked != null ? 2 * walked : longestWalk);
  final soonest = quickest(access, hurry);
  // With no live data `trust` is empty, so no route is ever judged quiet and
  // the second pass below can never add anything: the loop still runs the
  // Python's control flow, returning on its first pass.
  for (final quiet in [false, true]) {
    final (foundHops, foundRoutes) = hops.connections(
      patterns,
      routeTypes,
      now,
      midnight,
      hi,
      avoid,
      timetableFrom: timetableFrom,
    );
    final cut = hops.corridor(
      foundHops,
      (stop, cap) => transfers.near(stop, cap),
      egress,
      caps[0],
      [for (final e in soonest.entries) (e.key, e.value)],
      hi,
    );
    final scan = Profile(
      cut,
      foundRoutes,
      (stop, cap) => transfers.near(stop, cap),
      egress,
      caps,
      rounds,
      now,
    );
    final found = scan.options(access, now);
    final more = scan.near(access, now, found);
    // A hurry option may ask for a dash, not a run: [hurryWalkM] is in
    // metres, the walk's own seconds are paced.
    final hurryCap = hurryWalkM / Walk.speed * walk.pace;
    final hurried = scan.hurrying(
      access,
      hurry,
      now,
      found,
      hurryCap,
      walked ?? double.infinity,
    );
    final further = closeWays
        ? scan.close(access, now, [...found, ...more, ...hurried])
        : const <(PJourney, List<(int, int, double)>)>[];
    // in this order: `rank` breaks ties by it
    final backed = scan.backed([
      ...found,
      ...scan.reboarded(access, now, more),
      ...hurried,
      ...scan.reboarded(access, now, further),
    ]);
    final withWalk = [...backed, ..._onlyWalking(walked, now)];
    final ranked = ranking.rank(withWalk, keep, walked, closeWays: closeWays);
    if (quiet || ranked.any((j) => j.rides > 0) || true) {
      // `true` is `"quiet" not in trust.values()`: trust is empty with no
      // live data, so the first pass always returns.
      return ranking.listed(ranked);
    }
  }
  return const [];
}

/// Walking seconds from a [Walk.attach] spot to every node.
List<double> _reach(Walk walk, Spot? spot, double limit) =>
    walk.reach(spot == null ? [] : spot.ends(), limit);

/// A reach read at the stops: stop -> seconds.
Map<int, double> _atStops(
  List<double> seen,
  Stands stands,
  double limit,
  Spot? spot,
) {
  final t = stands.read(seen, spot);
  final out = <int, double>{};
  for (var i = 0; i < t.length; i++) {
    if (t[i] <= limit) out[i] = t[i];
  }
  return out;
}

/// Seconds to walk the whole way, the walk's reach and where the origin
/// steps onto the footpaths; null when the ends are not connected on foot
/// within [longestWalk].
///
/// The limit starts at the straight-line time, which the streets can only be
/// longer than, and doubles until the search lands; an uncapped Dijkstra
/// would walk the whole city.
(double?, List<double>, Spot?) _walkThrough(
  Walk walk,
  LatLng origin,
  LatLng dest,
) {
  const ceiling = longestWalk;
  final start = walk.attach(origin.latitude, origin.longitude);
  final goal = walk.attach(dest.latitude, dest.longitude);
  if (start == null || goal == null) {
    // An end off the footpath graph (nothing within attach reach - a GPS
    // fix past the last mapped path, say): the only way on foot is the
    // straight line there, which the drawn walk already is when no graph
    // joins the ends. Offer just that, bounded as a walk through is,
    // rather than no journey at all for a point a road's width away.
    final straight = walk.flat(
      metres(origin.latitude, origin.longitude, dest.latitude, dest.longitude),
    );
    return (straight <= ceiling ? straight : null, _reach(walk, null, 0), start);
  }
  final ends = goal.ends();
  var direct = start.along(goal);
  var limit =
      (walk.flat(
                metres(
                  origin.latitude,
                  origin.longitude,
                  dest.latitude,
                  dest.longitude,
                ),
              ) *
              detour)
          .clamp(firstWalk, double.infinity);
  while (true) {
    final seen = _reach(walk, start, limit);
    // A plain double: as a float32 this cap makes the profile scan half
    // again slower.
    var walked = direct;
    for (final (i, t) in ends) {
      final cand = seen[i] + t;
      if (cand < walked) walked = cand;
    }
    if (walked <= limit) return (walked, seen, start);
    if (limit >= ceiling) return (null, seen, start);
    limit = (limit * 2).clamp(0.0, ceiling);
  }
}

List<PJourney> _onlyWalking(double? walked, double now) {
  if (walked == null) return const [];
  return [
    PJourney([PLeg('walk', now, now + walked, -1, -1)]),
  ];
}
