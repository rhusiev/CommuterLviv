import 'package:flutter/material.dart';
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

Journey _journey(Confidence confidence) => Journey(
  dep: 0,
  arr: 1740,
  rides: 1,
  live: false,
  confidence: confidence,
  legs: [
    const Leg(kind: 'walk', dep: 0, arr: 300, a: -1, b: 0),
    Leg(
      kind: 'ride',
      dep: 360,
      arr: 1500,
      a: 0,
      b: 1,
      route: 0,
      confidence: confidence,
    ),
    const Leg(kind: 'walk', dep: 1500, arr: 1740, a: 1, b: -1),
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
}
