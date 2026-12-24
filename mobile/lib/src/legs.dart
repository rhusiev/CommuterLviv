import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'eta.dart';
import 'follow.dart';
import 'models.dart';

enum PlanRowKind { walk, wait, ride }

/// One line of a journey's plan: a leg, or the wait at a stop before a ride.
class PlanRow {
  const PlanRow(
    this.kind,
    this.leg, {
    required this.dep,
    required this.arr,
    required this.a,
    required this.b,
    this.route,
    this.change = false,
  });

  final PlanRowKind kind;

  /// The journey leg it belongs to, the ride waited for on a wait
  final int leg;
  final int dep;
  final int arr;

  /// The stops it is from and to, -1 for the door; a wait's are both the stop
  final int a;
  final int b;
  final int? route;

  /// A walk between two rides
  final bool change;
}

/// A shorter gap before a ride is not worth a line of its own
const waitMinS = 60;

/// The seconds between leg [i] leaving and the leg before it arriving: the wait
/// at the stop when [i] is a ride. Nothing comes before the first leg
int waitBefore(Journey j, int i) =>
    i > 0 ? j.legs[i].dep - j.legs[i - 1].arr : 0;

/// One shown stretch of a journey: a walk, the wait before a ride (once it
/// is worth listing), or a ride. A wait too short to list rides on its
/// ride's minutes instead.
typedef Part = ({int leg, PlanRowKind kind, int minutes});

/// The minutes shown for each part of [j], read off the clock times shown: a
/// part lasts from the shown minute it starts at to the shown minute it ends
/// at. So the parts sum to the headline [shownSpanMinutes], and a ride's shown
/// clock time is the leave time plus the parts before it. Parts rounded on
/// their own read as a journey that cannot be added up (22 min over a 16 min
/// wait and a 7 min ride). A part inside one clock minute shows 0, as its two
/// clock times do.
List<Part> partMinutes(Journey j) {
  int minute(int s) => s ~/ 60;
  final out = <Part>[];
  for (final (i, leg) in j.legs.indexed) {
    if (leg.kind == 'walk') {
      out.add((
        leg: i,
        kind: PlanRowKind.walk,
        minutes: minute(leg.arr) - minute(leg.dep),
      ));
      continue;
    }
    final from = i > 0 ? j.legs[i - 1].arr : leg.dep;
    if (waitBefore(j, i) >= waitMinS) {
      out.add((
        leg: i,
        kind: PlanRowKind.wait,
        minutes: minute(leg.dep) - minute(from),
      ));
      out.add((
        leg: i,
        kind: PlanRowKind.ride,
        minutes: minute(leg.arr) - minute(leg.dep),
      ));
    } else {
      out.add((
        leg: i,
        kind: PlanRowKind.ride,
        minutes: minute(leg.arr) - minute(from),
      ));
    }
  }
  return out;
}

/// The journey's legs in order, with a wait wherever a ride leaves a minute or
/// more after the leg before it got there
List<PlanRow> rows(Journey j) => rowsOf(j.legs, j.legs);

/// A walk that starts where it ends, from a stop or to the door beside it,
/// and that the plan gives no time: a step with nothing to do, so it is not
/// listed
bool emptyWalk(Leg leg) =>
    leg.kind == 'walk' && leg.arr <= leg.dep && along(leg.pts) < _emptyM;

/// A walk shorter than this goes nowhere: a stop's own position, rounded
const _emptyM = 1.0;

/// [rows] of legs already carrying their times. Which walks are empty is read
/// off the [planned] legs: a walk under way that live times end now is still
/// the step under way
List<PlanRow> rowsOf(List<Leg> legs, List<Leg> planned) {
  final out = <PlanRow>[];
  for (final (i, leg) in legs.indexed) {
    if (leg.kind == 'walk') {
      if (emptyWalk(planned[i])) continue;
      // Consecutive walks are folded before they are sent, so a walk with a
      // ride either side is the change itself
      final change = leg.b >= 0 && i > 0 && i < legs.length - 1;
      out.add(
        PlanRow(
          PlanRowKind.walk,
          i,
          dep: leg.dep,
          arr: leg.arr,
          a: leg.a,
          b: leg.b,
          change: change,
        ),
      );
      continue;
    }
    if (i > 0 && leg.dep - legs[i - 1].arr >= waitMinS) {
      out.add(
        PlanRow(
          PlanRowKind.wait,
          i,
          dep: legs[i - 1].arr,
          arr: leg.dep,
          a: leg.a,
          b: leg.a,
        ),
      );
    }
    out.add(
      PlanRow(
        PlanRowKind.ride,
        i,
        dep: leg.dep,
        arr: leg.arr,
        a: leg.a,
        b: leg.b,
        route: leg.route,
      ),
    );
  }
  return out;
}

const _rowOf = {
  StageKind.walk: PlanRowKind.walk,
  StageKind.wait: PlanRowKind.wait,
  StageKind.ride: PlanRowKind.ride,
};

/// The row [stage] is at: its own kind on its leg, else the leg's last row -
/// the ride, when its wait was too short to list. On an empty walk, which has
/// no row, the next row: the step it leads straight into, or past the end
/// when it was the last. -1 once arrived
int current(List<PlanRow> list, Stage stage) {
  final kind = _rowOf[stage.kind];
  if (kind == null) return -1;
  final same = list.indexWhere((r) => r.leg == stage.leg && r.kind == kind);
  if (same >= 0) return same;
  final next = list.indexWhere((r) => r.leg > stage.leg);
  if (!list.any((r) => r.leg == stage.leg)) {
    return next < 0 ? list.length : next;
  }
  return (next < 0 ? list.length : next) - 1;
}

/// The vehicles a journey's rides are planned on.
Set<int> riddenBy(Journey? journey) => {
  for (final leg in journey?.legs ?? const <Leg>[]) ?leg.veh,
};

/// What a followed plan's times are worked out from, all of it already on the
/// device
class LivePlan {
  const LivePlan({
    required this.now,
    required this.stage,
    required this.left,
    required this.arrivals,
  });

  /// Unix seconds
  final int now;

  /// Where the follower is, or null while that is not known
  final Stage? stage;

  /// Metres left on the leg under way
  final double left;

  /// Predicted arrivals by catalog stop index, as the socket sends them
  final Map<int, List<Arrival>> arrivals;
}

/// The service's walking pace on the level, m/s: `SPEED` in `walk.py`
const _flatMps = 1.25;

/// [rows] of the followed journey with every time still to come taken from
/// live predictions and how far along the device is; the legs done keep the
/// times they were planned with. Nothing here asks the service.
List<PlanRow> liveRows(Journey j, LivePlan plan) =>
    rowsOf(liveLegs(j, plan), j.legs);

/// [j] with its times made live as [liveRows] makes its rows'; its dep and
/// arr are the first and last legs' then. The map's pills and the follow
/// steps read this one journey, so they cannot disagree on when a ride
/// leaves or gets in.
Journey liveJourney(Journey j, LivePlan plan) {
  final legs = liveLegs(j, plan);
  if (identical(legs, j.legs) || legs.isEmpty) return j;
  return Journey(
    dep: legs.first.dep,
    arr: legs.last.arr,
    rides: j.rides,
    live: j.live,
    confidence: j.confidence,
    legs: legs,
    backup: j.backup,
    aboard: j.aboard,
    hurry: j.hurry,
  );
}

/// The followed journey's legs with their times still to come made live, as
/// [liveRows] describes.
List<Leg> liveLegs(Journey j, LivePlan plan) {
  final stage = plan.stage;
  if (stage == null || stage.kind == StageKind.arrived) return j.legs;
  List<Arrival> at(int stop) => plan.arrivals[stop] ?? const <Arrival>[];
  final out = <Leg>[];
  // When the leg before the one being built gets in
  var inAt = plan.now;
  for (var i = 0; i < j.legs.length; i++) {
    final leg = j.legs[i];
    if (i < stage.leg) {
      // A leg done keeps its planned times, unless they are still to come: a
      // journey planned for later and followed now did it just now
      final late = math.max(0, leg.arr - plan.now);
      out.add(
        late == 0 ? leg : leg.copyWith(dep: leg.dep - late, arr: plan.now),
      );
      inAt = leg.arr - late;
      continue;
    }
    if (leg.kind == 'walk') {
      final arr = i == stage.leg
          ? plan.now + walkRest(leg, plan.left).round()
          : inAt + _planned(leg);
      // The walk under way starts a planned walk before it gets in, counted
      // back from the rest: keeping the planned departure would run the step
      // backwards when a journey planned for later is followed now
      out.add(
        i == stage.leg
            ? leg.copyWith(dep: arr - _planned(leg), arr: arr)
            : leg.copyWith(dep: inAt, arr: arr),
      );
      inAt = arr;
      continue;
    }
    if (i == stage.leg) {
      // Waiting at the stop: the ride is picked from the predictions where the
      // device is now, not from where the walk was to get in
      if (stage.kind == StageKind.wait) {
        final waiting = leavingAt(at(leg.a), leg.route, leg.veh, plan.now);
        final dep = waiting == null ? leg.dep : math.max(waiting.t, plan.now);
        final arr = waiting == null
            ? leg.arr
            : (arrivalOf(at(leg.b), waiting.veh, dep)?.t ??
                  dep + _planned(leg));
        out.add(leg.copyWith(dep: dep, arr: arr));
        inAt = arr;
        continue;
      }
      // A ride under way keeps when it was boarded; only its arrival moves
      final veh = stage.kind == StageKind.ride ? stage.veh : null;
      final arr = veh == null
          ? leg.arr
          : (arrivalOf(at(leg.b), veh, leg.dep)?.t ?? leg.arr);
      out.add(leg.copyWith(arr: arr));
      inAt = arr;
      continue;
    }
    final leaving = leavingAt(at(leg.a), leg.route, leg.veh, inAt);
    final dep = leaving == null
        ? math.max(leg.dep, inAt)
        : math.max(leaving.t, inAt);
    final arr = leaving == null
        ? dep + _planned(leg)
        : (arrivalOf(at(leg.b), leaving.veh, dep)?.t ?? dep + _planned(leg));
    out.add(leg.copyWith(dep: dep, arr: arr));
    inAt = arr;
  }
  return out;
}

/// How much later than planned the next ride to board may leave before the
/// follow card says so: chosen, not derived - a minute is the planner's own
/// rounding
const laterS = 120;

/// When the next ride still to board leaves by the live times, once that is
/// [laterS] or more after the plan's time; else null, and on a ride or
/// arrived
int? laterThanPlanned(Journey j, LivePlan plan) {
  final stage = plan.stage;
  if (stage == null ||
      (stage.kind != StageKind.walk && stage.kind != StageKind.wait)) {
    return null;
  }
  final i = j.legs.indexed
      .where((e) => e.$1 >= stage.leg && e.$2.kind == 'ride')
      .firstOrNull
      ?.$1;
  if (i == null) return null;
  final dep = liveLegs(j, plan)[i].dep;
  return dep - j.legs[i].dep >= laterS ? dep : null;
}

/// Seconds the rest of [leg] takes at the pace it was planned at. The service
/// times a walk over the footpaths, slopes and all, so its own seconds are kept
/// and shared out by distance rather than assumed flat.
double walkRest(Leg leg, double left) {
  final planned = _planned(leg).toDouble();
  final length = along(leg.pts);
  // Without a line to share the planned seconds along, the service's own pace
  // is all there is to go by; a service that sends no line cannot be followed
  if (length <= 0) return left / _flatMps;
  return planned * math.min(1, math.max(0, left / length));
}

int _planned(Leg leg) => math.max(0, leg.arr - leg.dep);

/// The row of [veh] at or after [from]: the trip it is on then, not an
/// earlier one it already ran
Arrival? arrivalOf(List<Arrival> list, int veh, int from) =>
    list.where((a) => a.veh == veh && a.t >= from).firstOrNull;

/// The arrival of [route] to leave at or after [from], preferring the planned
/// vehicle [veh] whenever it is still catchable. A row that ends its trip here
/// is passed over: at a terminus a vehicle is listed once getting in and again
/// leaving, and only the second carries the rider
Arrival? leavingAt(List<Arrival> list, int? route, int? veh, int from) {
  if (route == null) return null;
  final ofRoute = list.where((a) => a.route == route && !a.ends).toList()
    ..sort((a, b) => a.t.compareTo(b.t));
  if (veh != null) {
    // The current trip only: a `planned` row is the vehicle's next lap at its
    // terminus, and another bus of the route may leave sooner
    for (final a in ofRoute) {
      if (a.veh == veh && !a.planned && a.t >= from - graceS) return a;
    }
  }
  for (final a in ofRoute) {
    if (a.t >= from) return a;
  }
  return null;
}

/// How much sooner a plan that still works must arrive to be followed instead:
/// chosen, not derived - enough to matter, not so little that a jumping
/// prediction moves the rider
const betterS = 120;

/// [options] with the one to follow in place of a plan arriving at
/// [currentArr]: the best the planner offers when the plan is [broken], else
/// one reaching the door at least [betterS] sooner. Null when the plan still
/// is the best.
Journey? betterPlan(int currentArr, List<Journey> options, bool broken) {
  final first = options.firstOrNull;
  if (first == null) return null;
  if (broken) return first;
  return first.arr <= currentArr - betterS ? first : null;
}

/// Whether [a] and [b] ride the same: the same routes, boarded at the same
/// stops, whatever their times
bool sameRides(Journey a, Journey b) {
  final ra = a.legs.where((l) => l.kind == 'ride').toList();
  final rb = b.legs.where((l) => l.kind == 'ride').toList();
  if (ra.length != rb.length) return false;
  for (var i = 0; i < ra.length; i++) {
    if (ra[i].route != rb[i].route || ra[i].a != rb[i].a) return false;
  }
  return true;
}

/// Whether [b] is the plan [a] already is, so following it would change
/// nothing
bool samePlan(Journey a, Journey b) {
  if (a.dep != b.dep || a.arr != b.arr || a.legs.length != b.legs.length) {
    return false;
  }
  for (var i = 0; i < a.legs.length; i++) {
    final l = a.legs[i];
    final o = b.legs[i];
    if (l.kind != o.kind ||
        l.a != o.a ||
        l.b != o.b ||
        l.route != o.route ||
        l.dep != o.dep ||
        l.arr != o.arr) {
      return false;
    }
  }
  return true;
}

/// The journey as it is under way, for the map: the legs already done left
/// off, and a walk under way, unless strayed from, drawn from [here] at [now]
/// (Unix seconds). Arrived, it is left whole.
Journey underWay(Journey j, Progress progress, LatLng here, int now) {
  final stage = progress.stage;
  if (stage.kind == StageKind.arrived) return j;
  final legs = j.legs.sublist(stage.leg);
  if (stage.kind == StageKind.walk && !progress.astray) {
    legs[0] = _walkingFrom(legs[0], progress.left, here, now);
  }
  return Journey(
    dep: j.dep,
    arr: j.arr,
    rides: j.rides,
    live: j.live,
    confidence: j.confidence,
    legs: legs,
    backup: j.backup,
    aboard: j.aboard,
    hurry: j.hurry,
  );
}

/// A walk drawn from [here] along the last [left] metres of its line, setting
/// off at [now].
Leg _walkingFrom(Leg leg, double left, LatLng here, int now) {
  const distance = Distance();
  final rest = <LatLng>[];
  var gone = 0.0;
  for (var i = leg.pts.length - 1; i > 0; i--) {
    rest.insert(0, leg.pts[i]);
    gone += distance(leg.pts[i], leg.pts[i - 1]);
    if (gone >= left) break;
  }
  return Leg(
    kind: leg.kind,
    dep: now < leg.arr ? now : leg.arr,
    arr: leg.arr,
    a: leg.a,
    b: leg.b,
    route: leg.route,
    veh: leg.veh,
    live: leg.live,
    confidence: leg.confidence,
    pts: [here, ...rest],
    stops: leg.stops,
    backups: leg.backups,
  );
}
