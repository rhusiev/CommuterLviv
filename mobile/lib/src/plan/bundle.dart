/// The offline bundle as a planner reads it: timetable, transfers and the
/// digests they were built from, with the planner's constants checked
/// against the port's own. Parsing lives here; searching in `local.dart`.
library;

import '../transfers.dart';
import '../walk.dart';
import 'ranking.dart' show closeS, longTie, nearTie, sameDoor;
import 'scan.dart'
    show backupWindow, changeAhead, changeSlack, grace, hurryWalkM;
import 'search.dart'
    show detour, firstWalk, keep, longestWalk, rounds, transferCap, walkCaps;
import 'timetable.dart';

/// The offline bundle's format, as the service writes it and the phone
/// reads it. Mirrors `live/journeys.py` (`BUNDLE_VERSION`).
const bundleVersion = 2;

/// The planner semantics the bundle's constants describe; a client refuses
/// one it does not know. Mirrors `live/journeys.py` (`PLANNER_VERSION`).
const plannerVersion = 2;

/// How fast the footpaths are timed at, in km/h. Mirrors `live/journeys.py`
/// (`USUAL_KMH`).
const usualKmh = Walk.speed * 3.6;

/// The bundle's timetable and calendar, checked and indexed.
class BundleData {
  const BundleData({
    required this.services,
    required this.weekly,
    required this.changed,
    required this.stopIds,
    required this.patterns,
    required this.walk,
    required this.transfers,
    required this.stands,
  });

  final List<String> services;
  final Map<String, List<dynamic>> weekly;
  final Map<String, Map<String, bool>> changed;
  final List<String> stopIds;
  final List<BundlePattern> patterns;
  final Walk walk;
  final Transfers transfers;
  final Stands stands;
}

class BundlePattern {
  const BundlePattern(this.route, this.stops, this.times, this.service);

  final String route;
  final List<int> stops;
  final List<List<double>> times;
  final List<int> service;
}

/// Reads [bundle] (as `GET /api/offline` sends it), throwing a [StateError]
/// naming the first thing it refuses: a format it does not know, or planner
/// constants its own code does not share.
BundleData readBundle(Map<String, dynamic> bundle) {
  final v = bundle['v'];
  if (v != bundleVersion) {
    throw StateError('offline bundle v is $v, want $bundleVersion');
  }
  final planner = bundle['planner'] as Map<String, dynamic>;
  if (planner['v'] != plannerVersion) {
    throw StateError(
      'offline planner v is ${planner['v']}, want $plannerVersion',
    );
  }
  _checkConstants(planner);
  final services = [for (final s in bundle['services'] as List) s as String];
  final calendar = bundle['calendar'] as Map<String, dynamic>;
  final weekly = {
    for (final e in (calendar['weekly'] as Map).entries)
      e.key as String: (e.value as List).toList(),
  };
  final changed = {
    for (final e in (calendar['changed'] as Map).entries)
      e.key as String: {
        for (final r in (e.value as Map).entries)
          r.key as String: r.value as bool,
      },
  };
  final stopIds = [for (final s in bundle['stopIds'] as List) s as String];
  final index = {for (var i = 0; i < stopIds.length; i++) stopIds[i]: i};
  final patterns = <BundlePattern>[];
  for (final p in bundle['patterns'] as List) {
    final pat = p as Map<String, dynamic>;
    final stops = [for (final s in pat['s'] as List) s as String];
    final missing = stops.where((s) => !index.containsKey(s)).toList();
    if (missing.isNotEmpty) {
      throw StateError(
        'offline bundle pattern ${pat['r']} names unknown stops $missing',
      );
    }
    patterns.add(
      BundlePattern(
        pat['r'] as String,
        [for (final s in stops) index[s]!],
        [
          for (final row in pat['t'] as List)
            [for (final t in row as List) (t as num).toDouble()],
        ],
        [for (final s in pat['v'] as List) (s as num).toInt()],
      ),
    );
  }
  return BundleData(
    services: services,
    weekly: weekly,
    changed: changed,
    stopIds: stopIds,
    patterns: patterns,
    walk: Walk.fromJson(bundle['walk'] as Map<String, dynamic>),
    transfers: Transfers.fromJson(bundle),
    stands: Stands.fromJson(bundle),
  );
}

/// The day's patterns in seconds since [midnight] for the service days
/// [days] (`[yesterday, today, tomorrow]` ISO dates).
List<Pattern> dayPatterns(BundleData data, List<String> days) {
  final runs = [
    for (final day in days)
      [
        for (final s in data.services)
          runsOn(s, day, data.weekly, data.changed),
      ],
  ];
  return [
    for (final p in data.patterns)
      Pattern(p.route, p.stops, p.times, p.service).running(runs),
  ];
}

/// Checks the bundle's planner constants against the port's own, throwing a
/// [StateError] naming the first difference.
void _checkConstants(Map<String, dynamic> planner) {
  void check(String name, Object? got, Object? want) {
    if (!_equals(got, want)) {
      throw StateError('offline planner constant $name is $got, want $want');
    }
  }

  final constants = planner['constants'] as Map<String, dynamic>;
  check('walkKmh', planner['walkKmh'], usualKmh);
  check('changeAhead', constants['changeAhead'], changeAhead);
  check('changeSlack', constants['changeSlack'], changeSlack);
  check('backupWindow', constants['backupWindow'], backupWindow);
  check('grace', constants['grace'], grace);
  check('hurryWalkM', constants['hurryWalkM'], hurryWalkM);
  check('nearTie', constants['nearTie'], nearTie);
  check('sameDoor', constants['sameDoor'], sameDoor);
  check('longTie', constants['longTie'], longTie);
  check('closeS', constants['closeS'], closeS);
  check('detour', constants['detour'], detour);
  check('firstWalk', constants['firstWalk'], firstWalk);
  check('longestWalk', constants['longestWalk'], longestWalk);
  check('rounds', constants['rounds'], rounds);
  check('walkCaps', constants['walkCaps'], walkCaps);
  check('transferCap', constants['transferCap'], transferCap);
  check('keep', constants['keep'], keep);
}

bool _equals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_equals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
}
