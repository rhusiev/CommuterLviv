/// Which of the journeys found are offered, and in what order. A Dart port of
/// `commuterlviv/plan/ranking.py`.
library;

import 'journey.dart';

/// s: a way whose first ride leaves at most this much before an option's and
/// reaches the door at most this much after it is an option too, though the
/// other beats it - whichever comes first. Chosen, not derived.
const nearTie = 300.0;

/// s: a way leaving earlier than that is still a near tie when it reaches the
/// door at most [sameDoor] after the option and leaves at most [longTie]
/// before it. Both chosen, not derived.
const sameDoor = 60.0;
const longTie = 900.0;

/// s: with close options asked for, a journey beaten by one at most this much
/// sooner at the door, riding no fewer times, is offered too. Chosen, not
/// derived.
const closeS = 300.0;

/// The ranking key: arrival, backups, rides, seconds walked, hurry last so a
/// hurry option never pushes out a calm one.
List<num> score(PJourney j) => [
  j.arr,
  -j.backup,
  j.rides,
  j.walking,
  j.hurry ? 1 : 0,
];

/// Elementwise at-most: another is nowhere worse on the ranking key.
bool _dominates(List<num> a, List<num> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] > b[i]) return false;
  }
  return true;
}

/// Marks each backup riding exactly what a listed journey rides with that
/// journey's place in the list.
List<PJourney> listed(List<PJourney> found) {
  final at = <String, int>{};
  for (var n = 0; n < found.length; n++) {
    at[_ridesKey(found[n])] = n;
  }
  return [
    for (final j in found)
      PJourney(
        j.legs,
        [
          for (final backs in j.backups)
            [for (final b in backs) b.withOption(at[_bridesKey(b)] ?? -1)],
        ],
        j.aboard,
        j.hurry,
        j.tiedAt,
      ),
  ];
}

String _ridesKey(PJourney j) => [
  for (final l in j.legs)
    if (l.kind == 'ride') '${l.dep},${l.arr},${l.a},${l.b},${l.route}',
].join(';');

String _bridesKey(PBackup b) =>
    [for (final l in b.rides) '${l.dep},${l.arr},${l.a},${l.b},${l.route}']
        .join(';');

/// Whether a way whose first ride leaves at [boards] and which reaches the
/// door at [arr] is a near tie of journey [o]: leaving before its first ride
/// by at most [nearTie] and arriving at most [nearTie] after it, or by at most
/// [longTie] and arriving at most [sameDoor] after it.
bool near(PJourney o, double boards, double arr) {
  if (!(boards < o.boards!) || arr > o.arr + nearTie) return false;
  final early = o.boards! - boards;
  return early <= nearTie || (early <= longTie && arr <= o.arr + sameDoor);
}

/// Whether journey [j], beaten by [o], is beaten only narrowly: at the door
/// at most [closeS] after it, with no more rides.
bool close(PJourney o, PJourney j) =>
    j.arr <= o.arr + closeS && j.rides <= o.rides;

/// Soonest first, keeping every journey no other one beats outright, except
/// as a near tie of it ([near]) or, with [closeWays], narrowly ([close]). A
/// timetable journey never beats a tracked one out of the list.
///
/// Beaten means another is at least as good on arrival, on changes, on
/// seconds spent walking and on backups. Anything not faster than walking
/// the way is dropped, the pure walk itself excepted.
///
/// A journey riding a route nothing has been seen on is held back unless it
/// is the only way of riding at all: with no live data `trust` is empty, so
/// that never triggers here, but the shape is kept.
List<PJourney> rank(
  List<PJourney> found,
  int keep,
  double? walked, {
  bool closeWays = false,
}) {
  final ceiling = walked ?? double.infinity;
  final order = List<int>.generate(found.length, (i) => i)
    ..sort((a, b) {
      final sa = score(found[a]);
      final sb = score(found[b]);
      for (var i = 0; i < sa.length; i++) {
        final c = sa[i].compareTo(sb[i]);
        if (c != 0) return c;
      }
      return a.compareTo(b);
    });
  final sorted = [for (final i in order) found[i]];
  final out = <PJourney>[];
  for (final j in sorted) {
    if (j.rides > 0 && j.arr - j.dep >= ceiling) continue;
    var beaten = false;
    for (final o in out) {
      if (_dominates(score(o), score(j)) &&
          !((o.timetable && !j.timetable) ||
              (j.rides > 0 &&
                  o.rides > 0 &&
                  (near(o, j.tied!, j.arr) || (closeWays && close(o, j)))))) {
        beaten = true;
        break;
      }
    }
    if (!beaten) out.add(j);
  }
  final solid = [
    for (final j in out)
      if (j.confidence != 'quiet') j,
  ];
  final picked = solid.any((j) => j.rides > 0) ? solid : out;
  if (keep > 0 && picked.length > keep) {
    // the best way on tracked vehicles is offered even when timetable ways
    // ahead of it fill the kept places
    final free = picked.where((j) => j.rides > 0 && !j.timetable).firstOrNull;
    if (free != null && picked.indexOf(free) >= keep) {
      return [...picked.take(keep - 1), free];
    }
  }
  return picked.take(keep).toList();
}
