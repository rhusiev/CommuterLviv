import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/eta.dart' show stampTime;
import 'package:commuterlviv/src/follow.dart' show Stage, StageKind;
import 'package:commuterlviv/src/follow_card.dart';
import 'package:commuterlviv/src/hurry_pill.dart';
import 'package:commuterlviv/src/here.dart';
import 'package:commuterlviv/src/live.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/strings.dart';

import 'back.dart';

const lat0 = 49.84;
const lon0 = 24.03;
const fixEveryMs = 2000;
const rideM = 2000.0;
const mPerDegree = 6371000 * math.pi / 180;

LatLng at(double east, double north) => LatLng(
  lat0 + north / mPerDegree,
  lon0 + east / (mPerDegree * math.cos(lat0 * math.pi / 180)),
);

/// 200 m north to stop 0, a timetable ride 2 km east to stop 1, 200 m south
final journey = Journey(
  dep: 0,
  arr: 0,
  rides: 1,
  live: false,
  confidence: Confidence.live,
  legs: [
    Leg(kind: 'walk', dep: 0, arr: 0, a: -1, b: 0, pts: [at(0, 0), at(0, 200)]),
    Leg(
      kind: 'ride',
      dep: 0,
      arr: 0,
      a: 0,
      b: 1,
      route: 0,
      pts: [at(0, 200), at(rideM, 200)],
    ),
    Leg(
      kind: 'walk',
      dep: 0,
      arr: 0,
      a: 1,
      b: -1,
      pts: [at(rideM, 200), at(rideM, 0)],
    ),
  ],
);

/// Far enough ahead that walking to the stop at any pace catches the ride
const _aheadS = 3600;

/// Under the 160 s the walk to the stop takes, and more than the 120 s within
/// which `Watch` says a worse word at once
const _missedAheadS = 150;

/// The walk to the stop takes 80 s at twice the usual pace, so a ride leaving
/// in this long is caught only by hurrying - and said at once, being under 120 s.
/// With the 35 s to spare this far ahead, the 200 m need 9.6 km/h
const _hurryAheadS = 110;

/// A Pixel 6, in logical pixels
const _phone = Size(411, 914);

/// `Watch` holds a worse word back 10 s
const _heldS = 10;

/// [journey] with its ride leaving [_aheadS] from now, so it is caught
Journey caught() => leaving(_aheadS);

/// [journey] with its ride leaving [aheadS] from now
Journey leaving(int aheadS) {
  final dep = clock.now().millisecondsSinceEpoch ~/ 1000 + aheadS;
  return Journey(
    dep: journey.dep,
    arr: journey.arr,
    rides: journey.rides,
    live: journey.live,
    confidence: journey.confidence,
    legs: [
      for (final l in journey.legs)
        l.kind == 'ride'
            ? Leg(
                kind: l.kind,
                dep: dep,
                arr: dep,
                a: l.a,
                b: l.b,
                route: l.route,
                pts: l.pts,
              )
            : l,
    ],
  );
}

final catalog = Catalog(
  routes: const [
    TransitRoute(id: 'r7', short: '7', long: 'A to B', type: 'tram'),
  ],
  stops: [
    for (final (i, p) in [at(0, 200), at(rideM, 200)].indexed)
      Stop(
        id: 's$i',
        name: 'Stop $i',
        code: '$i',
        lat: p.latitude,
        lon: p.longitude,
        routes: const [0],
      ),
  ],
  index: const {'r7': 0},
  stopIndex: const {'s0': 0, 's1': 1},
);

/// A [Here] fed by hand, which keeps what was said on the notification
class FakeHere extends Here {
  FakeHere() : super(onFirstFix: (_) {});

  final notices = <String>[];
  final alerts = <String>[];
  var t = 0;

  void move(double east, double north) {
    t += fixEveryMs;
    fix = Fix(at(east, north), 10, t);
    state = Locating.on;
    notifyListeners();
  }

  @override
  Future<bool> away(
    bool on, {
    required String channel,
    required String alerts,
  }) async => true;

  @override
  Future<bool> notice(String title, String text, {bool alert = false}) async {
    notices.add(title);
    if (alert) alerts.add(title);
    return true;
  }
}

Future<FakeHere> pump(
  WidgetTester tester, {
  required bool away,
  Journey? following,
  double? hurrySpeed,
  void Function(Stage)? onSearch,
  void Function(Stage)? onRebuild,
  void Function(Live)? withLive,
  Stage? stage,
  VoidCallback? onEnd,
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final api = await Api.open();
  final live = Live(api, onRenewed: () {});
  withLive?.call(live);
  final here = FakeHere();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: FollowCard(
          catalog: catalog,
          journey: following ?? journey,
          live: live,
          here: here,
          walkSpeed: walkKmh.usual,
          hurrySpeed: hurrySpeed,
          away: away,
          onMoved: (_) {},
          onSearch: onSearch ?? (_) {},
          onRebuild: onRebuild ?? (_) {},
          onEnd: onEnd ?? () {},
          stage: stage,
        ),
      ),
    ),
  );
  return here;
}

/// Walks to the stop, waits, rides at 8 m/s to the end, and walks to the door
Future<void> travel(WidgetTester tester, FakeHere here) async {
  Future<void> to(double east, double north) async {
    here.move(east, north);
    await tester.pump();
  }

  for (var n = 0.0; n <= 200; n += 25) {
    await to(0, n);
  }
  for (var k = 0; k < 10; k++) {
    await to(0, 200);
  }
  for (var x = 0.0; x <= rideM; x += 16) {
    await to(x, 200);
  }
  for (var k = 0; k < 10; k++) {
    await to(rideM, 200);
  }
  for (var n = 200.0; n >= 0; n -= 25) {
    await to(rideM, n);
  }
  for (var k = 0; k < 5; k++) {
    await to(rideM, 0);
  }
}

void main() {
  testWidgets('away, the notification sounds once to get off and once on '
      'arrival', (tester) async {
    final here = await pump(tester, away: true, following: caught());
    await travel(tester, here);
    expect(here.alerts, [txt.offSoon('Stop 1'), txt.arrived]);
  });

  testWidgets('a ride that will be missed sounds once and offers another '
      'search', (tester) async {
    final searched = <Stage>[];
    final here = await pump(tester, away: true, onSearch: searched.add);
    for (var n = 0.0; n <= 100; n += 25) {
      here.move(0, n);
      await tester.pump();
    }

    expect(here.alerts, [txt.walkTo('Stop 0')]);
    expect(
      find.text('${txt.noLonger}: ${txt.missedRide('7', 'Stop 0')}'),
      findsOneWidget,
    );
    await tester.tap(find.text(txt.planAgain));
    expect(searched.single.kind, StageKind.walk);
  });

  testWidgets('off the walked line, other journeys can be shown', (
    tester,
  ) async {
    final rebuilt = <Stage>[];
    final here = await pump(tester, away: false, onRebuild: rebuilt.add);
    here.move(0, 40);
    await tester.pump();
    // Walked off to 150 m from the line, past the 100 m a fix's error explains
    here.move(60, 40);
    await tester.pump();
    here.move(120, 40);
    await tester.pump();
    here.move(150, 40);
    await tester.pump();

    expect(find.text(txt.offTheWay), findsOneWidget);
    await tester.tap(find.text(txt.showJourneys));
    expect(rebuilt.single.kind, StageKind.walk);
  });

  testWidgets('a ride caught only by hurrying says the pace it needs', (
    tester,
  ) async {
    final here = await pump(
      tester,
      away: false,
      hurrySpeed: 2 * walkKmh.usual,
      following: leaving(_hurryAheadS),
    );
    here.move(0, 0);
    await tester.pump();

    expect(find.textContaining(txt.hurryNow('7', '')), findsOneWidget);
    expect(find.widgetWithText(HurryPill, txt.kmh(10)), findsOneWidget);
  });

  testWidgets('the pace a ride needs says why when tapped', (tester) async {
    final here = await pump(
      tester,
      away: false,
      hurrySpeed: 2 * walkKmh.usual,
      following: leaving(_hurryAheadS),
    );
    here.move(0, 0);
    await tester.pump();

    await tester.tap(find.byType(HurryPill));
    await tester.pumpAndSettle();

    expect(find.text(txt.paceHint), findsOneWidget);
  });

  testWidgets('a word held back is said once its hold ends, with no fix to '
      'prompt it', (tester) async {
    final here = await pump(
      tester,
      away: false,
      following: leaving(_missedAheadS),
    );
    here.move(0, 0);
    await tester.pump();
    final missed = find.text(
      '${txt.noLonger}: ${txt.missedRide('7', 'Stop 0')}',
    );

    expect(missed, findsNothing);
    await tester.pump(const Duration(seconds: _heldS + 1));
    expect(missed, findsOneWidget);
  });

  testWidgets('away, a fix that changes nothing said is not sent on', (
    tester,
  ) async {
    final here = await pump(tester, away: true);
    for (var k = 0; k < 10; k++) {
      here.move(0, 0);
      await tester.pump();
    }
    expect(here.notices, hasLength(1));
  });

  testWidgets('on screen, nothing is said on a notification', (tester) async {
    final here = await pump(tester, away: false);
    await travel(tester, here);
    expect(here.notices, isEmpty);
  });

  testWidgets(
    'waiting says the bus that leaves first, not the planned next lap',
    (tester) async {
      final now = clock.now().millisecondsSinceEpoch ~/ 1000;
      // A copy: the fixture's own legs are shared with the tests below
      final j = Journey(
        dep: journey.dep,
        arr: journey.arr,
        rides: journey.rides,
        live: journey.live,
        confidence: journey.confidence,
        legs: [...journey.legs],
      );
      j.legs[1] = Leg(
        kind: 'ride',
        dep: now,
        arr: now + 900,
        a: 0,
        b: 1,
        route: 0,
        veh: 42,
      );
      final here = await pump(
        tester,
        away: false,
        following: j,
        withLive: (live) => live.arrivals[0] = [
          Arrival(route: 0, veh: 42, t: now + 900, planned: true),
          Arrival(route: 0, veh: 8, t: now + 700),
        ],
        stage: const Stage(StageKind.wait, 1),
      );
      here.move(0, 200);
      await tester.pump();

      // The time by a clock mark, as the plan's wait is, without "Due:"
      final due = find.text(txt.minutes(12));
      expect(due, findsOneWidget);
      expect(find.textContaining(txt.dueIn('')), findsNothing);
      expect(
        find.descendant(
          of: find.ancestor(of: due, matching: find.byType(Row)).first,
          matching: find.byIcon(Icons.schedule),
        ),
        findsOneWidget,
      );
    },
  );

  for (final (lateS, said) in [(120, true), (119, false)]) {
    testWidgets('a ride $lateS s later than planned is '
        '${said ? '' : 'not '}said to be later', (tester) async {
      useLang(Lang.en);
      addTearDown(() => useLang(Lang.uk));
      final now = clock.now().millisecondsSinceEpoch ~/ 1000;
      final planned = now + 300;
      final j = Journey(
        dep: journey.dep,
        arr: journey.arr,
        rides: journey.rides,
        live: journey.live,
        confidence: journey.confidence,
        legs: [
          journey.legs[0],
          Leg(
            kind: 'ride',
            dep: planned,
            arr: planned + 900,
            a: 0,
            b: 1,
            route: 0,
            veh: 42,
          ),
          journey.legs[2],
        ],
      );
      final leaves = planned + lateS;
      final here = await pump(
        tester,
        away: false,
        following: j,
        withLive: (live) =>
            live.arrivals[0] = [Arrival(route: 0, veh: 42, t: leaves)],
        stage: const Stage(StageKind.wait, 1),
      );
      here.move(0, 200);
      await tester.pump();

      expect(
        find.text(txt.laterThanPlanned(stampTime(leaves))),
        said ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('a tap on the card lists every step, the one under way marked', (
    tester,
  ) async {
    final here = await pump(tester, away: false);
    here.move(0, 100);
    await tester.pump();
    expect(find.text(txt.walkTo('Stop 0')), findsOneWidget);

    await tester.tap(find.byTooltip(txt.showSteps));
    await tester.pump();

    // The times come from the live plan, so only their shape is fixed here
    expect(
      find.textContaining(RegExp(r'^\d\d:\d\d - \d\d:\d\d$')),
      findsNWidgets(3),
    );
    expect(find.text('Stop 0 → Stop 1'), findsOneWidget);
    expect(find.text(txt.walkHome), findsOneWidget);
    final marked = tester.widget<Container>(
      find.byKey(const ValueKey(('step', 0))),
    );
    expect(marked.decoration, isNotNull);
    final rest = tester.widget<Container>(
      find.byKey(const ValueKey(('step', 1))),
    );
    expect(rest.decoration, isNull);

    await tester.tap(find.byTooltip(txt.hideSteps));
    await tester.pump();
    expect(find.text('Stop 0 → Stop 1'), findsNothing);
  });

  testWidgets('the steps open under the step and End, and End ends at once, '
      'a filled button with no dialog', (tester) async {
    var ended = 0;
    final here = await pump(tester, away: false, onEnd: () => ended++);
    here.move(0, 100);
    await tester.pump();
    await tester.tap(find.byTooltip(txt.showSteps));
    await tester.pump();

    final end = find.widgetWithText(FilledButton, txt.endFollow);
    expect(end, findsOneWidget);
    expect(
      tester.getRect(find.text('Stop 0 → Stop 1')).top,
      greaterThan(tester.getRect(end).bottom),
    );
    await tester.tap(end);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(ended, 1);
  });

  testWidgets('back folds the steps rather than leaving the app', (
    tester,
  ) async {
    final here = await pump(tester, away: false);
    here.move(0, 100);
    await tester.pump();
    await tester.tap(find.byTooltip(txt.showSteps));
    await tester.pump();

    expect(await pressBack(tester), isFalse);
    expect(find.text('Stop 0 → Stop 1'), findsNothing);
    expect(await pressBack(tester), isTrue);
  });

  testWidgets('a step too long for one line wraps onto a second', (
    tester,
  ) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final here = await pump(tester, away: false);
    here.move(0, 100);
    await tester.pump();

    // Two lines on a phone in the test font, whose every glyph is a square
    final head = tester.renderObject<RenderParagraph>(
      find.text(txt.walkTo('Stop 0')),
    );
    expect(head.didExceedMaxLines, isFalse);
  });

  testWidgets('a step at a stop or on a route the catalog lacks still lists', (
    tester,
  ) async {
    Leg unknown(Leg l) => Leg(
      kind: l.kind,
      dep: l.dep,
      arr: l.arr,
      a: l.a,
      b: l.kind == 'ride' ? -1 : l.b,
      route: l.kind == 'ride' ? -1 : l.route,
      pts: l.pts,
    );
    await pump(
      tester,
      away: false,
      following: Journey(
        dep: journey.dep,
        arr: journey.arr,
        rides: journey.rides,
        live: journey.live,
        confidence: journey.confidence,
        legs: [for (final l in journey.legs) unknown(l)],
      ),
    );

    await tester.tap(find.byTooltip(txt.showSteps));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Stop 0 → '), findsOneWidget);
  });
}
