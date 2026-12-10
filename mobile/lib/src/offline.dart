/// The static city for offline use, as `GET /api/offline` sends it (format
/// `BUNDLE_VERSION` on the wire): timetable, transfers and the digests they
/// were built from. Answers departures the way the service does, from the
/// bundle alone.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'api.dart';

/// What `Planner.departures` does, from the bundle: the timetable's
/// departures of [route] from [stop] (feed ids) on the service day [now]
/// falls in, with yesterday's still running past midnight but none of
/// tomorrow's, soonest first. A pattern ending at the stop does not leave it.
///
/// Midnight is the device's local one; the timetable's days are the city's,
/// which is what the device keeps where the city is.
List<int> bundleDepartures(
  Map<String, dynamic> bundle,
  String route,
  String stop,
  DateTime now,
) {
  final midnight = DateTime(now.year, now.month, now.day);
  final days = [
    (day: midnight.subtract(const Duration(days: 1)), shift: -86400),
    (day: midnight, shift: 0),
  ];
  final services = [for (final s in bundle['services'] as List) s as String];
  bool runs(String service, DateTime day) {
    final key = '${day.year.toString().padLeft(4, '0')}'
        '${day.month.toString().padLeft(2, '0')}'
        '${day.day.toString().padLeft(2, '0')}';
    final changed =
        (bundle['calendar'] as Map)['changed'] as Map<String, dynamic>;
    final override = (changed[key] as Map?)?[service] as bool?;
    if (override != null) return override;
    final weekly =
        (bundle['calendar'] as Map)['weekly'] as Map<String, dynamic>;
    final row = weekly[service] as List?;
    // A service the weekly table never names runs nothing — unless the
    // feed has no calendar at all, when everything runs. Like the server.
    if (row == null) return weekly.isEmpty && changed.isEmpty;
    final days = [for (final d in row[0] as List) d as int];
    final first = row[1] as String;
    final last = row[2] as String;
    // DateTime.weekday is 1 Monday .. 7 Sunday; the feed counts 0 Monday.
    return days.contains(day.weekday - 1) && first.compareTo(key) <= 0 &&
        key.compareTo(last) <= 0;
  }
  final out = <int>{};
  for (final p in bundle['patterns'] as List) {
    final pat = p as Map<String, dynamic>;
    if (pat['r'] != route) continue;
    final stops = [for (final s in pat['s'] as List) s as String];
    final last = stops.length - 1;
    for (var col = 0; col < last; col++) {
      if (stops[col] != stop) continue;
      final rows = pat['t'] as List;
      final duty = pat['v'] as List;
      for (final (:day, :shift) in days) {
        for (var row = 0; row < rows.length; row++) {
          if (!runs(services[duty[row] as int], day)) continue;
          final at = (((rows[row] as List)[col] as num) + shift).toInt();
          if (at >= 0) out.add(at + midnight.millisecondsSinceEpoch ~/ 1000);
        }
      }
    }
  }
  return out.toList()..sort();
}

/// Where the bundle lives: `offline.json` under [dir], swapped atomically on
/// download, with its ETag beside it. The ETag names the city, so a match is
/// never downloaded twice.
class OfflineStore {
  OfflineStore(this.dir);

  final Directory dir;

  File get _file => File('${dir.path}/offline.json');
  File get _tag => File('${dir.path}/offline.etag');

  /// The bundle held, or null when none was ever downloaded whole or it names
  /// a format this build does not read. A client that plans from it checks
  /// `planner.v` too, before trusting a single time.
  Map<String, dynamic>? load() {
    try {
      final held = jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      final planner = held['planner'];
      if (held['v'] != 2 || planner is! Map || planner['v'] != 1) return null;
      return held;
    } on Exception {
      return null;
    }
  }

  /// The held bundle's ETag, for revalidation.
  String? get tag {
    try {
      return _tag.readAsStringSync();
    } on Exception {
      return null;
    }
  }

  /// Swaps [body] in: written whole beside the old file, then moved over it,
  /// so a killed download never leaves half a city.
  Future<void> save(String body, String? etag) async {
    final tmp = File('${dir.path}/offline.json.tmp');
    await tmp.writeAsString(body, flush: true);
    await tmp.rename(_file.path);
    if (etag != null) await _tag.writeAsString(etag);
  }
}

/// The bundle on disk, revalidated when older than [maxAge] (a day): the
/// ETag makes a fresh server a bodiless 304, so this costs nothing when the
/// city has not changed. Fire and forget at startup; returns whether a bundle
/// is held afterwards. A missing or stale bundle only means offline
/// departures wait for the next launch.
Future<bool> ensureOfflineBundle(
  Api api, {
  Duration maxAge = const Duration(days: 1),
}) async {
  try {
    final store = OfflineStore(await getApplicationSupportDirectory());
    final held = store.load();
    final built = held?['built'] as int?;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (built != null && now - built < maxAge.inSeconds) return true;
    final got = await api.offlineBundle(store.tag);
    if (got.body != null) await store.save(got.body!, got.etag);
    return store.load() != null;
  } on Exception {
    // Offline or server trouble: the held bundle, if any, stays.
    return false;
  }
}
