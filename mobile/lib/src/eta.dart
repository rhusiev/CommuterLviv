/// How long until an arrival, said the way a rider would say it.
library;

import 'strings.dart';

/// The wire's `t` is absolute unix seconds, not a countdown.
String countdown(int t, {DateTime? now}) {
  final s = t - (now ?? DateTime.now()).millisecondsSinceEpoch / 1000;
  if (s < 30) return txt.now;
  if (s < 90) return txt.oneMinute;
  return txt.minutes((s / 60).round());
}

/// Whole minutes a span takes, never less than one.
int spanMinutes(int seconds) => seconds < 60 ? 1 : (seconds / 60).round();

/// Whole minutes between the clock times as shown: the span a reader counts
/// from the two times on the line, so a headline duration matches them.
int shownSpanMinutes(int dep, int arr) {
  final m = arr ~/ 60 - dep ~/ 60;
  return m < 1 ? 1 : m;
}

/// `HH:MM`, local time.
String clockTime(int t) {
  final at = DateTime.fromMillisecondsSinceEpoch(t * 1000);
  return '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
}

/// A step's time as the clock shows it, with the day when it is not today's:
/// a journey planned for tomorrow read at today's times runs backwards.
String stampTime(int t) {
  final at = DateTime.fromMillisecondsSinceEpoch(t * 1000);
  final now = DateTime.now();
  if (at.year == now.year && at.month == now.month && at.day == now.day) {
    return clockTime(t);
  }
  // Day first, as Ukraine writes it: "24.12", never the US "12/24"
  return '${at.day}.${at.month.toString().padLeft(2, '0')} ${clockTime(t)}';
}
