import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/eta.dart';
import 'package:commuterlviv/src/hurry_pill.dart';
import 'package:commuterlviv/src/end_field.dart' show EndField;
import 'package:commuterlviv/src/journey_option.dart';
import 'package:commuterlviv/src/journey_panel.dart';
import 'package:commuterlviv/src/leave.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/planner.dart';
import 'package:commuterlviv/src/route_badge.dart';
import 'package:commuterlviv/src/strings.dart';

import 'real_server.dart';

Future<Api> pump(
  WidgetTester tester, {
  End? picking,
  void Function(End? which)? onPick,
  Map<String, Object> prefs = const {},
  String? server,
  Catalog catalog = const Catalog(
    routes: [],
    stops: [],
    index: {},
    stopIndex: {},
  ),
  LatLng? from,
  Aboard? aboard,
  LatLng? to,
  Map<LatLng, String> named = const {},
  void Function(Journey? journey)? onShow,
  void Function(int stop)? onStop,
  void Function(int route)? onLine,
  bool ask = false,
  int? leaveAt,
  VoidCallback? onAsked,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  FlutterSecureStorage.setMockInitialValues({});
  final api = await Api.open();
  if (server != null) await api.setBase(server);
  api.leave.hold(leaveAt);
  var folded = false;
  var asking = ask;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => JourneyPanel(
            api: api,
            planner: ServerPlanner(api),
            catalog: catalog,
            from: from,
            aboard: aboard,
            to: to,
            picking: picking,
            onPick: onPick ?? (_) {},
            folded: folded,
            onFold: (to) => setState(() => folded = to),
            onSwap: () {},
            onHere: (_) {},
            onStop: onStop ?? (_) {},
            onLine: onLine ?? (_) {},
            places: const [],
            named: named,
            onSave: (_, _) {},
            onPlace: (_, _) {},
            onShow: onShow ?? (_) {},
            onFollow: (_) {},
            ask: asking,
            onAsked: () => setState(() {
              asking = false;
              onAsked?.call();
            }),
          ),
        ),
      ),
    ),
  );
  return api;
}

/// A walk of 45 m north: hurried to a ride leaving 60 s after it sets off, with
/// half a minute to spare, it takes 5.4 km/h
const _walk45m = [
  [49.84, 24.03],
  [49.84 + 45 / 111195, 24.03],
];

const _twoLines = Catalog(
  routes: [
    TransitRoute(id: 'r8', short: '8', long: 'A to B', type: 'tram'),
    TransitRoute(id: 'r3', short: '3', long: 'C to D', type: 'tram'),
  ],
  stops: [
    Stop(id: 's0', name: 'Home stop', code: '0', lat: 0, lon: 0, routes: []),
    Stop(id: 's1', name: 'Work stop', code: '1', lat: 0, lon: 0, routes: []),
  ],
  index: {'r8': 0, 'r3': 1},
  stopIndex: {},
);

Map<String, Object> _ride(
  int route,
  int dep, {
  int? arr,
  List<Object> backups = const [],
  String confidence = 'live',
}) => {
  'kind': 'ride',
  'dep': dep,
  'arr': arr ?? dep + 600,
  'a': 0,
  'b': 1,
  'route': route,
  'live': true,
  'confidence': confidence,
  'backups': backups,
};

Map<String, Object> _journey(
  Map<String, Object> ride, {
  int backup = 0,
  bool hurry = false,
  List<List<double>> walk = const [],
}) => {
  'dep': 0,
  'hurry': hurry,
  'arr': (ride['arr']! as int) + 60,
  'rides': 1,
  'live': true,
  'confidence': 'live',
  'backup': backup,
  'legs': [
    {'kind': 'walk', 'dep': 0, 'arr': 60, 'a': -1, 'b': 0, 'pts': walk},
    ride,
    {
      'kind': 'walk',
      'dep': ride['arr']!,
      'arr': (ride['arr']! as int) + 60,
      'a': 1,
      'b': -1,
    },
  ],
};

/// Answers a search with one option, riding [route] after [wait] seconds at the
/// stop, backed by a ride that is no option of its own, and that ride's way
/// when asked for it, noting the asks.
Future<HttpServer> _serve(
  List<Uri> asked, {
  int route = 0,
  String confidence = 'live',
  int wait = 0,
  bool failLater = false,
  bool walkOnly = false,
  bool nothing = false,
  Future<void> Function()? holdFirst,
  Future<void> Function()? holdSecond,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final later = _ride(1, 900);
  server.listen((req) async {
    asked.add(req.uri);
    if (failLater && asked.length > 1) {
      req.response
        ..persistentConnection = false
        ..statusCode = 500
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'error': 'no plan'}))
        ..close();
      return;
    }
    if (holdFirst != null && asked.length == 1) await holdFirst();
    if (holdSecond != null && asked.length == 2) await holdSecond();
    final body = switch (req.uri.path) {
      '/api/plan' => {
        't': 0,
        'report': 'r1',
        'options': [
          if (nothing)
            ...[]
          else if (walkOnly)
            {
              'dep': 0,
              'arr': 3060,
              'rides': 0,
              'live': false,
              'confidence': 'live',
              'backup': 0,
              'legs': [
                {'kind': 'walk', 'dep': 0, 'arr': 3060, 'a': -1, 'b': -1},
              ],
            }
          else
            _journey(
              _ride(
                route,
                60 + wait,
                arr: 660,
                confidence: confidence,
                backups: [
                  {
                    'rides': [later],
                    'arr': 1560,
                    'walk': 120,
                    'option': -1,
                  },
                ],
              ),
              backup: 1,
              hurry: true,
              walk: _walk45m,
            ),
        ],
      },
      _ => _journey(later),
    };
    // A kept connection's idle timer would outlive the test's fake clock
    req.response
      ..persistentConnection = false
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body))
      ..close();
  });
  return server;
}

/// The length of the one option [_serve] answers: it leaves at 0 and is at the
/// door 12 minutes later
final _length = find.text(txt.minutes(12));

/// The smallest target a finger hits reliably, as Material sizes it
const _tapPx = kMinInteractiveDimension;

/// Scrolls [target] into the panel's view, taps it, and lets what it opens settle
Future<void> _tapOn(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// The option's card, while [_serve]'s one option is listed
final _card = find.ancestor(of: _length, matching: find.byType(Card));

/// Where on the option's card something does something when tapped
List<Rect> _targets(WidgetTester tester) => [
  for (final target
      in find
          .descendant(
            of: find.ancestor(of: _length, matching: find.byType(Card)),
            matching: find.byWidgetPredicate(
              (w) =>
                  (w is InkWell && w.onTap != null) ||
                  (w is ButtonStyleButton && w.onPressed != null),
            ),
          )
          .evaluate())
    tester.getRect(find.byWidget(target.widget)),
];

void main() {
  testWidgets('the depart chip leaves at now until a time is picked', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text(txt.departAt), findsOneWidget);
    expect(find.text(txt.now), findsOneWidget);

    await tester.tap(find.text(txt.now));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
  });

  testWidgets('the day chip leaves today until a day is picked', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text(txt.today));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('the day and time chips are the same shape as the ends', (
    tester,
  ) async {
    await pump(tester);

    ShapeBorder? drawn(Finder of) => tester
        .widget<Material>(
          find.descendant(of: of, matching: find.byType(Material)).first,
        )
        .shape;
    expect(drawn(find.byType(OutlinedButton).first), isA<StadiumBorder>());
    expect(drawn(find.byType(ActionChip)), isA<StadiumBorder>());
    expect(drawn(find.byType(InputChip)), isA<StadiumBorder>());
  });

  testWidgets('a search walks at the usual speed, stepped and kept', (
    tester,
  ) async {
    await pump(tester, prefs: {'commuterlviv.walk': 7.5});
    // The pace lives in the Filters card now, with the other kept settings
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pump();
    expect(find.text(txt.kmh(7.5)), findsOneWidget);

    await tester.tap(find.byTooltip(txt.faster));
    await tester.pump();
    expect(find.text(txt.kmh(8)), findsOneWidget);
    final faster = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.add),
    );
    expect(faster.onPressed, isNull);
    // The planner's pace is the setting's pace: stepped once, kept
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('commuterlviv.walk'), 8);
  });

  testWidgets('a usual speed out of range is the service\'s own', (
    tester,
  ) async {
    await pump(tester, prefs: {'commuterlviv.walk': 30.0});
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pump();
    expect(find.text(txt.kmh(walkKmh.usual)), findsOneWidget);
  });

  testWidgets('a leave time is now again after long out of sight', (
    tester,
  ) async {
    final at = DateTime.now().add(const Duration(days: 1));
    final api = await pump(tester, leaveAt: at.millisecondsSinceEpoch ~/ 1000);
    final clock = find.text(clockTime(at.millisecondsSinceEpoch ~/ 1000));
    void go(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];

    go([...away, ...back]);
    await tester.pump();
    expect(clock, findsOneWidget);

    // The notification shade does not put the planner out of sight, so no
    // time away is counted from it
    go([AppLifecycleState.inactive]);
    expect(api.leave.back(DateTime.now().add(HeldLeave.awayFor)), isFalse);
    go([AppLifecycleState.resumed]);
    await tester.pump();
    expect(clock, findsOneWidget);

    go(away);
    api.leave.leftAt(DateTime.now().subtract(HeldLeave.awayFor));
    go(back);
    await tester.pump();
    expect(clock, findsNothing);
    expect(find.text(txt.now), findsOneWidget);
  });

  testWidgets('a walk alone with the timetable off warns, and turns it on only '
      'when asked', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(
      () => _serve(asked, walkOnly: true),
    ))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      prefs: {'commuterlviv.timetable': false},
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => tester.any(find.text(txt.offNoRide)));
    expect(asked.single.queryParameters['timetable'], '0');

    await tester.tap(find.widgetWithText(TextButton, txt.useTimetable));
    await pumpUntil(tester, () => asked.length > 1);
    expect(asked.last.queryParameters['timetable'], isNot('0'));
    // The timetable has no ride either, which the rider is told
    await pumpUntil(tester, () => tester.any(find.text(txt.onNoRide)));
    expect(find.text(txt.offNoRide), findsNothing);
  });

  testWidgets('nothing found with the timetable off is said in little room, '
      'and not while a search runs', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final gate = Completer<void>();
    final server = (await tester.runAsync(
      () => _serve(asked, nothing: true, holdFirst: () => gate.future),
    ))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      prefs: {
        'commuterlviv.timetable': false,
        'commuterlviv.avoid': ['tram'],
      },
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    final before = tester.getSize(find.byType(JourneyPanel)).height;
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);
    final note = find.textContaining(txt.offNoRide);
    expect(note, findsNothing);
    gate.complete();
    await pumpUntil(tester, () => tester.any(note));

    // The types left out may be why, so they are named
    final trams = txt.leftOut(txt.kinds['tram']!);
    expect(find.text('${txt.offNoRide}. $trams'), findsOneWidget);
    expect(find.text(txt.noJourney), findsNothing);
    final grown = tester.getSize(find.byType(JourneyPanel)).height - before;
    expect(grown, lessThan(3 * kMinInteractiveDimension));
  });

  testWidgets('a search repeated hides the warning and moves no option', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final gate = Completer<void>();
    final server = (await tester.runAsync(
      () => _serve(asked, walkOnly: true, holdSecond: () => gate.future),
    ))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      prefs: {'commuterlviv.timetable': false},
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    final button = find.widgetWithText(TextButton, txt.useTimetable);
    await pumpUntil(tester, () => tester.any(button));
    final option = find.byType(JourneyOption);
    final before = tester.getRect(option);

    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.length == 2);
    expect(button.hitTestable(), findsNothing);
    expect(tester.getRect(option), before);

    gate.complete();
    await pumpUntil(tester, () => tester.any(button.hitTestable()));
    expect(tester.getRect(option), before);
  });

  testWidgets('a leave time that passed meanwhile is searched as now', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    final api = await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      leaveAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 5,
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    expect(find.text(txt.now), findsNothing);
    // The panel reads the wall clock, which a test's fake one does not move
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 6)));
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);

    expect(asked.single.queryParameters['at'], isNull);
    expect(api.leave.open(DateTime.fromMillisecondsSinceEpoch(0)), isNull);
  });

  testWidgets('leaving later than vehicles are tracked, the warning says so', (
    tester,
  ) async {
    allowRealHttp();
    final server = (await tester.runAsync(() => _serve([], walkOnly: true)))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      prefs: {'commuterlviv.timetable': false},
      leaveAt:
          DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/
          1000,
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => tester.any(find.text(txt.offTooFar)));
    expect(find.text(txt.offNoRide), findsNothing);
  });

  testWidgets('a hurrying speed is sent once set, and flags an option', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      prefs: {'commuterlviv.hurry': 9.0},
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );

    await tester.tap(find.text(txt.findJourney));
    final pill = find.widgetWithText(HurryPill, txt.hurryAt(txt.kmh(5.5)));
    await pumpUntil(tester, () => tester.any(pill));

    expect(asked.single.queryParameters['hurry'], '9.0');
    expect(pill, findsOneWidget);
  });

  testWidgets('a type left out in the order menu is sent, and searched again', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);
    expect(asked.single.queryParameters['avoid'], isNull);

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    // The chip takes the tap as a whole, not through its label
    await tester.tap(find.widgetWithText(FilterChip, txt.kinds['tram']!));
    await pumpUntil(tester, () => asked.length == 2);

    expect(asked.last.queryParameters['avoid'], 'tram');
  });

  testWidgets('turning the timetable off in the order menu searches again '
      'without it', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);
    expect(asked.single.queryParameters['timetable'], isNull);

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text(txt.useTimetable));
    await pumpUntil(tester, () => asked.length == 2);

    expect(asked.last.queryParameters['timetable'], '0');
  });

  testWidgets('a failed re-search after turning the timetable off clears '
      'the shown options', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(
      () => _serve(asked, failLater: true),
    ))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text(txt.useTimetable));
    await pumpUntil(tester, () => asked.length == 2);
    await pumpUntil(tester, () => _length.evaluate().isEmpty);

    expect(find.text('no plan'), findsOneWidget);
  });

  testWidgets('a timetable answer landing after the toggle is dropped', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final gate = Completer<void>();
    final server = (await tester.runAsync(
      () => _serve(asked, holdFirst: () => gate.future),
    ))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);

    // Turn the timetable off while the first search is still in flight: it
    // asks again at once, and the first answer must not overwrite the second
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text(txt.useTimetable));
    await pumpUntil(tester, () => asked.length == 2);
    expect(asked.last.queryParameters['timetable'], '0');

    await tester.runAsync(() async => gate.complete());
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    expect(asked.length, 2);
    expect(_length, findsOneWidget);
  });

  testWidgets('changing an end mid-search drops the answer and ends the '
      'busy state', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final gate = Completer<void>();
    final server = (await tester.runAsync(
      () => _serve(asked, holdFirst: () => gate.future),
    ))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);
    expect(find.text(txt.searching), findsOneWidget);

    // A new destination: the held answer is for the old ends, and no new
    // search is asked for, so busy must end with the invalidation
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.82, 24.06),
    );
    expect(find.text(txt.searching), findsNothing);
    expect(find.text(txt.findJourney), findsOneWidget);

    await tester.runAsync(() async => gate.complete());
    await tester.pumpAndSettle();

    expect(_length, findsNothing);
    expect(asked.length, 1);
  });

  testWidgets('close options are asked for only once turned on', (
    tester,
  ) async {
    allowRealHttp();
    Future<Uri> searched({required bool close}) async {
      final asked = <Uri>[];
      final server = (await tester.runAsync(() => _serve(asked)))!;
      addTearDown(() => server.close(force: true));
      await pump(
        tester,
        prefs: {'commuterlviv.close': close},
        server: 'http://${server.address.host}:${server.port}',
        catalog: _twoLines,
        from: const LatLng(49.84, 24.03),
        to: const LatLng(49.81, 24.05),
      );
      await tester.tap(find.text(txt.findJourney));
      await pumpUntil(tester, () => asked.isNotEmpty);
      return asked.single;
    }

    expect((await searched(close: false)).queryParameters['close'], isNull);
    expect((await searched(close: true)).queryParameters['close'], '1');
  });

  testWidgets('an end chosen outside the panel reads by its name there', (
    tester,
  ) async {
    const rynok = LatLng(49.8419, 24.0315);
    await pump(tester, to: rynok, named: {rynok: 'Rynok'});

    expect(find.text('Rynok'), findsOneWidget);
    expect(find.textContaining('49.8419'), findsNothing);
  });

  testWidgets('an end nothing names reads by the stop near it', (tester) async {
    const stop = Stop(
      id: 's0',
      name: 'Rynok',
      code: '',
      lat: 49.8419,
      lon: 24.0315,
      routes: [],
    );
    await pump(
      tester,
      catalog: const Catalog(
        routes: [],
        stops: [stop],
        index: {},
        stopIndex: {},
      ),
      to: const LatLng(49.8429, 24.0315),
    );

    expect(find.text(txt.nearStop('Rynok')), findsOneWidget);
  });

  testWidgets('an end offers where I am and the map before a search', (
    tester,
  ) async {
    End? picked;
    await pump(tester, onPick: (end) => picked = end);

    final toField = find.ancestor(
      of: find.text(txt.to),
      matching: find.byType(EndField),
    );
    await tester.tap(
      find.descendant(of: toField, matching: find.byType(OutlinedButton)),
    );
    await tester.pumpAndSettle();
    expect(find.text(txt.useHere), findsOneWidget);
    expect(find.text(txt.noPlaces), findsOneWidget);

    await tester.tap(find.text(txt.chooseOnMap));
    await tester.pumpAndSettle();
    expect(picked, End.to);
  });

  testWidgets('hiding the panel folds it to a strip that opens it again', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.byTooltip(txt.hidePanel));
    await tester.pump();
    expect(find.text(txt.findJourney), findsNothing);

    await tester.tap(find.byTooltip(txt.showPanel));
    await tester.pump();
    expect(find.text(txt.findJourney), findsOneWidget);
  });

  testWidgets('picking an end on the map folds the panel out of the way', (
    tester,
  ) async {
    await pump(tester, picking: End.from);
    expect(find.text(txt.findJourney), findsNothing);
    expect(find.text(txt.tapMap), findsOneWidget);
  });

  test('a leg reads the line it is drawn along', () {
    final leg = Leg.fromJson({
      'kind': 'walk',
      'dep': 0,
      'arr': 60,
      'a': -1,
      'b': 3,
      'pts': [
        [49.8, 24.0],
        [49.81, 24.01],
      ],
    });
    expect(leg.pts.map((p) => (p.latitude, p.longitude)), [
      (49.8, 24.0),
      (49.81, 24.01),
    ]);
  });

  test('an arrival says whether it waits on the timetable', () {
    final at = {'route': 1, 'veh': 2, 't': 3};
    expect(Arrival.fromJson(at).planned, isFalse);
    expect(Arrival.fromJson({...at, 'planned': true}).planned, isTrue);
  });

  test('a ride reads what it rests on, an unknown word as the timetable', () {
    expect(confidenceOf(null), Confidence.live);
    expect(confidenceOf('terminus'), Confidence.terminus);
    expect(confidenceOf('quiet'), Confidence.quiet);
    expect(confidenceOf('something newer'), Confidence.schedule);
  });

  test('only a ride resting on more than a tracked vehicle says so', () {
    expect(legNote(Confidence.live), isNull);
    expect(legNote(Confidence.terminus)?.$1, txt.terminusPart);
    expect(legNote(Confidence.schedule)?.$1, txt.schedulePart);
    expect(legNote(Confidence.quiet)?.$1, txt.quietPart);
  });

  test('a ride reads its backups, and an older service has none', () {
    const ride = {'kind': 'ride', 'dep': 0, 'arr': 60, 'a': 1, 'b': 2};
    expect(Leg.fromJson(ride).backups, isEmpty);
    final leg = Leg.fromJson({
      ...ride,
      'backups': [
        {
          'rides': [
            {
              'route': 4,
              'dep': 120,
              'arr': 300,
              'a': 1,
              'b': 3,
              'live': true,
              'planned': false,
            },
            {
              'route': 5,
              'dep': 400,
              'arr': 600,
              'a': 3,
              'b': 2,
              'live': false,
              'planned': true,
            },
          ],
          'arr': 700,
          'walk': 90,
          'option': 2,
        },
      ],
    });
    final backup = leg.backups.single;
    expect(backup.rides.map((r) => (r.route, r.dep, r.a, r.b, r.live)), [
      (4, 120, 1, 3, true),
      (5, 400, 3, 2, false),
    ]);
    expect(backup.arr, 700);
    expect(backup.walk, 90);
    expect(backup.planned, [false, true]);
    expect(backup.option, 2);
    expect(const Backup(rides: [], arr: 0).option, -1);
  });

  test('backups shortlist the best by what is preferred and by the rest', () {
    Leg ride(int dep, {bool live = true}) =>
        Leg(kind: 'ride', dep: dep, arr: dep, a: 0, b: 0, live: live);
    Backup way(int dep, int arr, int rides, int walk, [bool planned = false]) =>
        Backup(
          rides: [for (var i = 0; i < rides; i++) ride(dep)],
          arr: arr,
          walk: walk,
          planned: [planned, for (var i = 1; i < rides; i++) false],
        );
    final soonest = way(100, 900, 2, 60);
    final direct = way(200, 1000, 1, 300);
    final dry = way(300, 1100, 2, 0);
    final mine = way(400, 800, 1, 120, true);
    final late = way(500, 1200, 1, 60);
    final all = [soonest, direct, dry, mine, late];
    // The best by fewest changes, by walking and by not riding the plan's
    // vehicles, then the next by fewest changes, kept in the order they leave
    expect(Prefer.changes.shortlist(all), [soonest, dry, mine, late]);
    expect(Prefer.fastest.shortlist(all, n: 2), [dry, mine]);
    expect(Prefer.reliable.shortlist(all, n: 1), [soonest]);
    expect(Prefer.walk.shortlist(all, n: 9), all);
  });

  /// Searches against [_serve], with the one option it answers not yet picked
  Future<List<Journey?>> searched(
    WidgetTester tester, {
    String confidence = 'live',
    int wait = 0,
    void Function(int stop)? onStop,
    void Function(int route)? onLine,
  }) async {
    allowRealHttp();
    final server = (await tester.runAsync(
      () => _serve([], confidence: confidence, wait: wait),
    ))!;
    addTearDown(() => server.close(force: true));
    final shown = <Journey?>[];
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
      onShow: shown.add,
      onStop: onStop,
      onLine: onLine,
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);
    expect(shown.whereType<Journey>(), isEmpty);
    return shown;
  }

  /// Taps the option's length, which picks it or folds it again
  Future<void> toggle(WidgetTester tester) => _tapOn(tester, _length);

  testWidgets('an unpicked option picks from wherever it is tapped, and its '
      'summary folds it again', (tester) async {
    final shown = await searched(tester, confidence: 'terminus');
    Finder expandedIs(bool open) => find.descendant(
      of: _card,
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.expanded == open,
      ),
    );

    for (final spot in [
      find.byType(HurryPill),
      find.text(txt.terminusPart),
      find.text(txt.backupCount(1)),
    ]) {
      expect(_targets(tester), hasLength(1));
      expect(expandedIs(false), findsOneWidget);
      await _tapOn(tester, spot);
      expect(shown.last, isNotNull);
      expect(expandedIs(true), findsOneWidget);

      await toggle(tester);
      expect(shown.last, isNull);
    }
  });

  testWidgets('a picked option says its notes and hurry in place, with no '
      'info to tap', (tester) async {
    await searched(tester, confidence: 'terminus');
    expect(find.text(txt.terminusWhy), findsNothing);
    expect(find.textContaining(txt.hurryHint), findsNothing);

    await toggle(tester);

    expect(find.text(txt.terminusWhy), findsOneWidget);
    expect(find.textContaining(txt.hurryHint), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('every target on a picked option is big enough to tap', (
    tester,
  ) async {
    await searched(tester, confidence: 'terminus');
    await toggle(tester);

    final small = [
      for (final target in _targets(tester))
        if (target.shortestSide < _tapPx) target,
    ];

    expect(small, isEmpty);
    // the summary, the two stops, the line and the backups
    expect(_targets(tester).toSet(), hasLength(5));
  });

  testWidgets('an option tells the minutes waited at the stop apart from the '
      'minutes ridden, folded and picked', (tester) async {
    await searched(tester, wait: 180);
    Finder onCard(Finder f) => find.descendant(of: _card, matching: f);
    Finder tip(String message) => onCard(
      find.byWidgetPredicate((w) => w is Tooltip && w.message == message),
    );

    expect(tip(txt.waitLeg(3)), findsOneWidget);
    expect(tip(txt.rideLeg(7)), findsOneWidget);

    await toggle(tester);
    expect(onCard(find.text(txt.wait)), findsOneWidget);
    // The strip and the opened breakdown both say the wait, in minutes
    expect(onCard(find.text(txt.minutes(3))), findsNWidgets(2));
    expect(onCard(find.text(txt.rideLeg(7))), findsOneWidget);
  });

  testWidgets('a ride boarded as the walk reaches the stop says no wait', (
    tester,
  ) async {
    await searched(tester);
    await toggle(tester);

    expect(
      find.descendant(of: _card, matching: find.text(txt.wait)),
      findsNothing,
    );
    expect(
      find.descendant(of: _card, matching: find.byIcon(Icons.schedule)),
      findsNothing,
    );
  });

  testWidgets(
    "a picked option's line opens from its badge, marked with a map",
    (tester) async {
      final lines = <int>[];
      await searched(tester, onLine: lines.add);
      final map = find.byIcon(Icons.map_outlined);
      expect(map, findsNothing);

      await toggle(tester);
      expect(map, findsOneWidget);
      await _tapOn(tester, map);

      expect(lines, [0]);
    },
  );

  testWidgets("a picked option's stop opens from its row, by its chevron", (
    tester,
  ) async {
    final stops = <int>[];
    await searched(tester, onStop: stops.add);
    await toggle(tester);
    final row = find.ancestor(
      of: find.text('Work stop'),
      matching: find.byType(InkWell),
    );
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.chevron_right)),
      findsOneWidget,
    );

    await _tapOn(tester, find.text('Work stop'));

    expect(stops, [1]);
  });

  testWidgets('a backup that is no option is fetched and drawn as one', (
    tester,
  ) async {
    // The test binding answers every request 400 unless let through
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    final shown = <Journey?>[];
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
      onShow: shown.add,
    );

    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);
    await _tapOn(tester, _length);
    expect(find.byType(AlertDialog), findsNothing);
    await _tapOn(tester, find.widgetWithText(TextButton, txt.backupCount(1)));
    await tester.tap(find.byTooltip(txt.showJourney).last);
    await pumpUntil(tester, () => find.byType(AlertDialog).evaluate().isEmpty);

    expect(asked.last.path, '/api/backup');
    expect(asked.last.queryParameters, {
      'report': 'r1',
      'option': '0',
      'leg': '1',
      'backup': '0',
    });
    expect(shown.last?.legs[1].route, 1);
    expect(shown.last?.legs[1].dep, 900);
    expect(find.text(txt.findJourney), findsNothing);
  });

  testWidgets('a ride on a line the catalog lacks is shown without its badge', (
    tester,
  ) async {
    allowRealHttp();
    final server = (await tester.runAsync(() => _serve([], route: -1)))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );

    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => _length.evaluate().isNotEmpty);
    await _tapOn(tester, _length);
    await _tapOn(tester, find.widgetWithText(TextButton, txt.backupCount(1)));

    // the backup rides line 3; the planned ride's line is unknown
    expect(find.widgetWithText(RouteBadge, '3'), findsWidgets);
    expect(find.widgetWithText(RouteBadge, '8'), findsNothing);
  });

  testWidgets('on board, a search sends the vehicle alone and leaves now', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      aboard: const Aboard(12, 1),
      to: const LatLng(49.81, 24.05),
    );

    expect(find.text(txt.aboard), findsOneWidget);
    expect(find.text(txt.now), findsNothing);
    final swap = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.swap_vert),
    );
    expect(swap.onPressed, isNull);

    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);

    expect(asked.single.path, '/api/plan');
    expect(asked.single.queryParameters.keys.toSet(), {'veh', 'to', 'speed'});
    expect(asked.single.queryParameters['veh'], '12');
  });

  testWidgets('a search asked for runs once, as soon as both ends are set', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    var told = 0;
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    Future<void> ask(LatLng? to) => pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      aboard: const Aboard(12, 1),
      to: to,
      ask: true,
      onAsked: () => told++,
    );

    await ask(null);
    await pumpQuiet(tester);
    expect(asked, isEmpty);
    expect(told, 0);

    await ask(const LatLng(49.81, 24.05));
    await pumpUntil(tester, () => asked.isNotEmpty);
    await pumpQuiet(tester);

    expect(asked.single.path, '/api/plan');
    expect(told, 1);
  });
}
