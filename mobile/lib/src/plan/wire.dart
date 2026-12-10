/// The search answer as the app reads it: the JSON `Journey.fromJson` reads,
/// matching `Planner.wire`/`_leg`/`_ride`, with no `pts` (an empty list) and
/// no `stops` unless a pattern gives them. Times are ints.
library;

import '../models.dart' show Catalog;
import 'journey.dart';

/// The leg a hurried journey hurries to: the ride after its first walk.
/// Mirrors `live/journeys.py` (`HURRIED`).
const hurriedLeg = 1;

/// The bundle patterns of one route, feed stop ids in order, as the wire
/// reads the stops a ride calls at off them.
class PatternStops {
  const PatternStops(this.route, this.stops);

  final String route;
  final List<String> stops;
}

/// What the wire maps legs through: the timetable's stop ids, the patterns
/// and the catalog.
class WireContext {
  const WireContext({
    required this.catalog,
    required this.stopIds,
    required this.patterns,
  });

  final Catalog catalog;

  /// Feed stop ids in timetable order.
  final List<String> stopIds;
  final List<PatternStops> patterns;

  /// The leg's ends as catalog positions, -1 at the door or unknown.
  List<int> stopsOf(PLeg leg) => [
    leg.a < 0 ? -1 : catalog.stopIndex[stopIds[leg.a]] ?? -1,
    leg.b < 0 ? -1 : catalog.stopIndex[stopIds[leg.b]] ?? -1,
  ];
}

/// What the wire carries a search answer as.
Map<String, dynamic> wireJourney(PJourney j, WireContext ctx) {
  var legs = j.legs;
  if (j.hurry) {
    // At the stop as the bus leaves, should GRACE be what catches it.
    final walk = legs[0];
    final ride = legs[hurriedLeg];
    legs = [
      walk.replaced(arr: walk.arr < ride.dep ? walk.arr : ride.dep),
      ...legs.sublist(1),
    ];
  }
  return {
    'dep': j.dep.toInt(),
    'arr': j.arr.toInt(),
    'rides': j.rides,
    'live': j.live,
    'confidence': j.confidence,
    'backup': j.backup,
    'legs': [
      for (var n = 0; n < legs.length; n++)
        wireLeg(legs[n], n < j.backups.length ? j.backups[n] : const [], ctx),
    ],
    if (j.aboard) 'aboard': true,
    if (j.hurry) 'hurry': true,
  };
}

Map<String, dynamic> wireLeg(PLeg leg, List<PBackup> backups, WireContext ctx) {
  final stops = ctx.stopsOf(leg);
  final out = <String, dynamic>{
    'kind': leg.kind,
    'dep': leg.dep.toInt(),
    'arr': leg.arr.toInt(),
    'a': stops[0],
    'b': stops[1],
    'pts': const [],
  };
  if (leg.kind == 'ride') {
    out['route'] = ctx.catalog.index[leg.route] ?? -1;
    out['veh'] = null;
    out['live'] = false;
    out['confidence'] = leg.confidence;
    final between = _between(leg, ctx);
    if (between != null) out['stops'] = between;
    out['backups'] = [for (final b in _sent(backups, ctx)) wireBackup(b, ctx)];
  }
  return out;
}

Map<String, dynamic> wireBackup(PBackup b, WireContext ctx) => {
  'rides': [
    for (var k = 0; k < b.rides.length; k++)
      wireRide(b.rides[k], b.planned[k] >= 0, ctx),
  ],
  'arr': b.arr.toInt(),
  'walk': b.walk.toInt(),
  'option': b.option,
};

Map<String, dynamic> wireRide(PLeg r, bool planned, WireContext ctx) {
  final stops = ctx.stopsOf(r);
  return {
    'route': ctx.catalog.index[r.route] ?? -1,
    'dep': r.dep.toInt(),
    'arr': r.arr.toInt(),
    'a': stops[0],
    'b': stops[1],
    'live': false,
    'planned': planned,
  };
}

/// The backups the wire carries: those on routes the catalog has.
List<PBackup> _sent(List<PBackup> backups, WireContext ctx) => [
  for (final b in backups)
    if (b.rides.every((r) => ctx.catalog.index.containsKey(r.route))) b,
];

/// The catalog stops a ride calls at after boarding and before getting off,
/// in order, from the first of its route's patterns calling at one then the
/// other; null when no pattern gives them.
List<int>? _between(PLeg leg, WireContext ctx) {
  if (leg.a < 0 || leg.b < 0) return null;
  final a = ctx.stopIds[leg.a];
  final b = ctx.stopIds[leg.b];
  for (final pat in ctx.patterns) {
    if (pat.route != leg.route) continue;
    final i = pat.stops.indexOf(a);
    if (i < 0) continue;
    final j = pat.stops.indexOf(b, i + 1);
    if (j < 0) continue;
    return [
      for (final s in pat.stops.sublist(i + 1, j))
        ctx.catalog.stopIndex[s] ?? -1,
    ].where((k) => k >= 0).toList();
  }
  return null;
}
