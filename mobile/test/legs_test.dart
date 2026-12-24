import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:commuterlviv/src/eta.dart';
import 'package:commuterlviv/src/follow.dart';
import 'package:commuterlviv/src/legs.dart';
import 'package:commuterlviv/src/models.dart';

const t0 = 1790000000;
const minS = 60;

Leg walk(int dep, int arr, int a, int b) =>
    Leg(kind: 'walk', dep: dep, arr: arr, a: a, b: b);

Leg ride(int dep, int arr, int a, int b, [int route = 7]) =>
    Leg(kind: 'ride', dep: dep, arr: arr, a: a, b: b, route: route);

/// Door to stop 1, route 7 to stop 2, change on foot to stop 3, route 9 to
/// stop 4, walk to the door - [waits] seconds at stop 1 and [change] at 3
Journey journey(int waits, int change, {bool aboard = false}) {
  final r1 = t0 + 5 * minS + waits;
  final w2 = r1 + 10 * minS;
  final r2 = w2 + 2 * minS + change;
  final legs = [
    walk(t0, t0 + 5 * minS, -1, 1),
    ride(r1, w2, 1, 2),
    walk(w2, w2 + 2 * minS, 2, 3),
    ride(r2, r2 + 10 * minS, 3, 4, 9),
    walk(r2 + 10 * minS, r2 + 15 * minS, 4, -1),
  ];
  return Journey(
    dep: t0,
    arr: r2 + 15 * minS,
    rides: 2,
    live: true,
    confidence: Confidence.live,
    legs: aboard ? legs.sublist(1) : legs,
    aboard: aboard,
  );
}

void main() {
  test('lists each leg with a wait before a ride a minute or more later', () {
    final j = journey(3 * minS, waitMinS);

    final got = rows(j);

    expect(
      [for (final r in got) (r.kind, r.leg)],
      [
        (PlanRowKind.walk, 0),
        (PlanRowKind.wait, 1),
        (PlanRowKind.ride, 1),
        (PlanRowKind.walk, 2),
        (PlanRowKind.wait, 3),
        (PlanRowKind.ride, 3),
        (PlanRowKind.walk, 4),
      ],
    );
    expect(
      (got[1].dep, got[1].arr, got[1].a),
      (j.legs[0].arr, j.legs[1].dep, 1),
    );
    expect((got[5].route, got[5].a, got[5].b), (9, 3, 4));
  });

  test('a gap under a minute gets no wait', () {
    final got = rows(journey(waitMinS - 1, 0));
    expect(got.any((r) => r.kind == PlanRowKind.wait), isFalse);
  });

  test('only the walk between two rides is a change', () {
    final got = rows(journey(0, 0)).where((r) => r.kind == PlanRowKind.walk);
    expect(
      [for (final r in got) (r.b, r.change)],
      [(1, false), (3, true), (-1, false)],
    );
  });

  test('a journey begun on board has no wait before its first ride', () {
    final got = rows(journey(0, 0, aboard: true));
    expect((got[0].kind, got[0].leg), (PlanRowKind.ride, 0));
  });

  group('empty walks', () {
    /// [journey] with no walk from the door to stop 1 nor from stop 4 to the
    /// door: both ends are stops
    Journey stopToStop() {
      final j = journey(3 * minS, 0);
      final legs = [
        for (final (i, l) in j.legs.indexed)
          i == 0
              ? walk(l.dep, l.dep, l.a, l.b)
              : i == 4
              ? walk(l.dep, l.dep, l.a, l.b)
              : l,
      ];
      return Journey(
        dep: j.dep,
        arr: legs[4].arr,
        rides: j.rides,
        live: j.live,
        confidence: j.confidence,
        legs: legs,
      );
    }

    test('a walk the plan gives no time is not listed', () {
      final got = rows(stopToStop());

      expect(
        [for (final r in got) (r.kind, r.leg)],
        [
          (PlanRowKind.wait, 1),
          (PlanRowKind.ride, 1),
          (PlanRowKind.walk, 2),
          (PlanRowKind.ride, 3),
        ],
      );
    });

    test('a planned walk is listed while live times end it now', () {
      final j = journey(0, 0);

      final got = liveRows(
        j,
        LivePlan(
          now: j.legs[0].arr,
          stage: const Stage(StageKind.walk, 0),
          left: 0,
          arrivals: const {},
        ),
      );

      expect((got[0].kind, got[0].leg), (PlanRowKind.walk, 0));
    });

    test('on an empty walk the next step is the one under way', () {
      final list = rows(stopToStop());

      final row = list[current(list, const Stage(StageKind.walk, 0))];
      expect((row.kind, row.leg), (PlanRowKind.wait, 1));
      expect(current(list, const Stage(StageKind.walk, 4)), list.length);
    });
  });

  group('current', () {
    final list = rows(journey(3 * minS, 0));

    test('waiting is on the wait, riding on the ride', () {
      expect(
        list[current(list, const Stage(StageKind.wait, 1))].kind,
        PlanRowKind.wait,
      );
      expect(
        list[current(list, const Stage(StageKind.ride, 1))].kind,
        PlanRowKind.ride,
      );
    });

    test('waiting for a ride with no wait listed is on the ride', () {
      final row = list[current(list, const Stage(StageKind.wait, 3))];
      expect((row.kind, row.leg), (PlanRowKind.ride, 3));
    });

    test('arrived is on no row', () {
      expect(current(list, const Stage(StageKind.arrived)), -1);
    });
  });

  test('the vehicles ridden are those the rides are planned on', () {
    final j = journey(0, 0);
    final legs = [...j.legs];
    final r = legs[1];
    legs[1] = Leg(
      kind: r.kind,
      dep: r.dep,
      arr: r.arr,
      a: r.a,
      b: r.b,
      route: r.route,
      veh: 412,
    );
    final planned = Journey(
      dep: j.dep,
      arr: j.arr,
      rides: j.rides,
      live: j.live,
      confidence: j.confidence,
      legs: legs,
    );

    expect(riddenBy(planned), {412});
    expect(riddenBy(null), isEmpty);
  });

  group('underWay', () {
    // A walk north along a meridian, a point every ~111 m
    const step = 0.001;
    final pts = [for (var i = 0; i < 5; i++) LatLng(49.8 + i * step, 24.0)];
    Journey walking() {
      final j = journey(0, 0);
      final w = j.legs[0];
      return Journey(
        dep: j.dep,
        arr: j.arr,
        rides: j.rides,
        live: j.live,
        confidence: j.confidence,
        legs: [
          Leg(kind: w.kind, dep: w.dep, arr: w.arr, a: w.a, b: w.b, pts: pts),
          ...j.legs.skip(1),
        ],
      );
    }

    Progress at(Stage stage, double left, {bool astray = false}) => Progress(
      stage: stage,
      left: left,
      astray: astray,
      passed: false,
      soon: false,
    );
    const here = LatLng(49.8015, 24.0002);
    const now = t0 + minS;

    test('draws the walk under way from where I am, along what is left', () {
      final j = underWay(
        walking(),
        at(const Stage(StageKind.walk, 0), 250),
        here,
        now,
      );

      expect(j.legs[0].pts, [here, ...pts.skip(2)]);
      expect(j.legs[0].dep, now);
    });

    test('leaves a walk strayed from as planned', () {
      final plan = walking();

      final j = underWay(
        plan,
        at(const Stage(StageKind.walk, 0), 250, astray: true),
        here,
        now,
      );

      expect(j.legs, plan.legs);
    });

    test('leaves the legs already done off, once waiting or aboard', () {
      final plan = walking();

      for (final stage in const [
        Stage(StageKind.wait, 1),
        Stage(StageKind.ride, 1, 7),
      ]) {
        expect(underWay(plan, at(stage, 0), here, now).legs, plan.legs.skip(1));
      }
    });

    test('leaves an arrived journey whole', () {
      final plan = walking();

      expect(
        underWay(plan, at(const Stage(StageKind.arrived), 0), here, now),
        same(plan),
      );
    });
  });

  group('liveRows', () {
    /// A walk north along a meridian, a point every ~111 m
    const step = 0.001;
    Journey walking() {
      final j = journey(3 * minS, 0);
      return Journey(
        dep: j.dep,
        arr: j.arr,
        rides: j.rides,
        live: j.live,
        confidence: j.confidence,
        legs: [
          Leg(
            kind: 'walk',
            dep: j.legs[0].dep,
            arr: j.legs[0].arr,
            a: j.legs[0].a,
            b: j.legs[0].b,
            pts: [for (var i = 0; i < 5; i++) LatLng(49.8 + i * step, 24.0)],
          ),
          ...j.legs.skip(1),
        ],
      );
    }

    Arrival arrival(int route, int veh, int t) =>
        Arrival(route: route, veh: veh, t: t);

    test('the walk under way ends when the metres left take it', () {
      final j = walking();
      final at = t0 + 4 * minS;
      final got = liveRows(
        j,
        LivePlan(
          now: at,
          stage: const Stage(StageKind.walk, 0),
          left: 222,
          arrivals: const {},
        ),
      );

      // Half the ~445 m line left at the pace it was planned at: half of 5 min
      expect(got[0].kind, PlanRowKind.walk);
      expect(got[0].arr, closeTo(at + 150, 1));
    });

    test("a ride's arrival and the walk after it follow its prediction", () {
      final got = liveRows(
        journey(3 * minS, 0),
        LivePlan(
          now: t0 + 6 * minS,
          stage: const Stage(StageKind.ride, 1, 42),
          left: 0,
          arrivals: {
            1: [arrival(7, 42, t0 + 5 * minS)],
            2: [arrival(7, 42, t0 + 20 * minS)],
          },
        ),
      );

      expect(
        got.firstWhere((r) => r.kind == PlanRowKind.ride && r.leg == 1).arr,
        t0 + 20 * minS,
      );
      final after = got.firstWhere(
        (r) => r.kind == PlanRowKind.walk && r.leg == 2,
      );
      expect((after.dep, after.arr), (t0 + 20 * minS, t0 + 22 * minS));
      expect(got.last.arr, t0 + 37 * minS);
    });

    test("the live journey carries the same times its rows do", () {
      final j = journey(3 * minS, 0);
      final plan = LivePlan(
        now: t0 + 6 * minS,
        stage: const Stage(StageKind.ride, 1, 42),
        left: 0,
        arrivals: {
          1: [arrival(7, 42, t0 + 5 * minS)],
          2: [arrival(7, 42, t0 + 20 * minS)],
        },
      );
      final got = liveJourney(j, plan);
      final rows = liveRows(j, plan);

      // The ride under way keeps its boarding; its getting in and all after
      // it follow the prediction, exactly as the steps list them
      expect(
        (got.legs[1].dep, got.legs[1].arr),
        (j.legs[1].dep, t0 + 20 * minS),
      );
      expect(
        got.legs[1].arr,
        rows.firstWhere((r) => r.kind == PlanRowKind.ride && r.leg == 1).arr,
      );
      expect(
        (got.legs[2].dep, got.legs[2].arr),
        (t0 + 20 * minS, t0 + 22 * minS),
      );
      expect((got.dep, got.arr), (j.legs.first.dep, rows.last.arr));
      // Nothing under way, nothing made live
      expect(
        liveJourney(
          j,
          const LivePlan(now: t0, stage: null, left: 0, arrivals: {}),
        ),
        same(j),
      );
    });

    test('a ride waited for takes its times from the prediction', () {
      final got = liveRows(
        journey(3 * minS, 0),
        LivePlan(
          now: t0 + 9 * minS,
          stage: const Stage(StageKind.wait, 1),
          left: 0,
          arrivals: {
            1: [arrival(7, 42, t0 + 12 * minS)],
            2: [arrival(7, 42, t0 + 22 * minS)],
          },
        ),
      );

      final wait = got.firstWhere(
        (r) => r.kind == PlanRowKind.wait && r.leg == 1,
      );
      expect((wait.dep, wait.arr), (t0 + 5 * minS, t0 + 12 * minS));
      final rideRow = got.firstWhere(
        (r) => r.kind == PlanRowKind.ride && r.leg == 1,
      );
      expect((rideRow.dep, rideRow.arr), (t0 + 12 * minS, t0 + 22 * minS));
      expect(got.last.arr, t0 + 39 * minS);
    });

    test('a journey planned for later and followed now did its walk now', () {
      const tomorrow = 24 * 60 * minS;
      final j = journey(3 * minS, 0);
      final later = Journey(
        dep: j.dep + tomorrow,
        arr: j.arr + tomorrow,
        rides: j.rides,
        live: true,
        confidence: Confidence.live,
        legs: [
          for (final l in j.legs)
            l.copyWith(dep: l.dep + tomorrow, arr: l.arr + tomorrow),
        ],
      );
      final now = t0 + 2 * minS;
      final got = liveRows(
        later,
        LivePlan(
          now: now,
          stage: const Stage(StageKind.wait, 1),
          left: 0,
          arrivals: const {},
        ),
      );

      expect((got.first.dep, got.first.arr), (now - 5 * minS, now));
    });

    test('a ride waited for at a terminus leaves when the bus leaves', () {
      // Stop 1 ends the bus's last trip and starts its next: it is listed
      // getting in at 11 (the row that ends the trip) and leaving at 14
      final got = liveRows(
        journey(3 * minS, 0),
        LivePlan(
          now: t0 + 9 * minS,
          stage: const Stage(StageKind.wait, 1),
          left: 0,
          arrivals: {
            1: [
              Arrival(route: 7, veh: 42, t: t0 + 11 * minS, ends: true),
              arrival(7, 42, t0 + 14 * minS),
            ],
            2: [arrival(7, 42, t0 + 22 * minS)],
          },
        ),
      );

      final rideRow = got.firstWhere(
        (r) => r.kind == PlanRowKind.ride && r.leg == 1,
      );
      expect((rideRow.dep, rideRow.arr), (t0 + 14 * minS, t0 + 22 * minS));
    });

    test('a waited ride takes the bus that leaves first, not its next lap', () {
      final j = journey(3 * minS, 0);
      j.legs[1] = Leg(
        kind: 'ride',
        dep: j.legs[1].dep,
        arr: j.legs[1].arr,
        a: 1,
        b: 2,
        route: 7,
        veh: 42,
      );
      final got = liveRows(
        j,
        LivePlan(
          now: t0 + 10 * minS,
          stage: const Stage(StageKind.wait, 1),
          left: 0,
          arrivals: {
            1: [
              Arrival(route: 7, veh: 42, t: t0 + 15 * minS, planned: true),
              arrival(7, 8, t0 + 12 * minS),
            ],
            2: [arrival(7, 42, t0 + 14 * minS), arrival(7, 8, t0 + 22 * minS)],
          },
        ),
      );

      final rideRow = got.firstWhere(
        (r) => r.kind == PlanRowKind.ride && r.leg == 1,
      );
      expect((rideRow.dep, rideRow.arr), (t0 + 12 * minS, t0 + 22 * minS));
    });

    test("the alight arrival is the trip boarded, not an earlier row", () {
      final j = journey(0, 0);
      j.legs[1] = Leg(
        kind: 'ride',
        dep: j.legs[1].dep,
        arr: j.legs[1].arr,
        a: 1,
        b: 2,
        route: 7,
        veh: 42,
      );
      final got = liveRows(
        j,
        LivePlan(
          now: t0 + 4 * minS,
          stage: const Stage(StageKind.walk, 0),
          left: 0,
          arrivals: {
            1: [arrival(7, 42, t0 + 5 * minS)],
            2: [
              arrival(7, 42, t0 + 270),
              arrival(7, 42, t0 + 20 * minS),
              arrival(7, 8, t0 + 14 * minS),
            ],
          },
        ),
      );

      final rideRow = got.firstWhere(
        (r) => r.kind == PlanRowKind.ride && r.leg == 1,
      );
      expect((rideRow.dep, rideRow.arr), (t0 + 5 * minS, t0 + 20 * minS));
    });

    test(
      "a vehicle five seconds before the walk ends is shown at the walk's end",
      () {
        final j = journey(0, 0);
        j.legs[1] = Leg(
          kind: 'ride',
          dep: j.legs[1].dep,
          arr: j.legs[1].arr,
          a: 1,
          b: 2,
          route: 7,
          veh: 42,
        );
        final got = liveRows(
          j,
          LivePlan(
            now: t0 + 4 * minS,
            stage: const Stage(StageKind.walk, 0),
            left: 0,
            arrivals: {
              1: [arrival(7, 42, t0 + 4 * minS - 5)],
              2: [arrival(7, 42, t0 + 14 * minS)],
            },
          ),
        );

        final rideRow = got.firstWhere(
          (r) => r.kind == PlanRowKind.ride && r.leg == 1,
        );
        expect((rideRow.dep, rideRow.arr), (t0 + 4 * minS, t0 + 14 * minS));
      },
    );

    test("a planned vehicle that is gone is replaced by the route's next", () {
      final got = liveRows(
        journey(0, 0),
        LivePlan(
          now: t0 + 4 * minS,
          stage: const Stage(StageKind.walk, 0),
          left: 0,
          arrivals: {
            1: [arrival(7, 8, t0 + 8 * minS)],
            2: [arrival(7, 8, t0 + 18 * minS)],
          },
        ),
      );

      final rideRow = got.firstWhere(
        (r) => r.kind == PlanRowKind.ride && r.leg == 1,
      );
      expect((rideRow.dep, rideRow.arr), (t0 + 8 * minS, t0 + 18 * minS));
    });
  });

  group('betterPlan', () {
    Journey option(int arr) => Journey(
      dep: t0,
      arr: arr,
      rides: 2,
      live: true,
      confidence: Confidence.live,
      legs: journey(0, 0).legs,
    );

    test('keeps a plan that still works unless another is clearly sooner', () {
      expect(betterPlan(1000, [option(1000 - betterS + 1)], false), isNull);
      expect(
        betterPlan(1000, [option(1000 - betterS)], false)?.arr,
        1000 - betterS,
      );
    });

    test('takes the best there is when the plan is broken', () {
      expect(betterPlan(1000, [option(5000)], true)?.arr, 5000);
      expect(betterPlan(1000, const [], true), isNull);
    });
  });

  test('sameRides is the same routes boarded at the same stops', () {
    final j = journey(0, 0);
    final later = journey(300, 0);
    final other = journey(0, 0);
    other.legs[3] = ride(other.legs[3].dep, other.legs[3].arr, 3, 4, 8);

    expect(sameRides(j, later), isTrue);
    expect(sameRides(j, other), isFalse);
  });

  test('samePlan is the same legs with the same times', () {
    expect(samePlan(journey(0, 0), journey(0, 0)), isTrue);
    expect(samePlan(journey(0, 0), journey(1, 0)), isFalse);
  });

  group('partMinutes', () {
    test('the parts are read off the shown clock times', () {
      final j = Journey(
        dep: t0,
        arr: t0 + 36 + 816 + 396 + 36,
        rides: 1,
        live: true,
        confidence: Confidence.live,
        legs: [
          walk(t0, t0 + 36, -1, 1),
          ride(t0 + 36 + 816, t0 + 36 + 816 + 396, 1, 2),
          walk(t0 + 36 + 816 + 396, t0 + 36 + 816 + 396 + 36, 2, -1),
        ],
      );

      final parts = partMinutes(j);

      // 36 s walks inside one clock minute show 0, as their two clock times
      // do; rounded on their own the parts read 1 + 13 + 6 + 1, and the
      // ride's shown time was not the leave time plus the walk and the wait
      expect(
        [for (final p in parts) (p.kind, p.minutes)],
        [
          (PlanRowKind.walk, 0),
          (PlanRowKind.wait, 14),
          (PlanRowKind.ride, 7),
          (PlanRowKind.walk, 0),
        ],
      );
      expect(
        parts.fold<int>(0, (a, p) => a + p.minutes),
        shownSpanMinutes(j.dep, j.arr),
      );
      expect(
        j.dep ~/ 60 + parts[0].minutes + parts[1].minutes,
        j.legs[1].dep ~/ 60,
      );
    });

    test('a wait too short to list rides on its ride\'s minutes', () {
      final j = Journey(
        dep: t0,
        arr: t0 + 5 * minS + 30 + 10 * minS + 5 * minS,
        rides: 1,
        live: true,
        confidence: Confidence.live,
        legs: [
          walk(t0, t0 + 5 * minS, -1, 1),
          ride(t0 + 5 * minS + 30, t0 + 5 * minS + 30 + 10 * minS, 1, 2),
          walk(
            t0 + 5 * minS + 30 + 10 * minS,
            t0 + 5 * minS + 30 + 15 * minS,
            2,
            -1,
          ),
        ],
      );

      final parts = partMinutes(j);

      expect(
        [for (final p in parts) p.kind],
        [PlanRowKind.walk, PlanRowKind.ride, PlanRowKind.walk],
      );
      expect(parts.fold<int>(0, (a, p) => a + p.minutes), 20);
      // The hidden 30 s wait is in the ride's minutes, from the walk's shown end
      // to the ride's: the parts sum to the displayed span of 20, not 21
      expect(parts[1].minutes, 10);
    });
  });
}
