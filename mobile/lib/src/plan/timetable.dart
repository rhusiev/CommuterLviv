/// The scheduled city as trips grouped into patterns, and the day of it a
/// search runs on. A Dart port of `commuterlviv/plan/timetable.py`, reading
/// the offline bundle instead of the network: the caller supplies the service
/// day's `midnight` (unix seconds) and its three ISO dates
/// `[yesterday, today, tomorrow]`, so the port never guesses a timezone.
library;

/// One route's trips calling at the same stops in the same order.
///
/// `times` is one row per trip, one column per stop, in seconds since the
/// service day's midnight, rows sorted by departure. `service` indexes each
/// row's service into the timetable's `services`.
class Pattern {
  const Pattern(this.route, this.stops, this.times, this.service);

  /// Feed route id.
  final String route;

  /// Timetable stop indexes (positions in the bundle's `stopIds`).
  final List<int> stops;

  /// Seconds since the service day's midnight.
  final List<List<double>> times;

  /// Service index per row.
  final List<int> service;

  /// The trips running on the day before, the day and the day after -
  /// [runs] holding each day's services - as one day's pattern in seconds
  /// since its midnight. The day before's count only past that midnight.
  /// [runs] is three day-lists of per-service bools.
  Pattern running(List<List<bool>> runs) {
    const day = 86400.0;
    final out = <List<double>>[];
    for (var r = 0; r < times.length; r++) {
      if (runs[0][service[r]] && times[r].last >= day) {
        out.add([for (final t in times[r]) t - day]);
      }
    }
    for (var r = 0; r < times.length; r++) {
      if (runs[1][service[r]]) out.add(times[r]);
    }
    for (var r = 0; r < times.length; r++) {
      if (runs[2][service[r]]) {
        out.add([for (final t in times[r]) t + day]);
      }
    }
    // Stable sort by first departure: Python's `sorted` is stable, Dart's
    // `List.sort` is not, so the row index settles ties.
    final order = List<int>.generate(out.length, (i) => i)
      ..sort((a, b) {
        final c = out[a][0].compareTo(out[b][0]);
        return c != 0 ? c : a.compareTo(b);
      });
    return Pattern(route, stops, [for (final i in order) out[i]], const []);
  }
}

/// Whether [service] runs on the ISO date [day] (`yyyyMMdd`): the `changed`
/// exception wins, else the `weekly` row; a service the weekly table never
/// names runs nothing, unless the bundle names no calendar at all, when
/// everything runs. Like the server.
bool runsOn(
  String service,
  String day,
  Map<String, List<dynamic>> weekly,
  Map<String, Map<String, bool>> changed,
) {
  final key = day.replaceAll('-', '');
  final override = changed[key]?[service];
  if (override != null) return override;
  final row = weekly[service];
  if (row == null) return weekly.isEmpty && changed.isEmpty;
  final days = [for (final d in row[0] as List) (d as num).toInt()];
  final first = row[1] as String;
  final last = row[2] as String;
  // The bundle counts 0 Monday; the undashed date compares as a string.
  return days.contains(_weekday(day)) &&
      first.compareTo(key) <= 0 &&
      key.compareTo(last) <= 0;
}

/// Monday is 0, Sunday 6, from an ISO `yyyy-MM-dd` date.
int _weekday(String day) => DateTime.parse(day).weekday - DateTime.monday;

/// The timetable as it runs on one service day: patterns in seconds since
/// its midnight. Built once per search day by the bundle reader.
class TimetableDay {
  const TimetableDay(this.patterns);

  final List<Pattern> patterns;
}
