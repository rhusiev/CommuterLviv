import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/here.dart';
import 'package:commuterlviv/src/live.dart';
import 'package:commuterlviv/src/map_tab.dart';
import 'package:commuterlviv/src/map_theme.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/strings.dart';

import 'back.dart';

const _card = Key('card');

/// Long enough for the credits to fade in or out; the map never settles
const _fade = Duration(seconds: 1);

Future<void> pump(
  WidgetTester tester, {
  Widget? card,
  bool empty = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final api = await Api.open();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MapTab(
          api: api,
          map: MapController(),
          style: null,
          traffic: false,
          onLayers: () {},
          layered: false,
          catalog: const Catalog(
            routes: [],
            stops: [],
            index: {},
            stopIndex: {},
          ),
          live: Live(api, onRenewed: () {}),
          stops: const [],
          faint: const [],
          selected: null,
          theme: mapThemes.first,
          here: Here(onFirstFix: (_) {}),
          card: card,
          empty: empty,
          marks: const [],
          journey: null,
          pins: const [],
          places: const [],
          shapes: null,
          lines: const [],
          arrowed: null,
          onTap: (_) {},
          onHold: (_) {},
        ),
      ),
    ),
  );
}

Widget _cardOf({required bool isOffstage}) => Offstage(
  offstage: isOffstage,
  child: const SizedBox(key: _card, height: 80),
);

Rect _zoomOut(WidgetTester tester) =>
    tester.getRect(find.byTooltip(txt.zoomOut));

void main() {
  testWidgets('the map buttons stand at the middle right in the web order', (
    tester,
  ) async {
    await pump(tester);
    final map = tester.getRect(find.byType(MapTab));
    final layers = tester.getRect(find.byTooltip(txt.layers));
    final here = tester.getRect(find.byTooltip(txt.whereAmI));
    final zoomIn = tester.getRect(find.byTooltip(txt.zoomIn));
    final zoomOut = _zoomOut(tester);
    // Layers, where I am, zoom in, zoom out, top to bottom
    expect(layers.bottom, lessThanOrEqualTo(here.top));
    expect(here.bottom, lessThanOrEqualTo(zoomIn.top));
    expect(zoomIn.bottom, lessThanOrEqualTo(zoomOut.top));
    // Mid-height, the stack's middle within a button of the map's
    final middle = (layers.top + zoomOut.bottom) / 2;
    expect((middle - map.center.dy).abs(), lessThan(layers.height));
    expect(map.right - layers.right, lessThan(layers.width));
  });

  testWidgets('a card rises across the width and leaves the buttons where '
      'they were', (tester) async {
    await pump(tester);
    final alone = _zoomOut(tester);
    await pump(tester, card: _cardOf(isOffstage: false));
    expect(_zoomOut(tester), alone);
    final card = tester.getRect(find.byKey(_card));
    final width = tester.getSize(find.byType(MapTab)).width;
    expect(card.width, greaterThan(width / 2));
  });

  testWidgets('an offstage card leaves the buttons where they were', (
    tester,
  ) async {
    await pump(tester);
    final alone = _zoomOut(tester);
    await pump(tester, card: _cardOf(isOffstage: true));
    expect(_zoomOut(tester), alone);
  });

  testWidgets('the empty-map note shows alone and gives way to a card', (
    tester,
  ) async {
    await pump(tester, empty: true);
    expect(find.text(txt.pickALine), findsOneWidget);

    await pump(tester, empty: true, card: _cardOf(isOffstage: false));
    expect(find.text(txt.pickALine), findsNothing);
  });

  testWidgets("the map's credits button is named in the app's language", (
    tester,
  ) async {
    await pump(tester);

    expect(find.byTooltip(txt.attributions), findsOneWidget);
    expect(find.byTooltip('Attributions'), findsNothing);
  });

  testWidgets('back closes the open credits rather than leaving the app', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip(txt.attributions));
    await tester.pump(_fade);
    expect(find.byTooltip(txt.attributions), findsNothing);

    expect(await pressBack(tester), isFalse);
    await tester.pump(_fade);
    expect(find.byTooltip(txt.attributions), findsOneWidget);
  });
}
