/// The profile scan backwards from the door, and the slack a change needs.
/// A Dart port of `commuterlviv/plan/scan.py`, scheduled only: every ride
/// stands on the timetable, so `trust` is always empty and `confidence`
/// always `schedule`.
library;

import 'hops.dart';
import 'journey.dart';
import 'ranking.dart' as ranking;

/// s of slack a change needs over and above the walk, by how far ahead it
/// is: the forecasts of both vehicles miss by more the further out they are.
/// Read between the points. Copied into the clients' follow, for the pace
/// hurrying needs.
const changeAhead = [60.0, 210.0, 450.0, 750.0, 1050.0, 1500.0, 2250.0];
const changeSlack = [60.0, 90.0, 150.0, 180.0, 210.0, 270.0, 300.0];

/// The same, per whole second ahead, for the scan's inner loop; past the last
/// band the slack stays at its last.
final List<double> _slackByS = () {
  final out = <double>[];
  for (var s = 0; s <= changeAhead.last.toInt(); s++) {
    // Linear interpolation, like `numpy.interp`.
    var i = 0;
    while (i + 1 < changeAhead.length && changeAhead[i + 1] < s) {
      i++;
    }
    if (i + 1 >= changeAhead.length) {
      out.add(changeSlack.last);
    } else {
      final x0 = changeAhead[i];
      final x1 = changeAhead[i + 1];
      final y0 = changeSlack[i];
      final y1 = changeSlack[i + 1];
      out.add(x1 == x0 ? y0 : y0 + (y1 - y0) * (s - x0) / (x1 - x0));
    }
  }
  return out;
}();

/// s after a ride's departure within which another way leaving its stop
/// counts as a backup. Counted from the departure, not from the journey's
/// arrival. Chosen, not derived.
const backupWindow = 2700.0;

/// s a tracked vehicle may leave before somebody walking to it gets there
/// and still be caught, waving to its driver. Only GRACE catches it when
/// nobody hurries; a timetabled one is never caught by waving. Chosen,
/// not derived.
const grace = 10.0;

/// m the first stop may be away for an option only hurrying catches. Past
/// this the unhurried journey would not be offered at all. Chosen, not
/// derived.
const hurryWalkM = 800.0;

/// Whether a journey only hurrying catches is offered.
///
/// [walkS] is the walk to the first stop at the usual pace and [capS] the
/// longest such walk a hurry option may ask for ([hurryWalkM], in seconds at
/// that pace): past it, the dash is a commute. [duration] is how long the
/// journey takes hurrying and [hurry] the share of the walk that takes, so
/// left unhurried it would start `walkS * (1 - hurry)` earlier and take that
/// much longer; it must still beat [ceiling], the time walking the whole
/// way, or nobody would take it with time to spare.
bool worthHurrying(
  double walkS,
  double capS,
  double hurry,
  double duration,
  double ceiling,
) => walkS <= capS && duration + walkS * (1 - hurry) < ceiling;

/// Seconds of slack a change [ahead] s from now needs.
double changeSlackFor(double ahead) {
  final i = ahead.toInt().clamp(0, _slackByS.length - 1);
  return _slackByS[i];
}

/// `access`, stop -> seconds walked, as soon as hurrying and waving to the
/// driver ([grace]) could get there.
Map<int, double> quickest(Map<int, double> access, double hurry) => {
  for (final e in access.entries)
    e.key: (e.value * hurry - grace).clamp(0.0, double.infinity),
};

/// How hop [c] rides on: the hop alighted from, the next (hop, slot), and
/// the seconds walked after it. A null next hop ends the way.
class _How {
  const _How(this.alight, this.nextHop, this.nextSlot, this.walked);

  final int alight;
  final int? nextHop;
  final int nextSlot;
  final double walked;
}

/// Per trip or hop: per slot, the door arrival riding on, and how.
class _Cell {
  _Cell(this.door, this.how);

  final List<double> door;
  final List<_How?> how;
}

/// Per stop, the departures worth boarding: latest first as negative
/// departures, each with the per-slot door arrival and boarding hop.
class _StopProfile {
  final List<double> at = [];
  final List<List<double>> door = [];
  final List<List<int>> hop = [];
}

int _bisectRight(List<double> a, double x) {
  var lo = 0;
  var hi = a.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (x < a[mid]) {
      hi = mid;
    } else {
      lo = mid + 1;
    }
  }
  return lo;
}

int _compareScores(List<num> a, List<num> b) {
  for (var i = 0; i < a.length; i++) {
    final c = a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return 0;
}

String _wayKey(List<(int, int, double)> way) =>
    way.map((e) => '${e.$1},${e.$2},${e.$3}').join(';');

/// The search: a profile connection scan (Dibbert, Pajor, Strasser and
/// Wagner, 2013) run backwards from the door, in which every hop of every
/// trip, latest first, learns the earliest door arrival from riding it in at
/// most 1, 2 ... [rounds] rides, with every walk capped at each of [caps]
/// (longest first) - one scan for all the caps, the i-th at slot
/// `i * rounds + rides - 1` - and each stop keeps the departures worth
/// boarding.
///
/// Scheduled only, so every ride stands on the timetable and a departure is
/// always worth boarding. A change needs the slack its time ahead of [now]
/// does ([changeSlackFor]).
class Profile {
  Profile(
    this.hops,
    this.routes,
    this.transfersNear,
    this.egress,
    this.caps,
    this.rounds,
    this.now,
  ) : n = caps.length * rounds {
    final none = List<double>.filled(n, double.infinity);
    final stay = <int, _Cell>{};
    for (var c = 0; c < hops.length; c++) {
      final v = hops.to[c];
      final a = hops.arr[c];
      final t = hops.trip[c];
      final prev = stay[t];
      final door = prev == null ? List.of(none) : List.of(prev.door);
      final how = prev == null
          ? List<_How?>.filled(n, null)
          : List.of(prev.how);
      _alight(c, v, a, door, how);
      _fewer(door, how);
      _change(c, v, a, door, how);
      _fewer(door, how);
      if (door[rounds - 1] == double.infinity) continue;
      final cell = _Cell(List.of(door), List.of(how));
      stay[t] = cell;
      _via[c] = cell;
      _board(hops.from[c], hops.dep[c], c, door);
    }
  }

  final Hops hops;

  /// Feed route id per trip.
  final List<String> routes;
  final Iterable<(int, double)> Function(int stop, double limit) transfersNear;
  final Map<int, double> egress;
  final List<double> caps;
  final int rounds;
  final double now;
  final int n;

  /// Hop -> per slot, the door arrival riding on, and how.
  final Map<int, _Cell> _via = {};

  /// Stop -> latest first: -departure, (door, hop).
  final Map<int, _StopProfile> _profiles = {};

  /// Stop -> (walked, stop, caps allowing it).
  final Map<int, List<(double, int, int)>> _steps = {};

  /// Every (stop, departure, hop) boarded.
  final List<(int, double, int)> _boards = [];

  /// Stop -> see [_beside].
  final Map<int, List<(int, double)>> _besideCache = {};

  void _alight(int c, int v, double a, List<double> door, List<_How?> how) {
    // Off hop `c` at `v` and on foot to the door: a first ride.
    final e = egress[v];
    if (e == null) return;
    final allowed = caps.where((cap) => e <= cap).length;
    for (var cap = 0; cap < allowed; cap++) {
      if (a + e < door[cap * rounds]) {
        door[cap * rounds] = a + e;
        how[cap * rounds] = _How(c, null, 0, e);
      }
    }
  }

  void _change(int c, int v, double a, List<double> door, List<_How?> how) {
    // Off hop `c` at `v` and onto the best departure worth boarding at a
    // stop in reach: a ride more than that departure's.
    final stepsV = _steps.putIfAbsent(v, () {
      final list = <(double, int, int)>[
        (0.0, v, caps.where((y) => 0.0 <= y).length),
        for (final (w, x) in transfersNear(v, caps[0]))
          (x, w, caps.where((y) => x <= y).length),
      ];
      // Python's `sorted` is stable; the row index settles ties.
      final order = List<int>.generate(list.length, (i) => i)
        ..sort((i, j) {
          final d = list[i].$1.compareTo(list[j].$1);
          return d != 0 ? d : list[i].$2.compareTo(list[j].$2);
        });
      return [for (final i in order) list[i]];
    });
    final slack = changeSlackFor(a - now);
    for (final (walk, w, ok) in stepsV) {
      final x = walk + slack;
      // A slot of a shorter cap is never ahead of a longer one's.
      if (a + x >= door[(ok - 1) * rounds + 1]) break;
      final prof = _profiles[w];
      if (prof == null || prof.at[0] > -(a + x)) continue;
      final idx = _bisectRight(prof.at, -(a + x)) - 1;
      final then = prof.door[idx];
      final thenHop = prof.hop[idx];
      for (var i = 0; i < ok * rounds; i++) {
        if (i % rounds != 0 && then[i - 1] < door[i]) {
          door[i] = then[i - 1];
          how[i] = _How(c, thenHop[i - 1], i - 1, walk);
        }
      }
    }
  }

  void _fewer(List<double> door, List<_How?> how) {
    // A slot no better than the one with a ride fewer takes that one.
    for (var i = 0; i < n; i++) {
      if (i % rounds != 0 && door[i - 1] <= door[i]) {
        door[i] = door[i - 1];
        how[i] = how[i - 1];
      }
    }
  }

  void _board(int u, double d, int c, List<double> door) {
    // Hop `c`, leaving `u` at `d`, among the departures worth boarding
    // there if it beats every later one in some slot.
    _boards.add((u, d, c));
    final prof = _profiles.putIfAbsent(u, _StopProfile.new);
    if (prof.door.isNotEmpty) {
      final last = prof.door.last;
      final hop = prof.hop.last;
      var better = false;
      for (var i = 0; i < n; i++) {
        if (door[i] < last[i]) {
          better = true;
          break;
        }
      }
      if (!better) return;
      final best = List<double>.filled(n, 0);
      final bestHop = List<int>.filled(n, 0);
      for (var i = 0; i < n; i++) {
        if (door[i] < last[i]) {
          best[i] = door[i];
          bestHop[i] = c;
        } else {
          best[i] = last[i];
          bestHop[i] = hop[i];
        }
      }
      if (prof.at.isNotEmpty && prof.at.last == -d) {
        prof.door[prof.door.length - 1] = best;
        prof.hop[prof.hop.length - 1] = bestHop;
      } else {
        prof.at.add(-d);
        prof.door.add(best);
        prof.hop.add(bestHop);
      }
      return;
    }
    if (prof.at.isNotEmpty && prof.at.last == -d) {
      prof.door[prof.door.length - 1] = List.of(door);
      prof.hop[prof.hop.length - 1] = List.filled(n, c);
    } else {
      prof.at.add(-d);
      prof.door.add(List.of(door));
      prof.hop.add(List.filled(n, c));
    }
  }

  /// The way boarding hop `c` at slot `i`: per ride, the hop boarded, the
  /// hop alighted from and the seconds walked after it.
  List<(int, int, double)> chain(int c, int i) {
    final out = <(int, int, double)>[];
    int? cc = c;
    var ii = i;
    while (cc != null) {
      final h = _via[cc]!.how[ii]!;
      out.add((cc, h.alight, h.walked));
      cc = h.nextHop;
      ii = h.nextSlot;
    }
    return out;
  }

  PLeg ride(int c, int e) => PLeg(
    'ride',
    hops.dep[c],
    hops.arr[e],
    hops.from[c],
    hops.to[e],
    route: routes[hops.trip[c]],
  );

  /// For each slot, the soonest door arrival from a stop the origin walks
  /// to, the shortest walk winning a tie, as a journey with its way.
  List<(PJourney, List<(int, int, double)>)> options(
    Map<int, double> access,
    double now,
  ) {
    final best = <int, (double, int, double, int)>{};
    final entries = access.entries.toList();
    // Python's `sorted` is stable; the entry index settles ties.
    final order = List<int>.generate(entries.length, (i) => i)
      ..sort((a, b) {
        final c = entries[a].value.compareTo(entries[b].value);
        return c != 0 ? c : a.compareTo(b);
      });
    for (final k in order) {
      final u = entries[k].key;
      final t = entries[k].value;
      final prof = _profiles[u];
      if (prof == null || prof.at[0] > -(now + t)) continue;
      final idx = _bisectRight(prof.at, -(now + t)) - 1;
      final cellDoor = prof.door[idx];
      final cellHop = prof.hop[idx];
      final slots = caps.where((cap) => t <= cap).length;
      for (var i = 0; i < slots * rounds; i++) {
        if (cellDoor[i] < (best[i]?.$1 ?? double.infinity)) {
          best[i] = (cellDoor[i], u, t, cellHop[i]);
        }
      }
    }
    final found = <String, (PJourney, List<(int, int, double)>)>{};
    final foundOrder = <String>[];
    for (final e in best.entries) {
      final i = e.key;
      final (_, u, t, c) = e.value;
      final way = chain(c, i);
      final key = '$u|${_wayKey(way)}';
      if (!found.containsKey(key)) {
        found[key] = (_journey(u, t, now, way), way);
        foundOrder.add(key);
      }
    }
    return [for (final k in foundOrder) found[k]!];
  }

  /// The options only hurrying to the first stop catches, as [options]
  /// gives them: read at the stops reached at [hurry] times the walk of
  /// [access], and [grace] sooner, then kept where the first ride leaves
  /// before the usual walk gets there.
  List<(PJourney, List<(int, int, double)>)> hurrying(
    Map<int, double> access,
    double hurry,
    double now,
    List<(PJourney, List<(int, int, double)>)> found,
    double cap,
    double ceiling,
  ) {
    final taken = {for (final (_, way) in found) _wayKey(way)};
    final out = <(PJourney, List<(int, int, double)>)>[];
    for (final (j, way) in options(quickest(access, hurry), now)) {
      final walk = j.legs[0];
      final ride = j.legs[1];
      final rest = j.legs.sublist(2);
      final quick = now + access[walk.b]! * hurry;
      if (taken.contains(_wayKey(way)) || ride.dep >= now + access[walk.b]!) {
        continue;
      }
      final worth = worthHurrying(
        access[walk.b]!,
        cap,
        hurry,
        j.arr - j.dep,
        ceiling,
      );
      if (ride.dep < quick) {
        // Only a tracked vehicle is known to the second, so a timetabled
        // one is never caught by waving: with no live trips this never
        // keeps anything, but the shape is kept.
        if (ride.confidence != 'live') continue;
        if (hurry < 1 && !worth) continue;
      } else if (!worth) {
        continue;
      }
      final hurried = walk.replaced(arr: quick);
      out.add((
        PJourney([hurried, ride, ...rest], j.backups, j.aboard, true),
        way,
      ));
    }
    return out;
  }

  /// Per option of [found], soonest first, a near tie of it
  /// ([ranking.near]) as [options] gives journeys: the soonest at the door
  /// counting the minutes walked. It rides no vehicle an option or an
  /// earlier near tie rides, as that is no other way should the vehicle be
  /// late.
  List<(PJourney, List<(int, int, double)>)> near(
    Map<int, double> access,
    double now,
    List<(PJourney, List<(int, int, double)>)> found,
  ) {
    final firsts = [
      for (final (j, _) in found)
        if (j.rides > 0) j,
    ]..sort((a, b) => _compareScores(ranking.score(a), ranking.score(b)));
    final ways = _earlier(access, now, firsts);
    final taken = <int>{
      for (final (_, way) in found)
        for (final (c, _, _) in way) hops.trip[c],
    };
    final out = <(PJourney, List<(int, int, double)>)>[];
    for (final o in firsts) {
      var bestArr = double.infinity;
      var bestN = -1;
      for (var n = 0; n < ways.length; n++) {
        final (j, way) = ways[n];
        if (!ranking.near(o, j.boards!, j.arr)) continue;
        if (way.any((e) => taken.contains(hops.trip[e.$1]))) continue;
        final k = _hurried(j);
        if (k < bestArr || (k == bestArr && (bestN == -1 || n < bestN))) {
          bestArr = k;
          bestN = n;
        }
      }
      if (bestN != -1) {
        out.add(ways[bestN]);
        for (final (c, _, _) in out.last.$2) {
          taken.add(hops.trip[c]);
        }
      }
    }
    return out;
  }

  /// Per stop the origin walks to, its own soonest ways on vehicles no way of
  /// [found] rides ([_soonestFree]), soonest first, each kept where it rides
  /// no vehicle one kept before it rides.
  List<(PJourney, List<(int, int, double)>)> close(
    Map<int, double> access,
    double now,
    List<(PJourney, List<(int, int, double)>)> found,
  ) {
    final taken = <int>{
      for (final (_, way) in found)
        for (final (c, _, _) in way) hops.trip[c],
    };
    final ways = <(PJourney, List<(int, int, double)>)>[];
    for (final e in access.entries) {
      ways.addAll(_soonestFree(e.key, e.value, now, taken));
    }
    // Python's `sorted` is stable; the index settles ties.
    final order = List<int>.generate(ways.length, (i) => i)
      ..sort((a, b) {
        final c = _compareScores(
          ranking.score(ways[a].$1),
          ranking.score(ways[b].$1),
        );
        return c != 0 ? c : a.compareTo(b);
      });
    final out = <(PJourney, List<(int, int, double)>)>[];
    for (final i in order) {
      final (j, way) = ways[i];
      final trips = {for (final (c, _, _) in way) hops.trip[c]};
      if (trips.isNotEmpty && trips.intersection(taken).isEmpty) {
        out.add((j, way));
        taken.addAll(trips);
      }
    }
    return out;
  }

  /// Per slot, the soonest way to the door from [u], [t] s away, riding no
  /// trip of [taken], as [options] gives journeys: read off every boarding at
  /// [u], a tie at the door going to the later departure, then to the hop met
  /// first. Mirrors `_Profile._soonest_free`.
  List<(PJourney, List<(int, int, double)>)> _soonestFree(
    int u,
    double t,
    double now,
    Set<int> taken,
  ) {
    final catchable = [
      for (final (d, c) in _boardingAt(u))
        if (d >= now + t) (d, c),
    ];
    final slots = caps.where((cap) => t <= cap).length;
    final ways = <String, List<(int, int, double)>>{};
    final order = <String>[];
    for (var i = 0; i < slots * rounds; i++) {
      final ranked = [
        for (final (d, c) in catchable) (_via[c]!.door[i], d, c),
      ]..sort((a, b) {
          if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
          if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
          return a.$3.compareTo(b.$3);
        });
      for (final (arr, _, c) in ranked) {
        if (arr == double.infinity) break;
        final way = chain(c, i);
        if (way.any((e) => taken.contains(hops.trip[e.$1]))) continue;
        final key = _wayKey(way);
        if (!ways.containsKey(key)) {
          ways[key] = way;
          order.add(key);
        }
        break;
      }
    }
    return [
      for (final key in order) (_journey(u, t, now, ways[key]!), ways[key]!),
    ];
  }

  Map<int, List<(double, int)>>? _atStop;

  /// Every (departure, hop) boarded at stop [u].
  List<(double, int)> _boardingAt(int u) {
    final at = _atStop ??= () {
      final got = <int, List<(double, int)>>{};
      for (final (w, d, c) in _boards) {
        (got[w] ??= []).add((d, c));
      }
      return got;
    }();
    return at[u] ?? const [];
  }

  Map<int, List<(int, double, int)>>? _onTrip;

  /// Every (stop, departure, hop) boarded on [trip].
  List<(int, double, int)> _tripBoards(int trip) {
    final on = _onTrip ??= () {
      final got = <int, List<(int, double, int)>>{};
      for (final b in _boards) {
        (got[hops.trip[b.$3]] ??= []).add(b);
      }
      return got;
    }();
    return on[trip] ?? const [];
  }

  /// Each of [found], its first vehicle boarded instead at the stop the
  /// origin walks least to among those it calls at before it is left and
  /// leaves after the walk there; as it was where none walks less, or where
  /// the move would make it a bus waited for with rides added. Mirrors
  /// `_Profile.reboarded`.
  List<(PJourney, List<(int, int, double)>)> reboarded(
    Map<int, double> access,
    double now,
    List<(PJourney, List<(int, int, double)>)> found,
  ) {
    final leaves = _leaves();
    return [
      for (final (j, way) in found) _reboardedOne(access, now, leaves, j, way),
    ];
  }

  (PJourney, List<(int, int, double)>) _reboardedOne(
    Map<int, double> access,
    double now,
    Map<(int, int), double> leaves,
    PJourney j,
    List<(int, int, double)> way,
  ) {
    final (c, e, walked) = way.first;
    double? bestWalk;
    var bestHop = -1;
    // hops are latest first and a trip's later hop first on a tie, so its
    // hops boarded no later than `e` are those from `e` on
    for (final (u, d, h) in _tripBoards(hops.trip[c])) {
      final walk = access[u];
      if (h < e || walk == null || now + walk > d) continue;
      if (bestWalk == null ||
          walk < bestWalk ||
          (walk == bestWalk && h < bestHop)) {
        bestWalk = walk;
        bestHop = h;
      }
    }
    if (bestWalk == null || bestWalk >= access[hops.from[c]]!) return (j, way);
    final moved = [(bestHop, e, walked), ...way.skip(1)];
    if (_waits(moved, leaves)) return (j, way);
    final got = _journey(hops.from[bestHop], bestWalk, now, moved);
    return (
      PJourney(got.legs, got.backups, got.aboard, got.hurry, j.boards),
      moved,
    );
  }

  /// Every way from a stop the origin walks to that is a near tie of one of
  /// [firsts], but for those [_waits] says waited for a bus with rides
  /// added: boardings the options pass over, as they leave earlier and
  /// arrive later.
  List<(PJourney, List<(int, int, double)>)> _earlier(
    Map<int, double> access,
    double now,
    List<PJourney> firsts,
  ) {
    final leaves = _leaves();
    final out = <String, (PJourney, List<(int, int, double)>)>{};
    final outOrder = <String>[];
    for (final (u, d, c) in _boards) {
      final t = access[u];
      if (t == null || d < now + t) continue;
      final door = _via[c]!.door;
      final slots = caps.where((cap) => t <= cap).length;
      for (var i = 0; i < slots * rounds; i++) {
        final arr = door[i];
        if (arr == double.infinity ||
            (i % rounds != 0 && arr == door[i - 1]) ||
            !firsts.any((o) => ranking.near(o, d, arr))) {
          continue;
        }
        final way = chain(c, i);
        final key = '$u|${_wayKey(way)}';
        if (!out.containsKey(key) && !_waits(way, leaves)) {
          out[key] = (_journey(u, t, now, way), way);
          outOrder.add(key);
        }
      }
    }
    return [for (final k in outOrder) out[k]!];
  }

  /// The walk from the origin to `u`, `t` seconds, then [way].
  PJourney _journey(int u, double t, double now, List<(int, int, double)> way) {
    final rides = [for (final (c, e, _) in way) ride(c, e)];
    return PJourney([
      PLeg('walk', now, now + t, -1, u),
      ...onward(rides, [for (final (_, _, w) in way) w]),
    ]);
  }

  /// Each journey with, per leg, the other ways to the door from where the
  /// leg boards.
  List<PJourney> backed(List<(PJourney, List<(int, int, double)>)> found) {
    final after = <int, double>{};
    for (final (j, _) in found) {
      for (final leg in j.legs) {
        if (leg.kind == 'ride') {
          final prev = after[leg.a];
          if (prev == null || leg.dep < prev) after[leg.a] = leg.dep;
        }
      }
    }
    final ways =
        <int, Map<String, (double, double, double, List<(int, int, double)>)>>{
          for (final u in after.keys) u: {},
        };
    final leaves = _leaves();
    for (final (u, d, c) in _boards) {
      if (d <= (after[u] ?? double.infinity)) continue;
      final door = _via[c]!.door;
      for (var i = 0; i < door.length; i++) {
        final arr = door[i];
        if (arr == double.infinity || (i % rounds != 0 && arr == door[i - 1])) {
          continue;
        }
        final way = chain(c, i);
        if (!_waits(way, leaves)) {
          final key = _wayKey(way);
          ways[u]!.putIfAbsent(
            key,
            () => (d, arr, way.fold(0.0, (s, e) => s + e.$3), way),
          );
        }
      }
    }
    return [
      for (final (j, way) in found) j.withBackups(_backups(j, way, ways)),
    ];
  }

  /// When each (trip, stop) boarding leaves.
  Map<(int, int), double> _leaves() => {
    for (final (u, d, c) in _boards) (hops.trip[c], u): d,
  };

  /// Whether a later ride of [way] could have been boarded, short of where
  /// it is left, at or beside a stop an earlier one boards, after leaving
  /// then and walking over.
  bool _waits(List<(int, int, double)> way, Map<(int, int), double> leaves) {
    for (var k = 0; k < way.length; k++) {
      final (c, e, _) = way[k];
      for (var b = 0; b < k; b++) {
        final bb = way[b].$1;
        for (final (w, x) in _beside(hops.from[bb])) {
          final v = leaves[(hops.trip[c], w)] ?? -double.infinity;
          if (hops.dep[bb] + x <= v && v <= hops.dep[e]) return true;
        }
      }
    }
    return false;
  }

  /// `u` and the stops within the shortest walk cap of it, each with the
  /// seconds walked there.
  List<(int, double)> _beside(int u) => _besideCache.putIfAbsent(
    u,
    () => [(u, 0.0), ...transfersNear(u, caps.last)],
  );

  List<List<PBackup>> _backups(
    PJourney j,
    List<(int, int, double)> way,
    Map<int, Map<String, (double, double, double, List<(int, int, double)>)>>
    ways,
  ) {
    final trips = [for (final (c, _, _) in way) hops.trip[c]];
    final rideIdx = [
      for (var i = 0; i < j.legs.length; i++)
        if (j.legs[i].kind == 'ride') i,
    ];
    final mine = <int, int>{};
    for (var k = 0; k < trips.length && k < rideIdx.length; k++) {
      mine[trips[k]] = rideIdx[k];
    }
    final out = <List<PBackup>>[];
    for (final leg in j.legs) {
      final runs =
          <String, List<(double, double, double, List<(int, int, double)>)>>{};
      for (final v in (ways[leg.a] ?? {}).values) {
        final (d, arr, walked, back) = v;
        if (leg.kind == 'ride' && leg.dep < d && d <= leg.dep + backupWindow) {
          final routeKey = [for (final (c, _, _) in back) routes[hops.trip[c]]]
              .join('\n');
          (runs[routeKey] ??= []).add((d, arr, walked, back));
        }
      }
      final scored =
          <
            (
              (double, double, int, double, int),
              List<(int, int, double)>,
              List<int>,
            )
          >[];
      for (final held in runs.values) {
        held.sort(_compareHeld);
        final first = held.first.$1;
        for (final (d, arr, walked, back) in held) {
          if (d != first) continue;
          final planned = [
            for (final (c, _, _) in back) mine[hops.trip[c]] ?? -1,
          ];
          scored.add((
            (d, arr, back.length, walked, planned.where((i) => i >= 0).length),
            back,
            planned,
          ));
        }
      }
      // Whatever beats a way sorts before it, so the kept ones are all it
      // needs checking against.
      scored.sort((a, b) {
        final c = b.$1.$1.compareTo(a.$1.$1);
        return c != 0 ? c : _compareBackupScore(a.$1, b.$1);
      });
      final kept =
          <
            (
              (double, double, int, double, int),
              List<(int, int, double)>,
              List<int>,
            )
          >[];
      for (final s in scored) {
        if (!kept.any((k) => _beats(k.$1, s.$1))) kept.add(s);
      }
      kept.sort((a, b) {
        final c = _compareBackupScore(a.$1, b.$1);
        if (c != 0) return c;
        final d = _compareWay(a.$2, b.$2);
        return d != 0 ? d : _compareInts(a.$3, b.$3);
      });
      out.add([
        for (final (s, back, planned) in kept)
          PBackup(
            [for (final (c, e, _) in back) ride(c, e)],
            s.$2,
            [for (final (_, _, w) in back) w],
            planned,
          ),
      ]);
    }
    return out;
  }
}

/// Door arrival plus the seconds walked, which settles near ties.
double _hurried(PJourney j) => j.arr + j.walking;

/// Whether backup score [a] - departure, door arrival, rides, seconds
/// walked, rides on the journey's vehicles - is another than [b] and nowhere
/// worse, leaving later being better.
bool _beats(
  (double, double, int, double, int) a,
  (double, double, int, double, int) b,
) =>
    a != b &&
    a.$1 >= b.$1 &&
    a.$2 <= b.$2 &&
    a.$3 <= b.$3 &&
    a.$4 <= b.$4 &&
    a.$5 <= b.$5;

int _compareBackupScore(
  (double, double, int, double, int) a,
  (double, double, int, double, int) b,
) {
  var c = a.$1.compareTo(b.$1);
  if (c != 0) return c;
  c = a.$2.compareTo(b.$2);
  if (c != 0) return c;
  c = a.$3.compareTo(b.$3);
  if (c != 0) return c;
  c = a.$4.compareTo(b.$4);
  if (c != 0) return c;
  return a.$5.compareTo(b.$5);
}

int _compareHeld(
  (double, double, double, List<(int, int, double)>) a,
  (double, double, double, List<(int, int, double)>) b,
) {
  var c = a.$1.compareTo(b.$1);
  if (c != 0) return c;
  c = a.$2.compareTo(b.$2);
  if (c != 0) return c;
  c = a.$3.compareTo(b.$3);
  if (c != 0) return c;
  return _compareWay(a.$4, b.$4);
}

int _compareWay(List<(int, int, double)> a, List<(int, int, double)> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    var c = a[i].$1.compareTo(b[i].$1);
    if (c != 0) return c;
    c = a[i].$2.compareTo(b[i].$2);
    if (c != 0) return c;
    c = a[i].$3.compareTo(b[i].$3);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}

int _compareInts(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final c = a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}
