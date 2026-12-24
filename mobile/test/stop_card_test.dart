import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/live.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/route_chip.dart';
import 'package:commuterlviv/src/stop_card.dart';
import 'package:commuterlviv/src/strings.dart';

const _catalog = Catalog(
  routes: [
    TransitRoute(id: 'r1', short: '1', long: 'A to B', type: 'bus'),
    TransitRoute(id: 'r9', short: '9', long: 'C to D', type: 'bus'),
  ],
  stops: [
    Stop(
      id: 's1',
      name: 'Square (482)',
      code: '',
      lat: 49.84,
      lon: 24.03,
      routes: [0, 1],
    ),
  ],
  index: {'r1': 0, 'r9': 1},
  stopIndex: {'s1': 0},
);

Finder _chip(String short) =>
    find.ancestor(of: find.text(short), matching: find.byType(RouteChip));

bool _picked(WidgetTester tester, String short) =>
    tester.widget<RouteChip>(_chip(short)).watched;

void main() {
  testWidgets('a row that ends its trip here is no departure, and all of them '
      'say the line ends', (tester) async {
    final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300;
    await _pump(
      tester,
      watching: {},
      onRoute: (_) {},
      arrivals: [
        Arrival(route: 0, veh: 7, t: soon, ends: true),
        Arrival(route: 0, veh: 7, t: soon + 300, planned: true),
      ],
    );

    expect(find.text(txt.minutes(10)), findsOneWidget);
    expect(find.text(txt.minutes(5)), findsNothing);

    await _pump(
      tester,
      watching: {},
      onRoute: (_) {},
      arrivals: [Arrival(route: 0, veh: 7, t: soon, ends: true)],
    );

    expect(find.text(txt.lineEnds), findsOneWidget);
    expect(find.text(txt.dueNext), findsNothing);
    expect(find.text(txt.minutes(5)), findsNothing);
  });

  testWidgets('each route is due once, at its next departure, as on the '
      'web', (tester) async {
    final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300;
    await _pump(
      tester,
      watching: {},
      onRoute: (_) {},
      arrivals: [
        Arrival(route: 0, veh: 7, t: soon),
        Arrival(route: 0, veh: 8, t: soon + 120),
        Arrival(route: 1, veh: 9, t: soon + 240),
      ],
    );

    expect(find.text(txt.minutes(5)), findsOneWidget);
    expect(find.text(txt.minutes(7)), findsNothing);
    expect(find.text(txt.minutes(9)), findsOneWidget);
  });

  testWidgets('the card names the stop once and picks the watched routes', (
    tester,
  ) async {
    final watching = {0};
    final (:lines) = await _pump(
      tester,
      watching: watching,
      onRoute: (r) =>
          watching.contains(r) ? watching.remove(r) : watching.add(r),
    );

    // The code is a tag of its own, named as a code to a screen reader
    expect(find.text('Square'), findsOneWidget);
    expect(find.text('482'), findsOneWidget);
    expect(find.bySemanticsLabel('${txt.stopCode} 482'), findsOneWidget);
    expect(_picked(tester, '1'), isTrue);
    expect(_picked(tester, '9'), isFalse);
    // A watched chip wears a check, as on the web
    expect(
      find.descendant(of: _chip('1'), matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _chip('9'), matching: find.byIcon(Icons.check)),
      findsNothing,
    );
    // The body opens the line; watching is its own button beside it
    await tester.tap(find.text('9'));
    await tester.pump();
    expect(lines, [1]);
    expect(watching, {0});
    await tester.tap(
      find.descendant(
        of: _chip('9'),
        matching: find.byIcon(Icons.visibility_off_outlined),
      ),
    );
    await tester.pump();
    expect(watching, {0, 1});
    // the card stays open and shows the route watched
    expect(_picked(tester, '9'), isTrue);
  });

  testWidgets('a card with more than fits scrolls under its name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 170);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, watching: {}, onRoute: (_) {});
    final close = tester.getTopLeft(find.byIcon(Icons.close));

    // An overflow fails the test of itself
    await tester.scrollUntilVisible(
      find.text('9').hitTestable(),
      40,
      scrollable: find.byType(Scrollable).first,
    );

    expect(tester.getTopLeft(find.byIcon(Icons.close)), close);
    // A thumb that stays shown tells there is more below the cut
    final bar = find.descendant(
      of: find.byType(StopCard),
      matching: find.byType(Scrollbar),
    );
    expect(tester.widget<Scrollbar>(bar).thumbVisibility, isTrue);
  });

  testWidgets('pin is an icon toggle that moves nothing beside it, and the '
      'journey actions read from then to', (tester) async {
    await _pump(tester, watching: {}, onRoute: (_) {});
    final close = tester.getTopLeft(find.byIcon(Icons.close));
    expect(find.text(txt.pin), findsNothing);

    await tester.tap(find.byTooltip(txt.pin));
    await tester.pump();

    expect(find.byTooltip(txt.unpin), findsOneWidget);
    expect(tester.getTopLeft(find.byIcon(Icons.close)), close);
    expect(
      tester.getTopLeft(find.text(txt.fromHere)).dx,
      lessThan(tester.getTopLeft(find.text(txt.toHere)).dx),
    );
  });

  testWidgets('back and the close button close the card', (tester) async {
    await _pump(tester, watching: {}, onRoute: (_) {});

    await tester.tap(find.byIcon(Icons.close));
    expect(closed, 1);
    final popped = await tester.binding.handlePopRoute();
    expect(popped, isTrue);
    expect(closed, 2);
  });

  testWidgets('a long press on a chip does only what its tap does', (
    tester,
  ) async {
    final watching = <int>{};
    final (:lines) = await _pump(
      tester,
      watching: watching,
      onRoute: (r) =>
          watching.contains(r) ? watching.remove(r) : watching.add(r),
    );

    await tester.longPress(find.text('9'));
    await tester.pump();
    expect(lines, [1]);
    expect(watching, isEmpty);
    await tester.longPress(
      find.descendant(
        of: _chip('9'),
        matching: find.byIcon(Icons.visibility_off_outlined),
      ),
    );
    await tester.pump();
    expect(watching, {1});
    expect(lines, [1]);
  });
}

var closed = 0;

Future<({List<int> lines})> _pump(
  WidgetTester tester, {
  required Set<int> watching,
  required void Function(int route) onRoute,
  List<Arrival> arrivals = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final api = await Api.open();
  final lines = <int>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StopCard(
          catalog: _catalog,
          live: Live(api, onRenewed: () {})..arrivals = {0: arrivals},
          stop: 0,
          pinned: false,
          watching: watching,
          onPin: () {},
          onRoute: onRoute,
          onLine: lines.add,
          onClose: () => closed++,
          onFromHere: () {},
          onToHere: () {},
        ),
      ),
    ),
  );
  return (lines: lines);
}
