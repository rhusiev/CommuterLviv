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

/// How far ahead vehicles are tracked, seconds. Mirrors `replay.py`
/// (`HORIZON`).
const _horizon = 45 * 60.0;

/// Plans scheduled journeys from the offline bundle.
class LocalPlanner implements Planner {
  LocalPlanner._(
    this.catalog,
    this.data,
    this.routeTypes,
    this.ctx,
    this._dayOf,
    this._clock,
  );

  final Catalog catalog;
  final BundleData data;
  final Map<String, String> routeTypes;
  final WireContext ctx;

  /// Day views by service-day midnight, as `Timetable.on` caches them.
  final Map<int, List<Pattern>> _days = {};

  /// How a search's instant names its service day. Null is the device's local
  /// one; a test injects the city's, so nothing depends on the runner's zone.
  final ({int midnight, List<String> days}) Function(double now)? _dayOf;

  /// The unix seconds it is; a test sets its own.
  final double Function() _clock;

  static double _wallClock() => DateTime.now().millisecondsSinceEpoch / 1000;

  /// The last answer's journeys, kept for [backup], by answer identity. A
  /// follower searches every half minute, so only the newest few are kept.
  final Map<PlanAnswer, _Kept> _kept = {};
  static const _keep = 4;

  /// Reads [bundle] (as `GET /api/offline` sends it) against [catalog].
  ///
  /// Throws a [StateError] naming the first thing it refuses: a bundle or
  /// planner format it does not know, or constants its own code does not
  /// share. [midnight] and [days] warm the day cache for that service day;
  /// every search still derives its own service day from its time, so a
  /// search days out runs on that day's timetable, as `Planner.journeys`
  /// does through `Timetable.on`.
  factory LocalPlanner.fromBundle(
    Map<String, dynamic> bundle,
    Catalog catalog, {
    required int midnight,
    required List<String> days,
    ({int midnight, List<String> days}) Function(double now)? dayOf,
    double Function() clock = _wallClock,
  }) {
    final data = readBundle(bundle);
    final planner = LocalPlanner._(
      catalog,
      data,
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
      dayOf,
      clock,
    );
    planner._days[midnight] = dayPatterns(data, days);
    return planner;
  }

  /// The service day [now] falls in: its unix midnight and the timetable
  /// as it runs on it. Midnight is the device-local one, which keeps the
  /// city's time where the city is, as `bundleDepartures` does.
  (int, List<Pattern>) _on(double now) {
    final named = _dayOf?.call(now) ?? _localDay(now);
    final patterns = _days.putIfAbsent(
      named.midnight,
      () => dayPatterns(data, named.days),
    );
    return (named.midnight, patterns);
  }

  /// The device's local day, which keeps the city's time where the city is.
  ({int midnight, List<String> days}) _localDay(double now) {
    final at = DateTime.fromMillisecondsSinceEpoch((now * 1000).toInt());
    final day = DateTime(at.year, at.month, at.day);
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return (
      midnight: day.millisecondsSinceEpoch ~/ 1000,
      days: [
        // calendar days, not 24-hour spans: a DST change would skip one
        iso(DateTime(day.year, day.month, day.day - 1)),
        iso(day),
        iso(DateTime(day.year, day.month, day.day + 1)),
      ],
    );
  }

  @override
  Future<PlanAnswer> plan(
    LatLng? from,
    LatLng to, {
    Aboard? aboard,
    num? at,
    required double speed,
    double? hurry,
    Set<String> avoid = const {},
    bool close = false,
    bool timetable = true,
  }) async {
    if (aboard != null || from == null) {
      throw StateError(
        'aboard searches ride a tracked vehicle: live planning stays on the server in this release',
      );
    }
    final asked = _clock();
    final now = (at ?? asked).toDouble();
    // With the timetable off, only departures no vehicle can be tracked for
    // yet are its own, and those only for a journey leaving later than now
    final timetableFrom = timetable
        ? double.negativeInfinity
        : now > asked
        ? asked + _horizon
        : double.infinity;
    final (midnight, day) = _on(now);
    final pace = usualKmh / speed;
    final pacedStands = _pacedStands(data.stands, pace);
    final found = search.planJourneys(
      patterns: day,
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
      timetableFrom: timetableFrom,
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
    while (_kept.length > _keep) {
      _kept.remove(_kept.keys.first);
    }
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
