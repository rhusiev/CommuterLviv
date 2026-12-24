/// How far behind the clock a time set for today still means now: typed as
/// the minute it is, it may pass before Find is pressed.
const _nowSlack = Duration(minutes: 5);

/// The last day, counted from today, any time of which the server still
/// plans: it plans 30 days ahead.
const lastDay = 29;

/// What the time's − and + move it by, minutes.
const stepMin = 15;
const _dayMin = 24 * 60;

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Days from [now]'s day to [d]'s, by the calendar: a day the clocks change
/// is 23 or 25 hours long.
int daysAhead(DateTime d, DateTime now) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

/// The day [ahead] days after [now]'s.
DateTime dayAhead(DateTime now, int ahead) =>
    DateTime(now.year, now.month, now.day + ahead);

/// When to leave as the rider set it: a day, and a time of day in minutes or
/// none. Null in its place is today with no time, which is now and stays the
/// present. The two parts are set apart, so a day picked never brings a time
/// with it and a time cleared keeps its day.
class Leaving {
  Leaving(DateTime day, this.time) : day = _dateOnly(day);

  final DateTime day;

  /// Minutes after midnight, or null for none yet.
  final int? time;

  @override
  bool operator ==(Object other) =>
      other is Leaving && other.day == day && other.time == time;

  @override
  int get hashCode => Object.hash(day, time);

  @override
  String toString() => 'Leaving($day, $time)';
}

/// What a [Leaving] comes to at a moment.
sealed class LeaveAt {
  const LeaveAt();
}

/// Now, which is what the server assumes.
class LeaveNow extends LeaveAt {
  const LeaveNow();
}

/// At [at], unix seconds.
class LeaveAtTime extends LeaveAt {
  const LeaveAtTime(this.at);
  final int at;
}

/// A later day without its time: no search goes yet.
class LeaveNeedsTime extends LeaveAt {
  const LeaveNeedsTime();
}

/// A time today long passed: no search goes yet, nor is it moved to
/// tomorrow, which the day chips say it is not.
class LeavePassed extends LeaveAt {
  const LeavePassed();
}

/// A day gone by is today: tomorrow picked at 23:50 is meant still at 00:10.
DateTime _dayOf(Leaving? leaving, DateTime now) =>
    leaving == null || daysAhead(leaving.day, now) <= 0
    ? _dateOnly(now)
    : leaving.day;

/// [leaving] as it reads at [now], with today and no time as null.
Leaving? settled(Leaving? leaving, DateTime now) {
  final day = _dayOf(leaving, now);
  if (leaving == null || (leaving.time == null && day == _dateOnly(now))) {
    return null;
  }
  return Leaving(day, leaving.time);
}

/// What [leaving] comes to at [now]. The current minute, and one just past,
/// are now.
LeaveAt leaveAt(Leaving? leaving, DateTime now) {
  final day = _dayOf(leaving, now);
  final time = leaving?.time;
  if (time == null) {
    return day == _dateOnly(now) ? const LeaveNow() : const LeaveNeedsTime();
  }
  final at = DateTime(day.year, day.month, day.day, time ~/ 60, time % 60);
  final minute = DateTime(now.year, now.month, now.day, now.hour, now.minute);
  final behind = minute.difference(at);
  if (behind.isNegative) return LeaveAtTime(at.millisecondsSinceEpoch ~/ 1000);
  return behind < _nowSlack ? const LeaveNow() : const LeavePassed();
}

final _clock = RegExp(r'^(\d{1,2}?)(\d{2})?$');
final _colon = RegExp(r'^(\d{1,2})[:.](\d{1,2})$');

/// A time of day typed as "9", "09", "930", "0930", "9:30", "9.30" or
/// "7:5": minutes after midnight, or null for anything else. Read on the
/// 24 h clock only. One digit after a colon is the minutes, "7:5" 07:05.
int? parseClock(String typed) {
  final trimmed = typed.trim();
  final parts = _colon.firstMatch(trimmed) ?? _clock.firstMatch(trimmed);
  if (parts == null || parts[1]!.isEmpty) return null;
  final h = int.parse(parts[1]!);
  final m = parts[2] == null ? 0 : int.parse(parts[2]!);
  return h < 24 && m < 60 ? h * 60 + m : null;
}

final _whole = RegExp(r'^(\d{1,2}[:.]\d{2}|\d{4})$');

/// Whether [typed] is a whole time, taken as it is typed; anything shorter
/// waits for the field to be left, so "1" is not taken for 01:00 on the way
/// to "13:00".
bool wholeClock(String typed) =>
    _whole.hasMatch(typed.trim()) && parseClock(typed) != null;

/// Minutes after midnight on the 24 h clock, "09:05".
String clockOf(int time) =>
    '${(time ~/ 60).toString().padLeft(2, '0')}:'
    '${(time % 60).toString().padLeft(2, '0')}';

/// Where a step of the − or + takes [time]: exactly [stepMin] on, or back, as
/// the buttons say; from no time, from the present. Its `to` is null where a
/// step back reaches the present of [today], which is now; null where there
/// is no step to take.
({int? to})? stepped(int? time, int delta, bool today, DateTime now) {
  final present = now.hour * 60 + now.minute;
  if (time == null && delta < 0 && today) return null;
  final next = (time ?? present) + delta * stepMin;
  if (next < 0 || next >= _dayMin) return null;
  return (to: today && next <= present ? null : next);
}

/// The time to leave set in the planner, held while the app runs so that a
/// look at another tab keeps it. Never stored, and dropped once the planner
/// has been out of sight for [awayFor]: held for days, it had a later search
/// plan for a day long out of mind.
class HeldLeave {
  static const awayFor = Duration(hours: 1);

  Leaving? _leaving;

  /// When the planner went out of sight; null while it is in sight
  DateTime? _left;

  /// The day and time for a planner opened at [now]; null is now. A time
  /// that has passed reads as null: the service rejects a stale one. A later
  /// day still waiting for its time is kept.
  Leaving? open(DateTime now) {
    final passed =
        _leaving?.time != null && leaveAt(_leaving, now) is! LeaveAtTime;
    _leaving = back(now) || passed ? null : settled(_leaving, now);
    return _leaving;
  }

  void hold(Leaving? leaving) => _leaving = leaving;

  /// The planner goes out of sight at [now].
  void leftAt(DateTime now) => _left = now;

  /// How long the planner has been out of sight at [now]; nothing while it
  /// is in sight
  Duration gone(DateTime now) =>
      _left == null ? Duration.zero : now.difference(_left!);

  /// The planner is in sight again at [now]: whether it was gone too long for
  /// its leave time to still be meant.
  bool back(DateTime now) {
    final left = _left;
    _left = null;
    return left != null && now.difference(left) >= awayFor;
  }
}
