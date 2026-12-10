/// The scheduled journey planner on the phone, from the offline bundle.
/// A Dart port of the scheduled half of `commuterlviv/live/journeys.py`
/// (`Planner.search`/`journeys`/`wire`/`backup`): profile scan over the
/// GTFS timetable, up to three rides, walks on the bundled footpath graph.
///
/// Scheduled only: every ride stands on the timetable (`confidence` is
/// always `schedule`, `live` always false, `veh` always null). Aboard and
/// live planning stay on the server in this release.
library;

import 'package:latlong2/latlong.dart';

import '../models.dart';
import '../planner.dart';
import '../transfers.dart';
import 'bundle.dart';
import 'journey.dart';
import 'search.dart' as search;
import 'timetable.dart';
import 'wire.dart';

/// Plans scheduled journeys from the offline bundle.
class LocalPlanner implements Planner {
  LocalPlanner._(
    this.catalog,
    this.data,
    this.patterns,
    this.routeTypes,
    this.ctx,
    this.midnight,
  );

  final Catalog catalog;
  final BundleData data;
  final List<Pattern> patterns;
  final Map<String, String> routeTypes;
  final WireContext ctx;
  final int midnight;

  /// The last answer's journeys, kept for [backup], by answer identity.
  final Map<PlanAnswer, _Kept> _kept = {};

  /// Reads [bundle] (as `GET /api/offline` sends it) against [catalog].
  ///
  /// Throws a [StateError] naming the first thing it refuses: a bundle or
  /// planner format it does not know, or constants its own code does not
  /// share. [midnight] is the service day's unix midnight and [days] its
  /// yesterday, today and tomorrow as ISO dates, so the port never guesses
  /// a timezone.
  factory LocalPlanner.fromBundle(
    Map<String, dynamic> bundle,
    Catalog catalog, {
    required int midnight,
    required List<String> days,
  }) {
    final data = readBundle(bundle);
    final patterns = dayPatterns(data, days);
    return LocalPlanner._(
      catalog,
      data,
      patterns,
      {for (final r in catalog.routes) r.id: r.type},
      WireContext(
        catalog: catalog,
        stopIds: data.stopIds,
        patterns: [
          for (final p in bundle['patterns'] as List)
            PatternStops((p as Map)['r'] as String, [
              for (final s in p['s'] as List) s as String,
            ]),
        ],
      ),
      midnight,
    );
  }

  @override
  Future<PlanAnswer> plan(
    LatLng? from,
    LatLng to, {
    Aboard? aboard,
    int? at,
    required double speed,
    double? hurry,
    Set<String> avoid = const {},
    bool close = false,
  }) async {
    if (aboard != null || from == null) {
      throw StateError(
        'aboard searches ride a tracked vehicle: live planning stays on the server in this release',
      );
    }
    final now = (at ?? DateTime.now().millisecondsSinceEpoch ~/ 1000)
        .toDouble();
    final pace = usualKmh / speed;
    final pacedStands = _pacedStands(data.stands, pace);
    final found = search.planJourneys(
      patterns: patterns,
      walk: data.walk.paced(pace),
      transfers: data.transfers.paced(pace),
      stands: pacedStands,
      routeTypes: routeTypes,
      origin: from,
      dest: to,
      now: now,
      midnight: midnight.toDouble(),
      hurry: hurry == null ? 1.0 : (speed / hurry).clamp(0.0, 1.0),
      avoid: avoid,
      closeWays: close,
    );
    final options = [
      for (final j in found) Journey.fromJson(wireJourney(j, ctx)),
    ];
    final answer = PlanAnswer(options, null);
    _kept[answer] = _Kept(
      found,
      hurry == null ? 1.0 : (speed / hurry).clamp(0.0, 1.0),
      speed,
    );
    return answer;
  }

  @override
  Future<Journey> backup(PlanAnswer held, int option, int leg, int n) async {
    final kept = _kept[held];
    if (kept == null) {
      throw StateError('this search is no longer held: plan again');
    }
    if (option < 0 || option >= kept.journeys.length) {
      throw StateError('no option $option in this search');
    }
    final j = kept.journeys[option];
    if (leg < 0 || leg >= j.backups.length) {
      throw StateError('no leg $leg in option $option');
    }
    final backs = [
      for (final b in j.backups[leg])
        if (b.rides.every((r) => catalog.index.containsKey(r.route))) b,
    ];
    if (n < 0 || n >= backs.length) {
      throw StateError('no backup $n of leg $leg in option $option');
    }
    var keptLegs = j.legs.sublist(0, leg);
    final hurry = j.hurry && leg > hurriedLeg;
    if (j.hurry && !hurry) {
      // The next bus needs no hurrying to.
      final walk = keptLegs[0];
      keptLegs = [
        walk.replaced(arr: walk.dep + (walk.arr - walk.dep) / kept.hurryRatio),
        ...keptLegs.sublist(1),
      ];
    }
    final back = backs[n];
    final way = PJourney(
      [...keptLegs, ...back.legs()],
      j.backups.sublist(0, leg),
      j.aboard && leg > 0,
      hurry,
    );
    return Journey.fromJson(wireJourney(way, ctx));
  }
}

class _Kept {
  const _Kept(this.journeys, this.hurryRatio, this.speed);

  final List<PJourney> journeys;
  final double hurryRatio;
  final double speed;
}

/// The bundle's stands for somebody walking [pace] times as long.
Stands _pacedStands(Stands stands, double pace) => Stands(
  lat: stands.lat,
  lon: stands.lon,
  u: stands.u,
  v: stands.v,
  t: stands.t,
  edge: [for (final e in stands.edge) e * pace],
  off: [for (final o in stands.off) o * pace],
);
