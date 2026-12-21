/// The time to leave set in the planner, held while the app runs so that a
/// look at another tab keeps it. Never stored, and dropped once the planner
/// has been out of sight for [awayFor]: held for days, it had a later search
/// plan for a day long out of mind.
class HeldLeave {
  static const awayFor = Duration(hours: 1);

  int? _at;

  /// When the planner went out of sight; null while it is in sight
  DateTime? _left;

  /// Unix seconds, for a planner opened at [now]; null is now. A time that has
  /// passed reads as null: the service rejects a stale one.
  int? open(DateTime now) {
    final at = _at;
    if (back(now) || (at != null && at * 1000 <= now.millisecondsSinceEpoch)) {
      _at = null;
    }
    return _at;
  }

  void hold(int? at) => _at = at;

  /// The planner goes out of sight at [now].
  void leftAt(DateTime now) => _left = now;

  /// The planner is in sight again at [now]: whether it was gone too long for
  /// its leave time to still be meant.
  bool back(DateTime now) {
    final left = _left;
    _left = null;
    return left != null && now.difference(left) >= awayFor;
  }
}
