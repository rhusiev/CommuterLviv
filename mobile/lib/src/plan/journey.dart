/// What a scheduled search answers: walks and rides, and the backups behind
/// each ride. A Dart port of `commuterlviv/plan/journey.py`, scheduled only:
/// no vehicle is ever tracked, so `veh` is always null and `live` false.
library;

/// Weakest first, so `min` over this order is the weakest ground a journey
/// stands on. Mirrors `plan/journey.py` (`CONFIDENCE`).
const confidenceOrder = ['quiet', 'schedule', 'terminus', 'live'];

/// One unbroken movement. `route` is null on a walk. Scheduled only: `veh`
/// is always null, `live` always false, `confidence` always `schedule`.
class PLeg {
  const PLeg(
    this.kind,
    this.dep,
    this.arr,
    this.a,
    this.b, {
    this.route,
    this.live = false,
    this.confidence = 'schedule',
  });

  /// `walk` or `ride`.
  final String kind;

  /// Unix seconds.
  final double dep;
  final double arr;

  /// Timetable stop index, or -1 for the door at either end.
  final int a;
  final int b;

  /// Feed route id, null on a walk.
  final String? route;

  /// Whether a tracked vehicle rides this leg: never, scheduled only.
  final bool live;
  final String confidence;

  PLeg replaced({double? dep, double? arr}) => PLeg(
    kind,
    dep ?? this.dep,
    arr ?? this.arr,
    a,
    b,
    route: route,
    live: live,
    confidence: confidence,
  );
}

/// Another way to the door from where a ride boards: the rides it takes, the
/// first leaving from there, when it reaches the door and the seconds walked
/// after each ride. `planned` is, per ride, the index of the journey's leg
/// riding the same trip, or -1. `option` is the place in the list of the
/// journey riding exactly these rides, or -1.
class PBackup {
  const PBackup(
    this.rides,
    this.arr,
    this.walks,
    this.planned, [
    this.option = -1,
  ]);

  final List<PLeg> rides;
  final double arr;
  final List<double> walks;
  final List<int> planned;
  final int option;

  double get walk => walks.fold(0.0, (s, w) => s + w);

  /// As a journey's legs, from the stop it leaves on.
  List<PLeg> legs() => onward(rides, walks);

  PBackup withOption(int option) => PBackup(rides, arr, walks, planned, option);
}

/// Legs riding [rides] in turn, each followed by a walk of the seconds in
/// [walks] to where the next boards, or to the door after the last.
List<PLeg> onward(List<PLeg> rides, List<double> walks) {
  final out = <PLeg>[];
  for (var k = 0; k < rides.length; k++) {
    final ride = rides[k];
    out.add(ride);
    final to = k + 1 < rides.length ? rides[k + 1].a : -1;
    if (to != ride.b) {
      out.add(PLeg('walk', ride.arr, ride.arr + walks[k], ride.b, to));
    }
  }
  return out;
}

class PJourney {
  const PJourney(
    this.legs, [
    this.backups = const [],
    this.aboard = false,
    this.hurry = false,
    this.tiedAt,
  ]);

  final List<PLeg> legs;

  /// Per leg, the other ways to the door from where it boards.
  final List<List<PBackup>> backups;
  final bool aboard;
  final bool hurry;

  /// When its first vehicle left the stop it was found boarding at, where
  /// `_reboarded` moved it to a stop nearer the origin. `rank` judges near
  /// ties by it.
  final double? tiedAt;

  /// How many ways back up the weakest ride, for the ranking to prefer.
  int get backup {
    var out = 0;
    var first = true;
    for (var i = 0; i < legs.length; i++) {
      if (legs[i].kind != 'ride' || (i == 0 && aboard)) continue;
      final backs = i < backups.length ? backups[i] : const <PBackup>[];
      final n = backs.where((b) => !b.planned.contains(i)).length;
      if (first || n < out) {
        out = n;
        first = false;
      }
    }
    return out;
  }

  double get dep => legs.first.dep;
  double get arr => legs.last.arr;
  int get rides => legs.where((l) => l.kind == 'ride').length;

  /// When the first ride leaves for judging a near tie: from the stop it was
  /// found boarding at ([tiedAt]).
  double? get tied => tiedAt ?? boards;

  /// When the first ride leaves, or null on a walk.
  double? get boards {
    for (final leg in legs) {
      if (leg.kind == 'ride') return leg.dep;
    }
    return null;
  }

  /// True when every ride in it is a vehicle the model can see: never, with
  /// no live trips.
  bool get live {
    final rides = [
      for (final l in legs)
        if (l.kind == 'ride') l,
    ];
    return rides.isNotEmpty && rides.every((l) => l.live);
  }

  double get walking =>
      legs.fold(0.0, (s, l) => s + (l.kind == 'walk' ? l.arr - l.dep : 0.0));

  /// Whether any ride rests on the timetable alone, with no vehicle
  /// tracked for it. A `terminus` ride has a vehicle seen, so it does not
  /// count here.
  bool get timetable => legs.any(
    (l) =>
        l.kind == 'ride' &&
        (l.confidence == 'schedule' || l.confidence == 'quiet'),
  );

  /// The weakest ground any ride in it stands on.
  String get confidence {
    var weakest = 'live';
    for (final leg in legs) {
      if (leg.kind != 'ride') continue;
      if (confidenceOrder.indexOf(leg.confidence) <
          confidenceOrder.indexOf(weakest)) {
        weakest = leg.confidence;
      }
    }
    return weakest;
  }

  PJourney withBackups(List<List<PBackup>> backups) =>
      PJourney(legs, backups, aboard, hurry, tiedAt);
}
