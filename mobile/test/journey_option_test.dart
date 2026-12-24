import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/journey_option.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/strings.dart';

const _catalog = Catalog(
  routes: [TransitRoute(id: 'r8', short: '8', long: 'Eight', type: 'tram')],
  stops: [
    Stop(id: 's0', name: 'Home stop', code: '0', lat: 0, lon: 0, routes: [0]),
    Stop(id: 's1', name: 'Work stop', code: '1', lat: 0, lon: 0, routes: [0]),
  ],
  index: {'r8': 0},
  stopIndex: {'s0': 0, 's1': 1},
);

Journey _journey(
  Confidence confidence, {
  int firstWalkS = 300,
  int lastWalkS = 240,
}) => Journey(
  dep: 0,
  arr: 1500 + lastWalkS,
  rides: 1,
  live: false,
  confidence: confidence,
  legs: [
    Leg(kind: 'walk', dep: 0, arr: firstWalkS, a: -1, b: 0),
    Leg(
      kind: 'ride',
      dep: 360,
      arr: 1500,
      a: 0,
      b: 1,
      route: 0,
      confidence: confidence,
    ),
    Leg(kind: 'walk', dep: 1500, arr: 1500 + lastWalkS, a: 1, b: -1),
  ],
);

Future<({Color? said, Color? error})> _noteColour(
  WidgetTester tester,
  Confidence confidence,
) async {
  Color? error;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          error = Theme.of(context).colorScheme.error;
          return Scaffold(
            body: JourneyOption(
              journey: _journey(confidence),
              shown: false,
              onShow: () {},
              onFollow: () {},
              onWay: (_) => Future.value(),
              prefer: Prefer.fastest,
              place: (_) => 1,
              catalog: _catalog,
              onStop: (_) {},
              onLine: (_) {},
            ),
          );
        },
      ),
    ),
  );
  final word = confidence == Confidence.quiet
      ? txt.quietPart
      : txt.schedulePart;
  final text = tester.widget<Text>(find.text(word));
  return (said: text.style?.color, error: error);
}

void main() {
  testWidgets('a timetable ride is said in amber and an unseen line in red', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));

    expect(
      (await _noteColour(tester, Confidence.schedule)).said,
      Colors.amber.shade300,
    );
    final quiet = await _noteColour(tester, Confidence.quiet);
    expect(quiet.said, quiet.error);
    expect(find.text(txt.quietPart), findsOneWidget);
  });

  testWidgets('a wait of two-digit minutes reads whole at large text', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    const journey = Journey(
      dep: 0,
      arr: 1500,
      rides: 1,
      live: false,
      confidence: Confidence.schedule,
      legs: [
        Leg(kind: 'walk', dep: 0, arr: 60, a: -1, b: 0),
        Leg(
          kind: 'ride',
          dep: 720,
          arr: 1500,
          a: 0,
          b: 1,
          route: 0,
          confidence: Confidence.schedule,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: JourneyOption(
                journey: journey,
                shown: true,
                onShow: () {},
                onFollow: () {},
                onWay: (_) => Future.value(),
                prefer: Prefer.fastest,
                place: (_) => 1,
                catalog: _catalog,
                onStop: (_) {},
                onLine: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    final wait = find.descendant(
      of: find.byTooltip(txt.waitLeg(11)),
      matching: find.text(txt.minutes(11)),
    );
    final text = tester.renderObject<RenderParagraph>(wait);
    expect(
      text.size.width,
      greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity)),
    );
    // Not run into the word beside it
    expect(
      tester.getRect(find.text(txt.wait)).left - tester.getRect(wait).right,
      greaterThanOrEqualTo(8),
    );
  });

  testWidgets('a walk of no minutes is left out, closed and open, but its '
      'stop stays', (tester) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));

    Future<void> show({required bool shown}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: JourneyOption(
              journey: _journey(Confidence.schedule, firstWalkS: 0),
              shown: shown,
              onShow: () {},
              onFollow: () {},
              onWay: (_) => Future.value(),
              prefer: Prefer.fastest,
              place: (_) => 1,
              catalog: _catalog,
              onStop: (_) {},
              onLine: (_) {},
            ),
          ),
        ),
      ),
    );

    for (final shown in [false, true]) {
      await show(shown: shown);
      expect(find.text(txt.minutes(0)), findsNothing);
      expect(find.byTooltip(txt.walkLeg(0)), findsNothing);
      expect(find.text(txt.minutes(4)), findsWidgets);
    }
    expect(find.text('Home stop'), findsOneWidget);
  });

  testWidgets('lists no walk of no minutes to the door: the ride\'s stop is '
      'where it ends', (tester) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: JourneyOption(
              journey: _journey(Confidence.schedule, lastWalkS: 0),
              shown: true,
              onShow: () {},
              onFollow: () {},
              onWay: (_) => Future.value(),
              prefer: Prefer.fastest,
              place: (_) => 1,
              catalog: _catalog,
              onStop: (_) {},
              onLine: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text(txt.toDoor), findsNothing);
    expect(find.text('Work stop'), findsOneWidget);
  });
}
