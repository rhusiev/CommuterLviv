import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/replan.dart';

void main() {
  ReplanInput base() => const ReplanInput(nowS: 1000);

  test('a tap searches now, past every throttle', () {
    final got = ReplanDecider.decide(
      base().copyWith(userTap: true, lastSearchS: 999),
    );

    expect(got.action, ReplanAction.searchNow);
  });

  test('offline holds, unless broken with a fallback stored', () {
    expect(
      ReplanDecider.decide(base().copyWith(offline: true)).action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(
        base().copyWith(offline: true, broken: true, hasFallback: true),
      ).action,
      ReplanAction.showFallback,
    );
    expect(
      ReplanDecider.decide(base().copyWith(offline: true, broken: true)).action,
      ReplanAction.none,
    );
  });

  test('a broken plan searches, throttled to twenty seconds', () {
    expect(
      ReplanDecider.decide(base().copyWith(broken: true, lastSearchS: 900))
          .action,
      ReplanAction.searchNow,
    );
    expect(
      ReplanDecider.decide(base().copyWith(broken: true, lastSearchS: 990))
          .action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(base().copyWith(broken: true, searchInFlight: true))
          .action,
      ReplanAction.none,
    );
  });

  test('a connection at risk is checked quietly, a missed one shown', () {
    expect(
      ReplanDecider.decide(
        base().copyWith(slackS: 30, slackHits: 2, lastSearchS: 900),
      ).action,
      ReplanAction.silentCheck,
    );
    expect(
      ReplanDecider.decide(base().copyWith(slackS: -10, slackHits: 2)).action,
      ReplanAction.showFallback,
    );
    expect(
      ReplanDecider.decide(base().copyWith(slackS: 30, slackHits: 1)).action,
      ReplanAction.none,
    );
  });

  test('a moved delay is checked quietly, throttled to a minute', () {
    expect(
      ReplanDecider.decide(base().copyWith(delayShiftMin: 5, lastSearchS: 900))
          .action,
      ReplanAction.silentCheck,
    );
    expect(
      ReplanDecider.decide(base().copyWith(delayShiftMin: 5, lastSearchS: 990))
          .action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(base().copyWith(delayShiftMin: 2)).action,
      ReplanAction.none,
    );
  });

  test('off the walk searches past distance, count and time together', () {
    ReplanInput walk() => base().copyWith(
      onWalk: true,
      offM: 60,
      accuracyM: 10,
      fixesOver: 3,
      overS: 15,
      lastSearchS: 900,
    );

    expect(ReplanDecider.decide(walk()).action, ReplanAction.searchNow);
    expect(
      ReplanDecider.decide(walk().copyWith(offM: 30)).action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(walk().copyWith(accuracyM: 40)).action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(walk().copyWith(fixesOver: 2)).action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(walk().copyWith(overS: 10)).action,
      ReplanAction.none,
    );
  });

  test('off the ride needs a known vehicle and thirty seconds', () {
    ReplanInput ride() =>
        base().copyWith(onRide: true, offM: 200, overS: 30, lastSearchS: 900);

    expect(ReplanDecider.decide(ride()).action, ReplanAction.searchNow);
    expect(
      ReplanDecider.decide(ride().copyWith(unknownVeh: true)).action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(ride().copyWith(overS: 10)).action,
      ReplanAction.none,
    );
  });

  test('past the stop searches at once', () {
    expect(
      ReplanDecider.decide(base().copyWith(passedStop: true, lastSearchS: 900))
          .action,
      ReplanAction.searchNow,
    );
  });

  test('waiting and riding are checked quietly on their periods', () {
    expect(
      ReplanDecider.decide(base().copyWith(waiting: true, lastPeriodicS: 800))
          .action,
      ReplanAction.silentCheck,
    );
    expect(
      ReplanDecider.decide(base().copyWith(waiting: true, lastPeriodicS: 900))
          .action,
      ReplanAction.none,
    );
    expect(
      ReplanDecider.decide(
        base().copyWith(ridingTransfer: true, lastPeriodicS: 600),
      ).action,
      ReplanAction.silentCheck,
    );
    expect(
      ReplanDecider.decide(
        base().copyWith(ridingTransfer: true, finalLeg: true, lastPeriodicS: 0),
      ).action,
      ReplanAction.none,
    );
  });

  test('a fresh reconnect checks once when the last check is stale', () {
    expect(
      ReplanDecider.decide(base().copyWith(reconnectedAgoS: 5, lastCheckS: 900))
          .action,
      ReplanAction.silentCheck,
    );
    expect(
      ReplanDecider.decide(base().copyWith(reconnectedAgoS: 5, lastCheckS: 990))
          .action,
      ReplanAction.none,
    );
  });

  test('a fix gap holds the estimate and never reroutes', () {
    expect(
      ReplanDecider.decide(base().copyWith(gpsGapS: 60)).action,
      ReplanAction.none,
    );
  });

  test('adopting mirrors a broken plan or a saving that matters', () {
    expect(
      ReplanDecider.adopt(
        broken: true,
        bestArr: 100,
        currentArr: 200,
        same: false,
      ).adopt,
      isTrue,
    );
    expect(
      ReplanDecider.adopt(
        broken: false,
        bestArr: 80,
        currentArr: 200,
        same: false,
      ).adopt,
      isTrue,
    );
    expect(
      ReplanDecider.adopt(
        broken: false,
        bestArr: 81,
        currentArr: 200,
        same: false,
      ).adopt,
      isFalse,
    );
    expect(
      ReplanDecider.adopt(
        broken: true,
        bestArr: 100,
        currentArr: 200,
        same: true,
      ).adopt,
      isFalse,
    );
    expect(
      ReplanDecider.adopt(
        broken: true,
        bestArr: null,
        currentArr: 200,
        same: false,
      ).adopt,
      isFalse,
    );
  });

  test('a stored fallback becomes the journey when nothing is asked', () {
    const journey = Journey(
      dep: 0,
      arr: 100,
      rides: 1,
      live: true,
      confidence: Confidence.live,
      legs: [
        Leg(kind: 'walk', dep: 0, arr: 10, a: -1, b: 0),
        Leg(
          kind: 'ride',
          dep: 10,
          arr: 80,
          a: 0,
          b: 1,
          route: 3,
          veh: 7,
          live: true,
          backups: [
            Backup(
              rides: [
                Leg(kind: 'ride', dep: 20, arr: 70, a: 0, b: 1, route: 5),
              ],
              arr: 90,
              walk: 60,
            ),
          ],
        ),
        Leg(kind: 'walk', dep: 80, arr: 100, a: 1, b: -1),
      ],
    );

    final next = offlineFallback(journey, 0, now: 0)!;

    expect(next.live, isFalse);
    expect(next.confidence, Confidence.schedule);
    expect(next.dep, 0);
    expect(next.arr, 90);
    expect(next.rides, 1);
    expect([for (final l in next.legs) l.kind], ['walk', 'ride', 'walk']);
    expect(next.legs[1].route, 5);
    expect(next.legs[1].live, isFalse);
    expect(next.legs.last.b, -1);
  });

  test('no stored way means no offline journey', () {
    const journey = Journey(
      dep: 0,
      arr: 100,
      rides: 1,
      live: false,
      confidence: Confidence.schedule,
      legs: [
        Leg(kind: 'walk', dep: 0, arr: 10, a: -1, b: 0),
        Leg(kind: 'ride', dep: 10, arr: 80, a: 0, b: 1, route: 3),
      ],
    );

    expect(offlineFallback(journey, 0, now: 100), isNull);
    expect(offlineFallback(journey, 1, now: 100), isNull);
  });

  test('a fallback whose first ride has left is no fallback', () {
    const now = 1000;
    final later = Leg(
      kind: 'ride',
      dep: now - 60,
      arr: now + 600,
      a: 0,
      b: 1,
      route: 1,
      confidence: Confidence.schedule,
    );
    final ride = Leg(
      kind: 'ride',
      dep: now - 60,
      arr: now + 600,
      a: 0,
      b: 1,
      route: 1,
      confidence: Confidence.schedule,
      backups: [
        Backup(rides: [later], arr: now + 720, walk: 0, planned: const [false]),
      ],
    );
    final walk = const Leg(kind: 'walk', dep: now, arr: now + 120, a: -1, b: 0);
    final journey = Journey(
      dep: now,
      arr: now + 720,
      rides: 1,
      live: false,
      confidence: Confidence.schedule,
      legs: [walk, ride],
    );

    expect(offlineFallback(journey, 0, now: now), isNull);
  });
}
