import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/here.dart';
import 'package:commuterlviv/src/map_controls.dart';
import 'package:commuterlviv/src/map_tab.dart' show lviv;
import 'package:commuterlviv/src/strings.dart';

/// No tile layer: the controls only read the camera.
Future<MapController> pump(
  WidgetTester tester, {
  double zoom = 13,
  bool gpsOnly = false,
  VoidCallback? onLayers,
  Here? here,
}) async {
  final map = MapController();
  await tester.pumpWidget(
    MaterialApp(
      home: Stack(
        children: [
          FlutterMap(
            mapController: map,
            options: MapOptions(
              initialCenter: lviv,
              initialZoom: zoom,
              minZoom: minZoom,
              maxZoom: maxZoom,
            ),
            children: const [],
          ),
          MapControls(
            map: map,
            here: here ?? Here(onFirstFix: (_) {}),
            gpsOnly: gpsOnly,
            onLayers: onLayers ?? () {},
            layered: false,
          ),
        ],
      ),
    ),
  );
  return map;
}

void main() {
  testWidgets('the buttons zoom, and stop at the ends', (tester) async {
    final map = await pump(tester);

    await tester.tap(find.byTooltip(txt.zoomIn));
    await tester.pump();
    expect(map.camera.zoom, 14);

    await tester.tap(find.byTooltip(txt.zoomOut));
    await tester.pump();
    expect(map.camera.zoom, 13);

    map.move(map.camera.center, maxZoom);
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add))
          .onPressed,
      isNull,
    );

    map.move(map.camera.center, minZoom);
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.remove))
          .onPressed,
      isNull,
    );
  });

  testWidgets('the layers button sits with the map buttons and opens layers', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, onLayers: () => opened++);

    final layers = find.byTooltip(txt.layers);
    expect(
      tester.getCenter(layers).dx,
      moreOrLessEquals(tester.getCenter(find.byTooltip(txt.zoomIn)).dx),
    );
    await tester.tap(layers);
    expect(opened, 1);
  });

  testWidgets('the compass shows up only off north, and puts the map back', (
    tester,
  ) async {
    final map = await pump(tester);
    expect(find.byTooltip(txt.faceNorth), findsNothing);

    map.rotate(30);
    await tester.pump();
    expect(find.byTooltip(txt.faceNorth), findsOneWidget);
    expect(
      tester
          .widget<Transform>(
            find
                .ancestor(
                  of: find.byIcon(Icons.navigation_outlined),
                  matching: find.byType(Transform),
                )
                .first,
          )
          .transform
          .getRotation()
          .getColumn(0)
          .x,
      closeTo(0.866, 0.001), // cos 30°: the needle turns with the map
    );

    await tester.tap(find.byTooltip(txt.faceNorth));
    await tester.pump();
    expect(map.camera.rotation, 0);
    expect(find.byTooltip(txt.faceNorth), findsNothing);
  });

  testWidgets('the locate button passes the GPS-only choice to start', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final starts = <MethodCall>[];
    messenger.setMockMethodCallHandler(
      const MethodChannel('nl.r1a.commuterlviv/here'),
      (call) async {
        starts.add(call);
        return true;
      },
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('nl.r1a.commuterlviv/here'),
        null,
      ),
    );
    messenger.setMockStreamHandler(
      const EventChannel('nl.r1a.commuterlviv/here/fixes'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    addTearDown(
      () => messenger.setMockStreamHandler(
        const EventChannel('nl.r1a.commuterlviv/here/fixes'),
        null,
      ),
    );

    await pump(tester, gpsOnly: true);
    await tester.tap(find.byTooltip(txt.whereAmI));
    await tester.pump();

    expect(starts, hasLength(1));
    expect(starts.single.method, 'start');
    expect(starts.single.arguments, {'gpsOnly': true});
  });

  testWidgets('locate shows it is waiting for the first fix', (tester) async {
    final here = Here(onFirstFix: (_) {});
    await pump(tester, here: here);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    here
      ..state = Locating.waiting
      ..notifyListeners();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip(txt.locating), findsOneWidget);
  });
}
