/// What the home screen asks for a journey. One backend sends the search to
/// the server; the other computes it from the offline bundle. The seam is
/// here so the screen does not know which, and so private mode can refuse the
/// server backend in one place.
library;

import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'models.dart';

/// One answer to a journey search: the options, and the id the server holds
/// the search by while a report can still be made.
class PlanAnswer {
  const PlanAnswer(this.options, this.report);

  final List<Journey> options;
  final String? report;
}

/// A way to answer a journey search and to take a backup from it.
abstract interface class Planner {
  Future<PlanAnswer> plan(
    LatLng? from,
    LatLng to, {
    Aboard? aboard,
    // Unix seconds, fractional: the search runs on exactly this instant.
    // Whole seconds from the panel; the server wire takes whole seconds.
    num? at,
    required double speed,
    double? hurry,
    Set<String> avoid = const {},
    bool close = false,
    bool timetable = true,
  });

  /// The answer [held] with option [option] taking the [n]-th backup of its
  /// [leg]-th leg.
  Future<Journey> backup(PlanAnswer held, int option, int leg, int n);
}

/// The server planner, as the app has always asked it.
class ServerPlanner implements Planner {
  const ServerPlanner(this.api);

  final Api api;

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
    final answer = await api.plan(
      from,
      to,
      aboard: aboard,
      at: at?.toInt(),
      speed: speed,
      hurry: hurry,
      avoid: avoid,
      close: close,
      timetable: timetable,
    );
    return PlanAnswer(answer.options, answer.report);
  }

  @override
  Future<Journey> backup(PlanAnswer held, int option, int leg, int n) {
    final id = held.report;
    if (id == null) throw StateError('The server did not hold this search');
    return api.backup(id, option, leg, n);
  }
}
