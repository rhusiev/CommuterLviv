/// The time to leave set in the planner, held while the app runs so that a
/// look at another tab keeps it. Never stored, and dropped once the planner
/// has been out of sight for [awayFor]: held for days, it had a later search
/// plan for a day long out of mind.
class HeldLeave {
  static const awayFor = Duration(hours: 1);

  int? _at;
  DateTime _seen = DateTime.fromMillisecondsSinceEpoch(0);

  /// Unix seconds; null is now. A time that has passed reads as null: the
  /// service rejects a stale one.
  int? at(DateTime now) {
    final at = _at;
    if (at != null &&
        (at * 1000 <= now.millisecondsSinceEpoch ||
            now.difference(_seen) >= awayFor)) {
      _at = null;
    }
    return _at;
  }

  void hold(int? at, DateTime now) {
    _at = at;
    _seen = now;
  }

  /// The planner goes out of sight at [now].
  void leftAt(DateTime now) => _seen = now;
}
