import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:commuterlviv/src/eta.dart';
import 'package:commuterlviv/src/journey_layer.dart';
import 'package:commuterlviv/src/map_theme.dart';
import 'package:commuterlviv/src/models.dart';

const _t0 = 1790000040;
const _walkS = 600;
const _door = LatLng(49.84, 24.0);
const _home = LatLng(49.85, 24.0);

/// Half a place's name plate, which is drawn level with its dot
const _plateHalf = 8.0;

/// A walk from a door to a saved place, drawn on a map centred between them
Future<void> _pump(
  WidgetTester tester, {
  double textScale = 1,
  bool pinnedDoor = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: FlutterMap(
        options: const MapOptions(
          initialCenter: LatLng(49.845, 24.0),
          initialZoom: 15,
        ),
        children: [
          JourneyLayer(
            journey: const Journey(
              dep: _t0,
              arr: _t0 + _walkS,
              rides: 0,
              live: false,
              confidence: Confidence.schedule,
              legs: [
                Leg(
                  kind: 'walk',
                  dep: _t0,
                  arr: _t0 + _walkS,
                  a: -1,
                  b: -1,
                  pts: [_door, _home],
                ),
              ],
            ),
            catalog: Catalog(
              routes: const [],
              stops: [
                Stop(
                  id: 's',
                  name: 'Door stop',
                  code: '1',
                  lat: _door.latitude,
                  lon: _door.longitude,
                  routes: const [],
                ),
              ],
              index: const {},
              stopIndex: const {},
            ),
            pins: pinnedDoor ? const [0] : const [],
            theme: const MapTheme('x', dark: true),
            places: const [Place(name: 'Home', at: _home)],
          ),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('a pill on a saved place stands above it, clear of its name', (
    tester,
  ) async {
    await _pump(tester);
    final camera = MapCamera.of(tester.element(find.byType(JourneyLayer)));

    final home = camera.latLngToScreenOffset(_home);
    final atHome = tester.getRect(find.text(clockTime(_t0 + _walkS)));
    expect(atHome.bottom, lessThan(home.dy - _plateHalf));
    expect(atHome.center.dx, moreOrLessEquals(home.dx));

    final door = camera.latLngToScreenOffset(_door);
    final atDoor = tester.getRect(find.text(clockTime(_t0)));
    expect(atDoor.center.dy, moreOrLessEquals(door.dy));
  });

  testWidgets('a pill on a pinned stop stands above its ring, its time in '
      'sight', (tester) async {
    await _pump(tester, pinnedDoor: true);
    final camera = MapCamera.of(tester.element(find.byType(JourneyLayer)));

    final door = camera.latLngToScreenOffset(_door);
    final atDoor = tester.getRect(find.text(clockTime(_t0)));
    // The ring's radius is 6 px, and its stroke 2
    expect(atDoor.bottom, lessThan(door.dy - 8));
  });

  testWidgets('a pill grows with the rider\'s text size, its time whole', (
    tester,
  ) async {
    // The test font sets lines tighter than a phone's, where 1.3 overflowed:
    // 2 here does the same to a pill of fixed height
    await _pump(tester, textScale: 2);

    final time = tester.getRect(find.text(clockTime(_t0)));
    final pill = tester.getRect(
      find
          .ancestor(
            of: find.text(clockTime(_t0)),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    // The time and its 2 px padding above and below, all inside the pill
    expect(pill.height, greaterThanOrEqualTo(time.height + 2 * 2));
    expect(tester.takeException(), isNull);
  });
}
