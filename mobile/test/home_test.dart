import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderBackdropFilter;
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/eta.dart' show clockTime;
import 'package:commuterlviv/src/home.dart';
import 'package:commuterlviv/src/journey_panel.dart' show JourneyPanel;
import 'package:commuterlviv/src/lines_tab.dart' show LinePanel;
import 'package:commuterlviv/src/map_tab.dart' show MapTab, lviv;
import 'package:commuterlviv/src/map_theme.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/strings.dart';

import 'real_server.dart';

const _here = MethodChannel('nl.r1a.commuterlviv/here');
const _fixes = EventChannel('nl.r1a.commuterlviv/here/fixes');

/// A Pixel 6, as the app is laid out for
const _phone = Size(411, 914);

/// Long enough for the planner to have slid open
const _open = Duration(seconds: 1);

/// How long after it is built the map's tile layer first trims its caches, a
/// timer it does not cancel when it goes
const _firstTrim = Duration(seconds: 3);

/// Longer than a snackbar stays up of itself, 4 s
const _pastSnackBar = Duration(seconds: 5);

/// A city of [catalog], no stops by default, its lines of [shapes], a user of
/// no sets and of [places], a basemap of nothing unless it [hasBasemap] not at
/// all, and [plan] for any search -
/// all the home screen needs to come up. Places written are taken as
/// they come, and each list written is added to [sent]. The socket is refused,
/// which it retries.
Future<HttpServer> _serve({
  List<Place> places = const [],
  List<Object?>? sent,
  Map<String, Object?> catalog = _noCatalog,
  Map<String, Object?> shapes = _noShapes,
  Map<String, Object?>? plan,
  bool hasBasemap = true,
  List<String>? plans,
  List<String>? hits,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    hits?.add('${req.method} ${req.uri.path}');
    if (plans != null && req.uri.path == '/api/plan') {
      plans.add(req.uri.toString());
    }
    // A tag the held journey can match; the app drops a following of another
    if (req.uri.path == '/api/catalog') req.response.headers.set('ETag', 't');
    final body = switch (req.uri.path) {
      '/api/catalog' => catalog,
      '/api/shapes' => shapes,
      '/api/plan' => plan,
      '/api/me' => {
        'username': 'me',
        'sets': {
          'sets': [],
          'active': null,
          'places': [for (final p in places) p.toJson()],
        },
      },
      '/api/places' => _noted(jsonDecode(await utf8.decodeStream(req)), sent),
      // One source drawn, or the map is refused; its tiles are never there
      final p when hasBasemap && p.endsWith('/style.json') => {
        'version': 8,
        'name': 'nothing',
        'sources': {
          'none': {
            'type': 'vector',
            'tiles': [
              'http://${req.headers.host}:${req.connectionInfo!.localPort}/tiles/{z}/{x}/{y}',
            ],
          },
        },
        'layers': [
          {
            'id': 'none',
            'type': 'fill',
            'source': 'none',
            'source-layer': 'none',
            'paint': {'fill-color': '#000000'},
          },
        ],
      },
      _ => null,
    };
    if (body == null) req.response.statusCode = HttpStatus.notFound;
    // Closed after each answer, or the client's idle timer outlives the test
    req.response
      ..persistentConnection = false
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body ?? {}));
    req.response.close();
  });
  return server;
}

/// What was [written], its list of places added to [sent].
Object? _noted(Object? written, List<Object?>? sent) {
  sent?.add((written as Map<String, dynamic>)['places']);
  return written;
}

/// The home screen on a phone, signed in to [_serve], once it has come up.
Future<void> _pumpHome(
  WidgetTester tester, {
  List<Place> places = const [],
  List<Object?>? sent,
  Map<String, Object?> catalog = _noCatalog,
  Map<String, Object?> shapes = _noShapes,
  Map<String, Object?>? plan,
  bool hasBasemap = true,
  Map<String, Object> prefs = const {},
  List<String>? plans,
  List<String>? hits,
  String? username = 'me',
}) async {
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  allowRealHttp();
  final server = (await tester.runAsync(
    () => _serve(
      places: places,
      sent: sent,
      catalog: catalog,
      shapes: shapes,
      plan: plan,
      hasBasemap: hasBasemap,
      plans: plans,
      hits: hits,
    ),
  ))!;
  addTearDown(() => server.close(force: true));
  final origin = 'http://${server.address.host}:${server.port}';
  setTileOrigin(origin);
  addTearDown(() => setTileOrigin(null));
  SharedPreferences.setMockInitialValues(prefs);
  FlutterSecureStorage.setMockInitialValues({});
  final api = await Api.open();
  await api.setBase(origin);

  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        api: api,
        username: username,
        onOut: () {},
        onModeChanged: () {},
      ),
    ),
  );
  // The tabs carry their labels in the open: waiting for one is waiting for home
  await pumpUntil(tester, () => tester.any(find.text(txt.plan)));
}

/// A journey followed now, a ten-minute walk to the door under the catalog
/// tagged `t`; the map needs no stops for it
String _following({int arr = 0}) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return jsonEncode({
    'journey': {
      'dep': now,
      'arr': arr == 0 ? now + 3600 : arr,
      'rides': 0,
      'live': false,
      'confidence': 'live',
      'backup': 0,
      'legs': [
        {
          'kind': 'walk',
          'dep': now,
          'arr': now + 600,
          'a': -1,
          'b': -1,
          'pts': [
            [49.84, 24.03],
            [49.841, 24.031],
          ],
        },
      ],
    },
    'to': {'lat': 49.841, 'lon': 24.031},
    'tag': 't',
  });
}

void main() {
  testWidgets('a basemap that will not load leaves the map without it, and '
      'says so until closed', (tester) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    await _pumpHome(tester, hasBasemap: false);
    await pumpUntil(tester, () => tester.any(find.text(txt.noBasemap)));

    expect(find.byType(FlutterMap), findsOne);
    // Not the socket's bar, which is refused here
    final loading = find.descendant(
      of: find.byType(MapTab),
      matching: find.byType(LinearProgressIndicator),
    );
    expect(loading, findsNothing);
    // The notice slides up into reach first
    await tester.pump(_open);
    await tester.pump(_pastSnackBar);
    // Time for it to slide away, were it going
    await tester.pump(_open);
    expect(find.text(txt.noBasemap), findsOne);
    await tester.tap(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.byIcon(Icons.close),
      ),
    );
    await tester.pump();
    await tester.pump(_open);
    expect(find.text(txt.noBasemap), findsNothing);
    await _done(tester, reported);
  });

  testWidgets('an end put where I am reads so in the planner, not as its '
      'coordinates', (tester) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    // The test font draws every glyph a square, wider than the tab bar sizes
    // its tabs for; in the real font they fit
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_here, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(_here, null));
    MockStreamHandlerEventSink? fixes;
    messenger.setMockStreamHandler(
      _fixes,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          fixes = sink;
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(_fixes, null));
    await _pumpHome(tester);
    await tester.tap(find.text(txt.plan));
    await tester.pump(_open);
    // Pressed rather than tapped: the map's own buttons float over the
    // panel's corner on the test surface
    tester
        .widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.my_location).first,
        )
        .onPressed!();
    await tester.pump(_open);
    fixes!.success({'lat': 49.8419, 'lon': 24.0315, 'accuracy': 5.0, 't': 0.0});
    // Not settled: the dot where I am pulses for as long as it is drawn
    await tester.pump();

    // Named by when the fix was taken, which stays where it was
    expect(
      find.widgetWithText(OutlinedButton, txt.hereAt(clockTime(0))),
      findsOneWidget,
    );
    expect(find.textContaining('49.8419'), findsNothing);
    await tester.pump(_firstTrim);
    FlutterError.onError = reported;
  });

  testWidgets('the map buttons under the open journey panel are not read out', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    final semantics = tester.ensureSemantics();
    await _pumpHome(tester);
    final zoomIn = find.semantics.byPredicate(
      (node) => node.tooltip == txt.zoomIn,
    );
    expect(zoomIn, findsOne);

    await tester.tap(find.text(txt.plan));
    await tester.pump(_open);
    expect(zoomIn, findsNothing);

    await tester.tap(find.byTooltip(txt.hidePanel));
    await tester.pump(_open);
    expect(zoomIn, findsOne);
    // The map's tile workers fail what they still hold when the map goes
    await pumpQuiet(tester);
    semantics.dispose();
    await _done(tester, reported);
  });

  testWidgets('the map buttons under an open line are not read out', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    final semantics = tester.ensureSemantics();
    await _pumpHome(tester, catalog: _lineCatalog, shapes: _lineShapes);
    final zoomIn = find.semantics.byPredicate(
      (node) => node.tooltip == txt.zoomIn,
    );

    await tester.tap(find.text(txt.lines));
    await tester.pump(_open);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await pumpUntil(tester, () => tester.any(find.text(_lineStop(0))));
    expect(zoomIn, findsNothing);

    await tester.tap(
      find.byTooltip(
        MaterialLocalizations.of(tester.element(find.byType(LinePanel)))
            .backButtonTooltip,
      ),
    );
    await tester.pump(_open);
    await tester.tap(find.text(txt.map));
    await tester.pump(_open);
    expect(zoomIn, findsOne);
    // The map's tile workers fail what they still hold when the map goes
    await pumpQuiet(tester);
    semantics.dispose();
    await _done(tester, reported);
  });

  testWidgets('with the setting on, the followed way is searched after 30 s', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_here, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(_here, null));
    MockStreamHandlerEventSink? fixes;
    messenger.setMockStreamHandler(
      _fixes,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          fixes = sink;
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(_fixes, null));
    final plans = <String>[];
    await _pumpHome(
      tester,
      prefs: {
        'commuterlviv.catalog.tag': 't',
        'commuterlviv.following': _following(),
        'commuterlviv.refresh': true,
      },
      plan: {'t': 0, 'options': []},
      plans: plans,
    );
    await pumpUntil(tester, () => fixes != null);
    fixes!.success({'lat': 49.84, 'lon': 24.03, 'accuracy': 5.0, 't': 0.0});
    await tester.pump();
    await pumpUntil(tester, () => tester.any(find.text(txt.walkHome)));
    expect(plans, isEmpty);

    await tester.pump(const Duration(seconds: 30));
    await pumpUntil(tester, () => plans.isNotEmpty);
    expect(plans, hasLength(1));

    // The next tick finds the fake map's trim timer and whatever it left
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('a route refresh searches from the last kept fix, not a turned-away jump', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_here, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(_here, null));
    MockStreamHandlerEventSink? fixes;
    messenger.setMockStreamHandler(
      _fixes,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          fixes = sink;
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(_fixes, null));
    final plans = <String>[];
    await _pumpHome(
      tester,
      prefs: {
        'commuterlviv.catalog.tag': 't',
        'commuterlviv.following': _following(),
        'commuterlviv.refresh': true,
      },
      plan: {'t': 0, 'options': []},
      plans: plans,
    );
    await pumpUntil(tester, () => fixes != null);
    fixes!.success({'lat': 49.84, 'lon': 24.03, 'accuracy': 5.0, 't': 0.0});
    await tester.pump();
    await pumpUntil(tester, () => tester.any(find.text(txt.walkHome)));

    // A jump of the GPS: kilometres in two seconds, which the follower
    // turns away. The refresh must still search from where it kept the
    // rider, not from the jumped-to point
    fixes!.success({'lat': 49.90, 'lon': 24.03, 'accuracy': 5.0, 't': 2000.0});
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    await pumpUntil(tester, () => plans.isNotEmpty);
    expect(plans.single, contains('from=49.84,24.03'));
    expect(plans.single, isNot(contains('49.9')));

    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('with the setting off, the followed way is not searched', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_here, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(_here, null));
    MockStreamHandlerEventSink? fixes;
    messenger.setMockStreamHandler(
      _fixes,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          fixes = sink;
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(_fixes, null));
    final plans = <String>[];
    await _pumpHome(
      tester,
      prefs: {
        'commuterlviv.catalog.tag': 't',
        'commuterlviv.following': _following(),
      },
      plan: {'t': 0, 'options': []},
      plans: plans,
    );
    await pumpUntil(tester, () => fixes != null);
    fixes!.success({'lat': 49.84, 'lon': 24.03, 'accuracy': 5.0, 't': 0.0});
    await tester.pump();
    await pumpUntil(tester, () => tester.any(find.text(txt.walkHome)));

    await tester.pump(const Duration(seconds: 30));
    await pumpQuiet(tester);
    expect(plans, isEmpty);

    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('a plan that is not broken and not sooner is kept', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_here, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(_here, null));
    MockStreamHandlerEventSink? fixes;
    messenger.setMockStreamHandler(
      _fixes,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          fixes = sink;
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(_fixes, null));
    final plans = <String>[];
    final later = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 7200;
    final held = _following();
    await _pumpHome(
      tester,
      prefs: {
        'commuterlviv.catalog.tag': 't',
        'commuterlviv.following': held,
        'commuterlviv.refresh': true,
      },
      plan: {
        't': 0,
        'options': [
          {
            'dep': later,
            'arr': later,
            'rides': 0,
            'live': false,
            'confidence': 'live',
            'backup': 0,
            'legs': [
              {
                'kind': 'walk',
                'dep': later,
                'arr': later + 600,
                'a': -1,
                'b': -1,
                'pts': [
                  [49.84, 24.03],
                  [49.841, 24.031],
                ],
              },
            ],
          },
        ],
      },
      plans: plans,
    );
    await pumpUntil(tester, () => fixes != null);
    fixes!.success({'lat': 49.84, 'lon': 24.03, 'accuracy': 5.0, 't': 0.0});
    await tester.pump();
    await pumpUntil(tester, () => tester.any(find.text(txt.walkHome)));

    await tester.pump(const Duration(seconds: 30));
    await pumpUntil(tester, () => plans.isNotEmpty);
    expect(find.text(txt.journeyUpdated), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getString(
        'commuterlviv.following',
      ),
      held,
    );

    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('the routes watched when the app was left are watched again, '
      'though no set is active', (tester) async {
    final reported = FlutterError.onError!;
    await _pumpHome(
      tester,
      catalog: _lineCatalog,
      shapes: _lineShapes,
      prefs: {
        'commuterlviv.watched': ['r1'],
      },
    );

    await tester.tap(find.text(txt.lines));
    await tester.pump(_open);

    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await pumpQuiet(tester);
    await _done(tester, reported);
  });

  testWidgets('a route ticked is kept on the device for the next start', (
    tester,
  ) async {
    final reported = FlutterError.onError!;
    await _pumpHome(tester, catalog: _lineCatalog, shapes: _lineShapes);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('commuterlviv.watched'), isEmpty);

    await tester.tap(find.text(txt.lines));
    await tester.pump(_open);
    // watching is the eye beside the badge; the badge itself opens the line
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pump();

    expect(prefs.getStringList('commuterlviv.watched'), ['r1']);
    await pumpQuiet(tester);
    await _done(tester, reported);
  });

  testWidgets('every surface blurring the map shares one backdrop', (
    tester,
  ) async {
    final reported = FlutterError.onError!;
    await _pumpHome(tester);

    final keys = {
      for (final e in find.byType(BackdropFilter).evaluate())
        (e.renderObject! as RenderBackdropFilter).backdropKey,
    };
    expect(find.byType(BackdropFilter), findsAtLeastNWidgets(2));
    expect(keys, hasLength(1));
    expect(keys.single, isNotNull);
    await pumpQuiet(tester);
    await _done(tester, reported);
  });

  testWidgets('a line opened frames the map on it, above its stops', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    await _pumpHome(tester, catalog: _lineCatalog, shapes: _lineShapes);
    final map = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;

    await tester.tap(find.text(txt.lines));
    await tester.pump(_open);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await pumpUntil(tester, () => tester.any(find.text(_lineStop(0))));

    final mapTop = tester.getTopLeft(find.byType(FlutterMap)).dy;
    final panelTop = tester.getTopLeft(find.byType(LinePanel)).dy;
    for (final at in [_lineStopAt(0), _lineStopAt(_lineStops - 1)]) {
      final y = mapTop + map.camera.latLngToScreenOffset(at).dy;
      expect(y, lessThan(panelTop));
    }
    // The map's tile workers fail what they still hold when the map goes
    await pumpQuiet(tester);
    await _done(tester, reported);
  });

  testWidgets('an option opened frames the map on it, above the planner', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    await _pumpHome(tester, places: _ends, catalog: _lineCatalog, plan: _plan);
    final map = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    await tester.tap(find.text(txt.plan));
    await tester.pump(_open);
    for (final (i, end) in _ends.indexed) {
      // The search page slides in from the frame after the tap
      await tester.tap(find.widgetWithIcon(OutlinedButton, Icons.search).at(i));
      await tester.pump();
      await tester.pump(_open);
      await tester.tap(find.text(end.name));
      await tester.pump();
      await tester.pump(_open);
    }
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => tester.any(_optionLength));

    await tester.tap(_optionLength);
    await tester.pump();

    final middle =
        (_lineStopAt(0).longitude + _lineStopAt(_alighting).longitude) / 2;
    expect(map.camera.center.longitude, closeTo(middle, _sameDeg));
    final mapTop = tester.getTopLeft(find.byType(FlutterMap)).dy;
    final plannerTop = tester.getTopLeft(find.byType(JourneyPanel)).dy;
    for (final at in [_lineStopAt(0), _lineStopAt(_alighting)]) {
      final y = mapTop + map.camera.latLngToScreenOffset(at).dy;
      expect(y, lessThan(plannerTop));
    }
    // The map's tile workers fail what they still hold when the map goes
    await pumpQuiet(tester);
    await _done(tester, reported);
  });

  testWidgets('saving a point under a name in use elsewhere asks first, and '
      'a cancel sends nothing', (tester) async {
    final (sent, reported) = await _pumpWithHome(
      tester,
      const LatLng(49.8, 24.0),
    );
    await _saveHeld(tester, 'Home');

    expect(find.text(txt.placeNameTaken), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, txt.cancel));
    await pumpQuiet(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(sent, isEmpty);
    await _done(tester, reported);
  });

  testWidgets('saving a point under a name in use elsewhere replaces that '
      'place once confirmed', (tester) async {
    final (sent, reported) = await _pumpWithHome(
      tester,
      const LatLng(49.8, 24.0),
    );
    await _saveHeld(tester, 'Home');

    await tester.tap(find.widgetWithText(TextButton, txt.replace));
    await pumpUntil(tester, () => sent.isNotEmpty);
    expect(sent.single, [Place(name: 'Home', at: lviv).toJson()]);
    await pumpQuiet(tester);
    await _done(tester, reported);
  });

  testWidgets('saving a place again where it stands neither asks nor says '
      'anything', (tester) async {
    final (sent, reported) = await _pumpWithHome(tester, lviv);
    await _saveHeld(tester, 'Home');

    await pumpUntil(tester, () => sent.isNotEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    expect(sent.single, [Place(name: 'Home', at: lviv).toJson()]);
    await pumpQuiet(tester);
    expect(find.byType(SnackBar), findsNothing);
    await _done(tester, reported);
  });

  testWidgets('a signed-in private home keeps its own local lists', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    await _pumpHome(
      tester,
      catalog: _lineCatalog,
      shapes: _lineShapes,
      username: 'olena',
      prefs: {'commuterlviv.searchMode': 'private'},
    );

    await tester.tap(find.text(txt.lines));
    await tester.pump(_open);
    // Below the centre: the private note pill still covers the row's top
    final chevron = tester.getCenter(find.byIcon(Icons.chevron_right));
    await tester.tapAt(chevron + const Offset(0, 8));
    await pumpUntil(tester, () => tester.any(find.text(_lineStop(0))));
    await tester.tap(find.text(_lineStop(0)));
    await tester.pump();
    await tester.pump(_open);
    await tester.tap(find.byTooltip(txt.pin));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('commuterlviv.local.sets.olena'), contains('s0'));
    expect(prefs.getString('commuterlviv.local.sets'), isNull);
    await pumpQuiet(tester);
    await _done(tester, reported);
  });

  testWidgets('a guest home asks for no account, and keeps a pin on the '
      'device', (tester) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    final reported = FlutterError.onError!;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
    };
    final hits = <String>[];
    await _pumpHome(
      tester,
      catalog: _lineCatalog,
      shapes: _lineShapes,
      hits: hits,
      username: null,
    );

    bool account(String hit) =>
        hit.endsWith('/api/me') ||
        hit.endsWith('/api/sets') ||
        hit.endsWith('/api/pins') ||
        hit.endsWith('/api/places');
    expect(hits.where(account), isEmpty);

    // Pin the line's first stop, through its card
    await tester.tap(find.text(txt.lines));
    await tester.pump(_open);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await pumpUntil(tester, () => tester.any(find.text(_lineStop(0))));
    await tester.tap(find.text(_lineStop(0)));
    await tester.pump();
    await tester.pump(_open);
    await tester.tap(find.byTooltip(txt.pin));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('commuterlviv.local.sets'), contains('s0'));
    expect(hits.where(account), isEmpty);
    await pumpQuiet(tester);
    await _done(tester, reported);
  });
}

/// The home screen in English, of one place, "Home", at [at]; the lists of
/// places it writes, and the error handler to put back in [_done]. The test
/// font overflows the tab bar, which is let pass until then.
Future<(List<Object?>, void Function(FlutterErrorDetails))> _pumpWithHome(
  WidgetTester tester,
  LatLng at,
) async {
  useLang(Lang.en);
  addTearDown(() => useLang(Lang.uk));
  final reported = FlutterError.onError!;
  FlutterError.onError = (e) {
    if (!e.exceptionAsString().contains('RenderFlex overflowed')) reported(e);
  };
  final sent = <Object?>[];
  await _pumpHome(
    tester,
    places: [Place(name: 'Home', at: at)],
    sent: sent,
  );
  return (sent, reported);
}

/// Saves [lviv] under [name] from the sheet a long press opens there.
Future<void> _saveHeld(WidgetTester tester, String name) async {
  // Held through the map's own callback: the floating chrome covers much
  // of the test surface
  tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onLongPress!(
    const TapPosition(Offset.zero, null),
    lviv,
  );
  await tester.pump();
  await tester.pump(_open);
  await tester.tap(find.text(txt.savePlaceAs));
  await tester.pump();
  await tester.enterText(find.byType(TextField), name);
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, txt.saveHere));
  await tester.pump();
  await tester.pump(_open);
}

/// Past the map's first cache trim, which outlives the test otherwise, with
/// the error handler [reported] put back.
Future<void> _done(
  WidgetTester tester,
  void Function(FlutterErrorDetails) reported,
) async {
  await tester.pump(_firstTrim);
  FlutterError.onError = reported;
}

const _noCatalog = <String, Object?>{'routes': [], 'stops': []};
const _noShapes = <String, Object?>{'routes': []};

/// How many stops the one line calls at: as many as a short city line, so its
/// panel is as tall as it gets
const _lineStops = 12;

String _lineStop(int i) => 'Stop $i';

/// Where the line's stop [i] stands: a step east of the one before, from the
/// west edge of the map's first view
LatLng _lineStopAt(int i) => LatLng(
  lviv.latitude,
  lviv.longitude + (i - (_lineStops - 1) / 2) * _lineStep,
);

/// Between two of the line's stops, in degrees of longitude: about 330 m. The
/// line then spans the map's first view, so framing it renders no new tiles,
/// which would still be rendering when the test ends
const _lineStep = 0.0045;

/// One bus line, along a street of [_lineStops] stops.
final _lineCatalog = <String, Object?>{
  'routes': [
    {
      'id': 'r1',
      'short': '1',
      'long': '${_lineStop(0)} - ${_lineStop(_lineStops - 1)}',
      'type': 'bus',
    },
  ],
  'stops': [
    for (var i = 0; i < _lineStops; i++)
      {
        'id': 's$i',
        'name': _lineStop(i),
        'code': '$i',
        'lat': _lineStopAt(i).latitude,
        'lon': _lineStopAt(i).longitude,
        'routes': [0],
      },
  ],
};

final _lineShapes = <String, Object?>{
  'routes': [
    {
      'lines': [
        {
          'dir': 0,
          'pts': [
            for (var i = 0; i < _lineStops; i++)
              [_lineStopAt(i).latitude, _lineStopAt(i).longitude],
          ],
          'stops': [for (var i = 0; i < _lineStops; i++) i],
        },
      ],
    },
  ],
};

/// Where [_plan]'s ride gets off: a stop short of the line's end, so the
/// option lies a little west of the map's first view, at about its zoom.
/// Framing it then renders no new tiles, which would still be rendering when
/// the test ends
const _alighting = _lineStops - 2;

/// About 7 m of longitude here, against the option's 3.3 km
const _sameDeg = 1e-4;

/// Two places to plan between, by the line's first stop and [_alighting]
final _ends = [
  Place(name: 'Home', at: _lineStopAt(0)),
  Place(name: 'Work', at: _lineStopAt(_alighting)),
];

/// One option, riding the line to [_alighting], 12 minutes door to door
final _plan = <String, Object?>{
  't': 0,
  'report': 'r1',
  'options': [
    {
      'dep': 0,
      'arr': 720,
      'rides': 1,
      'live': true,
      'confidence': 'live',
      'legs': [
        {'kind': 'walk', 'dep': 0, 'arr': 60, 'a': -1, 'b': 0},
        {
          'kind': 'ride',
          'dep': 60,
          'arr': 660,
          'a': 0,
          'b': _alighting,
          'route': 0,
          'live': true,
          'confidence': 'live',
        },
        {'kind': 'walk', 'dep': 660, 'arr': 720, 'a': _alighting, 'b': -1},
      ],
    },
  ],
};

/// The length of [_plan]'s option, as its summary reads in the language set
Finder get _optionLength => find.text(txt.minutes(12));
