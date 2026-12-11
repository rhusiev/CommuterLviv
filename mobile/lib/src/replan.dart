/// One reroute trigger evaluated against a followed journey: what to do, and
/// why for the shadow log. Pure logic, no I/O: the caller feeds it the
/// follower's numbers and it answers. Acting on the answer stays with the
/// caller while the shadow log tunes the thresholds.
///
/// Threshold sources: `follow.dart` for what the follower already measures
/// (boarding, astray, passed), the offline advice for the rest. Starting
/// values, all chosen, not derived.
library;

import 'package:flutter/foundation.dart';

import 'models.dart';

/// What the app should do about a followed journey right now.
enum ReplanAction {
  /// Hold the plan. In shadow mode this is still logged.
  none,

  /// Ask the server, but follow the answer only when the plan broke or
  /// another arrives clearly sooner.
  silentCheck,

  /// A missed connection: show the stored fallback at once, and search in
  /// parallel for what follows it.
  showFallback,

  /// A broken plan or a tap: search now, replacing a running search.
  searchNow,
}

/// [ReplanDecider.decide] answered.
class ReplanDecision {
  const ReplanDecision(this.action, this.reason);

  final ReplanAction action;
  final String reason;

  @override
  String toString() => '${action.name} ($reason)';
}

/// [ReplanDecider.adopt] answered.
class AdoptVerdict {
  const AdoptVerdict(this.adopt, this.reason);

  /// Whether to follow the searched option in place of the journey now
  /// followed.
  final bool adopt;
  final String reason;

  @override
  String toString() => '${adopt ? 'adopt' : 'keep'} ($reason)';
}

/// Everything [ReplanDecider.decide] reads, measured by the caller.
class ReplanInput {
  const ReplanInput({
    this.userTap = false,
    this.offline = false,
    this.hasFallback = false,
    this.onWalk = false,
    this.onRide = false,
    this.offM = 0,
    this.accuracyM = 0,
    this.fixesOver = 0,
    this.overS = 0,
    this.unknownVeh = false,
    this.hasFix = true,
    this.passedStop = false,
    this.slackS = 1 << 30,
    this.slackHits = 0,
    this.delayShiftMin = 0,
    this.gpsGapS = 0,
    this.waiting = false,
    this.ridingTransfer = false,
    this.finalLeg = false,
    this.nowS = 0,
    this.lastSearchS = -1000000,
    this.searchInFlight = false,
    this.lastPeriodicS = -1000000,
    this.lastCheckS = -1000000,
    this.reconnectedAgoS = -1,
    this.broken = false,
  });

  final bool userTap;
  final bool offline;
  final bool hasFallback;
  final bool onWalk;
  final bool onRide;

  /// Metres off the followed line, and the fix accuracy behind them.
  final double offM;
  final double accuracyM;

  /// Fixes over the line's tolerance, and seconds over it.
  final int fixesOver;
  final int overS;

  /// Riding with an unknown vehicle id, or with no fix at all.
  final bool unknownVeh;
  final bool hasFix;

  /// Whether the ride carried the follower past its stop.
  final bool passedStop;

  /// Connection slack in seconds, in this many predictions in a row.
  final int slackS;
  final int slackHits;

  /// How far the arrivals moved since the last search, in minutes.
  final int delayShiftMin;

  /// Seconds without a fix.
  final int gpsGapS;

  final bool waiting;
  final bool ridingTransfer;
  final bool finalLeg;

  /// Unix seconds now, and of the last search, periodic check and any check.
  final int nowS;
  final int lastSearchS;
  final bool searchInFlight;
  final int lastPeriodicS;
  final int lastCheckS;

  /// Seconds since the connection came back, or -1.
  final int reconnectedAgoS;

  /// The plan no longer works: missed, passed or astray.
  final bool broken;

  ReplanInput copyWith({
    bool? userTap,
    bool? offline,
    bool? hasFallback,
    bool? onWalk,
    bool? onRide,
    double? offM,
    double? accuracyM,
    int? fixesOver,
    int? overS,
    bool? unknownVeh,
    bool? hasFix,
    bool? passedStop,
    int? slackS,
    int? slackHits,
    int? delayShiftMin,
    int? gpsGapS,
    bool? waiting,
    bool? ridingTransfer,
    bool? finalLeg,
    int? nowS,
    int? lastSearchS,
    bool? searchInFlight,
    int? lastPeriodicS,
    int? lastCheckS,
    int? reconnectedAgoS,
    bool? broken,
  }) => ReplanInput(
    userTap: userTap ?? this.userTap,
    offline: offline ?? this.offline,
    hasFallback: hasFallback ?? this.hasFallback,
    onWalk: onWalk ?? this.onWalk,
    onRide: onRide ?? this.onRide,
    offM: offM ?? this.offM,
    accuracyM: accuracyM ?? this.accuracyM,
    fixesOver: fixesOver ?? this.fixesOver,
    overS: overS ?? this.overS,
    unknownVeh: unknownVeh ?? this.unknownVeh,
    hasFix: hasFix ?? this.hasFix,
    passedStop: passedStop ?? this.passedStop,
    slackS: slackS ?? this.slackS,
    slackHits: slackHits ?? this.slackHits,
    delayShiftMin: delayShiftMin ?? this.delayShiftMin,
    gpsGapS: gpsGapS ?? this.gpsGapS,
    waiting: waiting ?? this.waiting,
    ridingTransfer: ridingTransfer ?? this.ridingTransfer,
    finalLeg: finalLeg ?? this.finalLeg,
    nowS: nowS ?? this.nowS,
    lastSearchS: lastSearchS ?? this.lastSearchS,
    searchInFlight: searchInFlight ?? this.searchInFlight,
    lastPeriodicS: lastPeriodicS ?? this.lastPeriodicS,
    lastCheckS: lastCheckS ?? this.lastCheckS,
    reconnectedAgoS: reconnectedAgoS ?? this.reconnectedAgoS,
    broken: broken ?? this.broken,
  );
}

class ReplanDecider {
  // Off the walked line: over max(40 m, 2x accuracy), 3 fixes, 15 s.
  static const walkOffM = 40.0;
  static const walkFixes = 3;
  static const walkOverS = 15;

  // Off the ridden line: over 150 m for 30 s (follow.dart _passedM scale).
  static const rideOffM = 150.0;
  static const rideOverS = 30;

  // A connection is at risk under 60 s of slack twice, missed below zero
  // twice.
  static const slackRiskS = 60;
  static const slackHits = 2;

  // A delay shift worth searching again for.
  static const delayShiftMin = 3;

  // No fix for this long: hold an estimate, never reroute on the gap.
  static const gpsGapS = 30;

  // Silent checks: every 3 min waiting, every 5 min riding with a transfer
  // ahead, none on the final leg. One check if the connection came back and
  // the last check is over a minute old.
  static const periodicWaitS = 180;
  static const periodicRideS = 300;
  static const reconnectStableS = 5;
  static const reconnectStaleS = 60;

  /// How much sooner a plan must arrive to be followed instead, mirroring
  /// `betterPlan` (legs.dart). Kept in sync with it by hand.
  static const betterS = 120;

  // At most this long between automatic searches: 20 s for a broken plan
  // (the repath throttle), 60 s for anything else.
  static const minBrokenS = 20;
  static const minOtherS = 60;

  static bool _due(int now, int last, int every) => now - last >= every;

  /// What to do about the followed journey. First match wins, so a tap beats
  /// a throttle and a missed connection beats a quiet check.
  static ReplanDecision decide(ReplanInput i) {
    if (i.userTap) {
      return const ReplanDecision(
        ReplanAction.searchNow,
        'tap bypasses the throttle',
      );
    }
    if (i.offline) {
      // Without a server only the stored fallback can save the journey.
      if (i.broken && i.hasFallback) {
        return const ReplanDecision(
          ReplanAction.showFallback,
          'offline with a stored fallback',
        );
      }
      return const ReplanDecision(ReplanAction.none, 'offline, holding');
    }
    if (i.searchInFlight) {
      return const ReplanDecision(
        ReplanAction.none,
        'a search is already running',
      );
    }
    if (i.broken) {
      if (!_due(i.nowS, i.lastSearchS, minBrokenS)) {
        return const ReplanDecision(ReplanAction.none, 'broken, throttled');
      }
      return const ReplanDecision(ReplanAction.searchNow, 'plan broken');
    }
    if (i.slackHits >= slackHits) {
      if (i.slackS < 0) {
        return const ReplanDecision(
          ReplanAction.showFallback,
          'connection missed',
        );
      }
      if (i.slackS < slackRiskS) {
        if (!_due(i.nowS, i.lastSearchS, minOtherS)) {
          return const ReplanDecision(
            ReplanAction.none,
            'connection at risk, throttled',
          );
        }
        return const ReplanDecision(
          ReplanAction.silentCheck,
          'connection at risk',
        );
      }
    }
    if (i.delayShiftMin >= delayShiftMin) {
      if (!_due(i.nowS, i.lastSearchS, minOtherS)) {
        return const ReplanDecision(
          ReplanAction.none,
          'delay moved, throttled',
        );
      }
      return const ReplanDecision(ReplanAction.silentCheck, 'delay moved');
    }
    if (i.onWalk &&
        i.hasFix &&
        i.offM > walkOffM &&
        i.offM > 2 * i.accuracyM &&
        i.fixesOver >= walkFixes &&
        i.overS >= walkOverS) {
      if (!_due(i.nowS, i.lastSearchS, minOtherS)) {
        return const ReplanDecision(
          ReplanAction.none,
          'off the walk, throttled',
        );
      }
      return const ReplanDecision(ReplanAction.searchNow, 'off the walk');
    }
    if (i.onRide &&
        !i.unknownVeh &&
        i.offM > rideOffM &&
        i.overS >= rideOverS) {
      if (!_due(i.nowS, i.lastSearchS, minOtherS)) {
        return const ReplanDecision(
          ReplanAction.none,
          'off the ride, throttled',
        );
      }
      return const ReplanDecision(ReplanAction.searchNow, 'off the ride');
    }
    if (i.passedStop) {
      if (!_due(i.nowS, i.lastSearchS, minBrokenS)) {
        return const ReplanDecision(
          ReplanAction.none,
          'past the stop, throttled',
        );
      }
      return const ReplanDecision(ReplanAction.searchNow, 'past the stop');
    }
    if (i.waiting &&
        _due(i.nowS, i.lastPeriodicS, periodicWaitS) &&
        _due(i.nowS, i.lastSearchS, minOtherS)) {
      return const ReplanDecision(ReplanAction.silentCheck, 'waiting check');
    }
    if (i.ridingTransfer &&
        !i.finalLeg &&
        _due(i.nowS, i.lastPeriodicS, periodicRideS) &&
        _due(i.nowS, i.lastSearchS, minOtherS)) {
      return const ReplanDecision(ReplanAction.silentCheck, 'riding check');
    }
    if (i.reconnectedAgoS >= reconnectStableS &&
        _due(i.nowS, i.lastCheckS, reconnectStaleS)) {
      return const ReplanDecision(
        ReplanAction.silentCheck,
        'reconnected check',
      );
    }
    if (i.gpsGapS >= gpsGapS) {
      return const ReplanDecision(
        ReplanAction.none,
        'no fix, holding the estimate',
      );
    }
    return const ReplanDecision(ReplanAction.none, 'plan holds');
  }

  /// Whether to follow the searched option arriving at [bestArr] in place of
  /// the journey arriving at [currentArr]: the best the planner offers when
  /// the plan is [broken], else one at least [betterS] sooner. [same] is
  /// whether the option is the journey already followed. Mirrors
  /// `betterPlan` + `samePlan` (legs.dart) for the shadow log; the callers
  /// keep using those.
  static AdoptVerdict adopt({
    required bool broken,
    required int? bestArr,
    required int currentArr,
    required bool same,
  }) {
    if (bestArr == null || same) {
      return const AdoptVerdict(false, 'no better plan');
    }
    final saving = currentArr - bestArr;
    if (broken) {
      return AdoptVerdict(true, 'plan broken, saving $saving s');
    }
    if (saving >= betterS) {
      return AdoptVerdict(true, 'saving $saving s');
    }
    return AdoptVerdict(false, 'saving only $saving s');
  }
}

/// A journey from the stored fallback when the server cannot be asked: the
/// legs up to the first ride from [leg] on with another way, then its rides
/// and a walk to the door. The times are the timetable's, so it rides with
/// [Confidence.schedule] and never claims to be tracked. A way whose first
/// ride has already left is no fallback: the rider is off the walked line,
/// not at the stop. Null when no ride from [leg] on carries a way still
/// ahead.
Journey? offlineFallback(Journey journey, int leg, {required int now}) {
  for (var i = leg; i < journey.legs.length; i++) {
    final backs = journey.legs[i].backups;
    if (journey.legs[i].walking || backs.isEmpty) continue;
    final b = backs.first;
    if (b.rides.isEmpty || b.rides.first.dep <= now) continue;
    final kept = journey.legs.sublist(0, i);
    final last = b.rides.last;
    return Journey(
      dep: kept.isEmpty ? b.rides.first.dep : kept.first.dep,
      arr: b.arr,
      rides: kept.where((l) => !l.walking).length + b.rides.length,
      live: false,
      confidence: Confidence.schedule,
      legs: [
        ...kept,
        ...b.rides,
        Leg(kind: 'walk', dep: last.arr, arr: b.arr, a: last.b, b: -1),
      ],
    );
  }
  return null;
}

/// The shadow log: what the decider said at [where], and nothing else. The
/// rider never sees it; the logs tune the thresholds before anything acts on
/// them.
void replanShadow(Object decision, String where) {
  debugPrint('replan $where: $decision');
}
