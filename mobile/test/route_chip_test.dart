import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/map_theme.dart' show routeNumber;
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/route_badge.dart';
import 'package:commuterlviv/src/route_chip.dart';
import 'package:commuterlviv/src/strings.dart';

const _route = TransitRoute(
  id: 'r48',
  short: '48',
  long: 'A to B',
  type: 'bus',
);

Future<({List<String> taps})> _pump(
  WidgetTester tester, {
  bool watched = false,
  double? width,
}) async {
  final taps = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: RouteChip(
            route: _route,
            watched: watched,
            width: width,
            onWatch: () => taps.add('watch'),
            onLine: () => taps.add('line'),
          ),
        ),
      ),
    ),
  );
  return (taps: taps);
}

void main() {
  testWidgets('the body opens the line and the eye watches the route', (
    tester,
  ) async {
    final (:taps) = await _pump(tester);

    await tester.tap(find.byType(RouteBadge));
    expect(taps, ['line']);
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    expect(taps, ['line', 'watch']);
  });

  testWidgets(
    'both halves are the full height of the chip, padded round the badge',
    (tester) async {
      await _pump(tester, watched: true);

      final halves = [
        for (final e in find.byType(InkWell).evaluate())
          tester.getSize(find.byWidget(e.widget)).height,
      ];
      final badge = tester.getSize(find.byType(RouteBadge)).height;
      expect(halves, hasLength(2));
      expect(halves.first, halves.last);
      expect(halves.first, greaterThan(badge));
    },
  );

  testWidgets('a long press on the body is still just a tap there', (
    tester,
  ) async {
    final (:taps) = await _pump(tester);

    await tester.longPress(find.byType(RouteBadge));
    expect(taps, ['line']);
  });

  testWidgets('says whether the route is watched and names the line part', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, watched: true);

    expect(
      tester.getSemantics(find.byIcon(Icons.visibility)),
      isSemantics(isButton: true, isToggled: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.byType(RouteBadge)).label,
      contains(txt.lineOf('bus', '48')),
    );

    semantics.dispose();
  });

  testWidgets('takes the width given and the height of a tap target', (
    tester,
  ) async {
    await _pump(tester, width: 136);

    expect(tester.getSize(find.byType(RouteChip)).width, 136);
    expect(
      tester.getSize(find.byType(RouteChip)).height,
      kMinInteractiveDimension,
    );
  });

  testWidgets('its eye is a whole tap target wide', (tester) async {
    await _pump(tester);

    final eye = find.ancestor(
      of: find.byIcon(Icons.visibility_off_outlined),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(eye).width, kMinInteractiveDimension);
  });

  test('a route is named as a rider says it, without the city\'s letter', () {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    expect(txt.lineOf('bus', routeNumber('А48')), 'Bus 48');
    expect(
      txt.watchRoute('tram', routeNumber('Т07')),
      'Watch Tram 7 on the map',
    );
  });
}
