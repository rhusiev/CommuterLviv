import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/eta.dart';
import 'package:commuterlviv/src/here.dart';
import 'package:commuterlviv/src/lines_tab.dart';
import 'package:commuterlviv/src/live.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/route_badge.dart';
import 'package:commuterlviv/src/route_chip.dart';
import 'package:commuterlviv/src/search_field.dart';
import 'package:commuterlviv/src/sheets.dart' show SaveSet;
import 'package:commuterlviv/src/strings.dart';
import 'package:commuterlviv/src/toast.dart' show toastFor;

import 'real_server.dart';

/// A typical phone's width in logical pixels
const _phone = Size(411, 914);

/// A chip's tooltip is shown on a long press and wins the gesture arena, so a
/// tooltip here would stop the line ever opening.
const _catalog = Catalog(
  routes: [TransitRoute(id: 'r48', short: '48', long: 'A to B', type: 'bus')],
  stops: [],
  index: {'r48': 0},
  stopIndex: {},
);

/// A bus and a tram, for the grouping under vehicle types; only the bus calls
/// near [_atLat], [_atLon]
const _atLat = 49.84;
const _atLon = 24.03;
const _mixed = Catalog(
  routes: [
    TransitRoute(id: 'b1', short: 'А01', long: 'A to B', type: 'bus'),
    TransitRoute(id: 't1', short: 'Т01', long: 'C to D', type: 'tram'),
  ],
  stops: [
    Stop(id: 'a', name: 'A', code: '', lat: _atLat, lon: _atLon, routes: [0]),
    Stop(id: 'c', name: 'C', code: '', lat: 49.9, lon: 24.1, routes: [1]),
  ],
  index: {'b1': 0, 't1': 1},
  stopIndex: {'a': 0, 'c': 1},
);

/// The grid's chip for route [id]; a badge drops the letter of the number
Finder _chip(String id) => find.ancestor(
  of: find.byWidgetPredicate((w) => w is RouteBadge && w.route.id == id),
  matching: find.byType(RouteChip),
);

/// A `Here` whose platform side says yes and hands out fixes through the sink.
({Here here, MockStreamHandlerEventSink? Function() sink}) _here(
  WidgetTester tester,
) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('nl.r1a.commuterlviv/here'),
    (_) async => true,
  );
  MockStreamHandlerEventSink? sink;
  messenger.setMockStreamHandler(
    const EventChannel('nl.r1a.commuterlviv/here/fixes'),
    MockStreamHandler.inline(
      onListen: (_, events) {
        sink = events;
      },
    ),
  );
  return (here: Here(onFirstFix: (_) {}), sink: () => sink);
}

/// The tab over [catalog] with [sets], opening a line with [onOpen]. The sets
/// it is told of are handed back to it, as the home screen does.
Future<void> _pump(
  WidgetTester tester, {
  Catalog catalog = _catalog,
  Sets? sets,
  Set<int> picked = const {},
  List<String> recent = const [],
  String? server,
  Here? here,
  void Function(int route)? onOpen,
  void Function(int route)? onToggle,
  void Function(RouteSet? set, Iterable<int> routes)? onActivated,
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final api = (await tester.runAsync(Api.open))!;
  if (server != null) await tester.runAsync(() => api.setBase(server));
  var held = sets;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => LinesTab(
            api: api,
            catalog: catalog,
            sets: held,
            picked: picked,
            onToggle: onToggle ?? (_) {},
            onActivated: onActivated ?? (_, _) {},
            onSets: (sets) => setState(() => held = sets),
            onOpen: onOpen ?? (_) {},
            recent: recent,
            here: here ?? Here(onFirstFix: (_) {}),
            local: false,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const _made = {
  'id': 'set-1',
  'name': 'home',
  'routes': ['r48'],
  'ord': 0,
};

/// Makes a set as asked but refuses to activate it, listing what it made.
Future<HttpServer> _refusingActivation() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final made = <Object>[];
  server.listen((req) {
    final asked = (req.method, req.uri.path);
    if (asked == ('POST', '/api/sets')) made.add(_made);
    final (status, body) = switch (asked) {
      ('POST', '/api/sets') => (HttpStatus.ok, _made),
      ('POST', '/api/sets/active') => (
        HttpStatus.internalServerError,
        {'error': 'down'},
      ),
      _ => (
        HttpStatus.ok,
        {'sets': made, 'active': null, 'pins': [], 'places': []},
      ),
    };
    // A kept connection's idle timer would outlive the test's fake clock
    req.response
      ..persistentConnection = false
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body))
      ..close();
  });
  return server;
}

/// Answers every request with an empty success, noting the active set asked for.
Future<HttpServer> _accepting(List<Object?> activated) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = await utf8.decodeStream(req);
    if (req.uri.path == '/api/sets/active') {
      activated.add((jsonDecode(body) as Map)['id']);
    }
    req.response
      ..persistentConnection = false
      ..headers.contentType = ContentType.json
      ..write('{}')
      ..close();
  });
  return server;
}

/// Answers every request with the sets [sets], noting each as "METHOD path".
Future<HttpServer> _noting(
  List<String> asked,
  Map<String, Object?> sets,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    await utf8.decodeStream(req);
    asked.add('${req.method} ${req.uri.path}');
    final body = req.method == 'GET' ? sets : _made;
    req.response
      ..persistentConnection = false
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body))
      ..close();
  });
  return server;
}

void main() {
  test('the end of a way reads without its stop code', () {
    expect(withoutCode('Опера (482)'), 'Опера');
    expect(withoutCode('Площа Ринок'), 'Площа Ринок');
    // Only a trailing code: a number inside the name stays
    expect(withoutCode('Вулиця 1 (2) Листопада'), 'Вулиця 1 (2) Листопада');
  });

  Future<List<(RouteSet?, List<int>)>> boxTapped(
    WidgetTester tester, {
    required Set<int> picked,
  }) async {
    allowRealHttp();
    final activated = <Object?>[];
    final server = (await tester.runAsync(() => _accepting(activated)))!;
    addTearDown(() => server.close(force: true));
    final got = <(RouteSet?, List<int>)>[];
    await _pump(
      tester,
      catalog: _mixed,
      picked: picked,
      server: 'http://${server.address.host}:${server.port}',
      onActivated: (set, routes) => got.add((set, routes.toList())),
    );

    await tester.tap(find.byType(Checkbox));
    await pumpUntil(tester, () => got.isNotEmpty);
    expect(activated, [null]);
    return got;
  }

  testWidgets('the box watches every route as no saved set when none is', (
    tester,
  ) async {
    final got = await boxTapped(tester, picked: const {});

    expect(got.single.$1, isNull);
    expect(got.single.$2, [for (var i = 0; i < _mixed.routes.length; i++) i]);
  });

  testWidgets('the box watches none when some are, as a mail select-all', (
    tester,
  ) async {
    final got = await boxTapped(tester, picked: const {1});

    expect(got.single.$1, isNull);
    expect(got.single.$2, isEmpty);
  });

  testWidgets('what the map watches stands at the foot, under the filter and '
      'the list', (tester) async {
    await _pump(
      tester,
      sets: const Sets(
        sets: [
          RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
        ],
        active: null,
        pins: [],
        places: [],
      ),
    );
    final chip = tester.getRect(_chip('r48'));
    final filter = tester.getRect(find.byType(SearchField));
    final box = tester.getRect(find.byType(Checkbox));
    final sets = tester.getRect(find.text(txt.setsMenu));
    final save = tester.getRect(find.byTooltip(txt.saveAsSet));
    final panel = tester.getRect(find.byType(LinesTab));

    // Read at the top, pressed at the foot: the list, the filter, then the
    // select-all, the sets and Save in one row last
    expect(chip.bottom, lessThanOrEqualTo(filter.top));
    expect(filter.bottom, lessThanOrEqualTo(box.top));
    for (final r in [sets, save]) {
      expect(r.center.dy, moreOrLessEquals(box.center.dy, epsilon: 1));
    }
    expect(panel.bottom - box.bottom, lessThan(kMinInteractiveDimension));
  });

  testWidgets('the space between the count and the sets is not a target', (
    tester,
  ) async {
    final activated = <RouteSet?>[];
    await _pump(
      tester,
      catalog: _mixed,
      sets: const Sets(
        sets: [
          RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
        ],
        active: null,
        pins: [],
        places: [],
      ),
      onActivated: (set, _) => activated.add(set),
    );
    final count = tester.getRect(
      find.text(txt.onMapOf(0, _mixed.routes.length)),
    );
    final sets = tester.getRect(find.text(txt.setsMenu));

    await tester.tapAt(Offset((count.right + sets.left) / 2, count.center.dy));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(count.right + 24, lessThan(sets.left));
    expect(activated, isEmpty);
  });

  testWidgets('lines differing from the set shown are saved over it by name', (
    tester,
  ) async {
    const sets = Sets(
      sets: [
        RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
      ],
      active: 'set-1',
      pins: [],
      places: [],
    );
    await _pump(tester, catalog: _mixed, sets: sets, picked: const {0, 1});
    // The row keeps the set's name whole; what overwrites it is in the sheet
    expect(find.text('home'), findsOneWidget);
    // and marks it edited: the map no longer shows that set
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.text(txt.updateSet('home')), findsNothing);

    await tester.tap(find.byTooltip(txt.saveAsSet));
    await tester.pumpAndSettle();

    expect(find.text(txt.updateSet('home')), findsOneWidget);
    FilledButton save() => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(txt.save),
        matching: find.byType(FilledButton),
      ),
    );
    // Nothing is saved without a name
    expect(save().onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'work');
    await tester.pump();
    expect(save().onPressed, isNotNull);
  });

  testWidgets('an edited set offers Update by its name in its menu', (
    tester,
  ) async {
    const sets = Sets(
      sets: [
        RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
      ],
      active: 'set-1',
      pins: [],
      places: [],
    );
    await _pump(tester, catalog: _mixed, sets: sets, picked: const {0, 1});

    await tester.tap(find.text('home'));
    await tester.pumpAndSettle();

    expect(find.text(txt.updateSet('home')), findsOneWidget);
  });

  testWidgets('the set menu opens upward, clear of its pill', (tester) async {
    const sets = Sets(
      sets: [
        RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
        RouteSet(id: 'set-2', name: 'work', routes: ['r9'], ord: 1),
      ],
      active: 'set-1',
      pins: [],
      places: [],
    );
    await _pump(tester, catalog: _mixed, sets: sets, picked: const {0, 1});
    final pill = tester.getRect(find.byTooltip(txt.setsMenu));

    await tester.tap(find.byTooltip(txt.setsMenu));
    await tester.pumpAndSettle();

    for (final item in [txt.updateSet('home'), 'work']) {
      expect(
        tester.getRect(find.text(item).last).bottom,
        lessThan(pill.top),
        reason: item,
      );
    }
    // A pick closes it
    await tester.tap(find.text('work'));
    await tester.pumpAndSettle();
    expect(find.text(txt.updateSet('home')), findsNothing);
  });

  testWidgets('Update, off with nothing watched, says why in sight', (
    tester,
  ) async {
    const sets = Sets(
      sets: [
        RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
      ],
      active: 'set-1',
      pins: [],
      places: [],
    );
    await _pump(tester, catalog: _mixed, sets: sets, picked: const {});
    expect(find.text(txt.saveNeedsLine), findsNothing);

    await tester.tap(find.text('home'));
    await tester.pumpAndSettle();

    expect(find.text(txt.updateSet('home')), findsOneWidget);
    expect(find.text(txt.saveNeedsLine), findsOneWidget);
  });

  testWidgets("lines watched that are exactly a set's show that set", (
    tester,
  ) async {
    const sets = Sets(
      sets: [
        RouteSet(id: 'set-1', name: 'home', routes: ['b1'], ord: 0),
      ],
      active: null,
      pins: [],
      places: [],
    );
    await _pump(tester, catalog: _mixed, sets: sets, picked: const {0});

    expect(find.text('home'), findsOneWidget);
    expect(find.text(txt.setsMenu), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
  });

  testWidgets('a name already saved updates that set, not a twin of it', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <String>[];
    final server = (await tester.runAsync(
      () => _noting(asked, {
        'sets': [_made],
        'active': null,
        'pins': [],
        'places': [],
      }),
    ))!;
    addTearDown(() => server.close(force: true));
    const sets = Sets(
      sets: [
        RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
      ],
      active: null,
      pins: [],
      places: [],
    );
    await _pump(
      tester,
      catalog: _mixed,
      sets: sets,
      picked: const {1},
      server: 'http://${server.address.host}:${server.port}',
    );

    await tester.tap(find.byTooltip(txt.saveAsSet));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, ' Home ');
    await tester.pump();
    expect(find.text(txt.save), findsNothing);
    await tester.tap(find.text(txt.updateSet('home')));
    await pumpUntil(tester, () => asked.contains('GET /api/sets'));

    expect(asked, ['PUT /api/sets/set-1', 'GET /api/sets']);
    // Saved, it says so in a toast, as on the web
    await pumpUntil(tester, () => tester.any(find.text(txt.savedSet('home'))));
    await tester.pump(toastFor);
    expect(find.text(txt.savedSet('home')), findsNothing);
  });

  testWidgets('no line watched overwrites no set', (tester) async {
    const sets = Sets(
      sets: [
        RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
      ],
      active: 'set-1',
      pins: [],
      places: [],
    );
    await _pump(tester, sets: sets);

    await tester.tap(find.byTooltip(txt.saveAsSet));
    await tester.pumpAndSettle();

    // The sheet says what to watch first, and offers neither Update nor Save
    expect(find.text(txt.saveNeedsLine), findsOneWidget);
    expect(find.text(txt.updateSet('home')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, txt.save))
          .onPressed,
      isNull,
    );
  });

  testWidgets('the box is empty, part-ticked or ticked as the routes watched', (
    tester,
  ) async {
    Future<bool?> box(Set<int> picked) async {
      await _pump(tester, catalog: _mixed, picked: picked);
      return tester.widget<Checkbox>(find.byType(Checkbox)).value;
    }

    expect(await box(const {}), isFalse);
    expect(await box(const {1}), isNull);
    expect(
      await box({for (var i = 0; i < _mixed.routes.length; i++) i}),
      isTrue,
    );
  });

  testWidgets('the watched-only tick shows only while on', (tester) async {
    await _pump(tester, catalog: _mixed);
    FilterChip chip() => tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, txt.onlyWatched),
    );

    expect(chip().avatar, isNull);
    await tester.tap(find.text(txt.onlyWatched));
    await tester.pumpAndSettle();
    expect(chip().selected, isTrue);
    expect(chip().avatar, isNotNull);
    final near = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, txt.nearLines),
    );
    expect(near.avatar, isNotNull);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('routes are grouped under their vehicle type', (tester) async {
    await _pump(tester, catalog: _mixed);
    expect(find.text(txt.kinds['bus']!), findsOneWidget);
    expect(find.text(txt.kinds['tram']!), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(txt.kinds['tram']!)).dy,
      greaterThan(tester.getTopLeft(find.byType(RouteChip).first).dy),
    );

    await tester.enterText(find.byType(TextField), 'C to');
    await tester.pump();
    expect(find.text(txt.kinds['bus']!), findsNothing);
    expect(find.byType(RouteChip), findsOneWidget);
  });

  testWidgets('a filter nothing passes offers to clear it', (tester) async {
    await _pump(tester, catalog: _mixed);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump();
    expect(find.text(txt.noLinesMatch), findsOneWidget);
    expect(find.byType(RouteChip), findsNothing);
    await tester.tap(find.text(txt.clearFilter));
    await tester.pump();

    expect(find.text(txt.noLinesMatch), findsNothing);
    expect(find.byType(RouteChip), findsWidgets);
    expect(find.text('zzzz'), findsNothing);
  });

  testWidgets('a screen reader hears each vehicle type as its own heading', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, catalog: _mixed);
    for (final kind in ['bus', 'tram']) {
      expect(
        tester.getSemantics(find.text(txt.kinds[kind]!)),
        isSemantics(label: txt.kinds[kind]!, isHeader: true),
      );
    }
    semantics.dispose();
  });

  testWidgets('a route opens its line from its chip body, watches by its eye', (
    tester,
  ) async {
    var opened = -1;
    final toggled = <int>[];
    await _pump(tester, onOpen: (i) => opened = i, onToggle: toggled.add);
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pumpAndSettle();
    expect(toggled, [0]);
    expect(opened, -1);
    await tester.tap(find.text('48'));
    await tester.pumpAndSettle();
    expect(opened, 0);
  });

  testWidgets('watching lists only the routes watched', (tester) async {
    await _pump(tester, catalog: _mixed, picked: {1});

    await tester.tap(find.text(txt.onlyWatched));
    await tester.pumpAndSettle();

    expect(_chip('t1'), findsOneWidget);
    expect(_chip('b1'), findsNothing);
  });

  testWidgets('watching nothing says so', (tester) async {
    await _pump(tester, catalog: _mixed);

    await tester.tap(find.text(txt.onlyWatched));
    await tester.pumpAndSettle();

    expect(find.text(txt.noneWatchedFiltered), findsOneWidget);
    expect(find.byType(RouteChip), findsNothing);
  });

  testWidgets('near me asks for a fix and lists the routes calling near it', (
    tester,
  ) async {
    final (:here, :sink) = _here(tester);
    await _pump(tester, catalog: _mixed, here: here);

    await tester.tap(find.text(txt.nearLines));
    await tester.pumpAndSettle();
    expect(find.text(txt.locating), findsOneWidget);

    sink()!.success({'lat': _atLat, 'lon': _atLon, 'accuracy': 10.0, 't': 0.0});
    await tester.pumpAndSettle();
    expect(find.text(txt.locating), findsNothing);
    expect(_chip('b1'), findsOneWidget);
    expect(_chip('t1'), findsNothing);
  });

  testWidgets('a line opened lately is offered again', (tester) async {
    var opened = -1;
    await _pump(
      tester,
      catalog: _mixed,
      recent: ['t1'],
      onOpen: (i) => opened = i,
    );

    // The recent row of chips comes first: the grid's first chip is b1, 0
    final first = find.byType(RouteChip).first;
    await tester.tap(
      find.descendant(of: first, matching: find.byIcon(Icons.chevron_right)),
    );
    expect(opened, 1);
  });

  testWidgets('a line opened lately the filter leaves out is not offered', (
    tester,
  ) async {
    await _pump(tester, catalog: _mixed, recent: ['t1']);
    expect(find.text(txt.recentLines), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'А01');
    await tester.pump();

    expect(find.text(txt.recentLines), findsNothing);
    expect(_chip('b1'), findsOneWidget);
    expect(_chip('t1'), findsNothing);
  });

  testWidgets('a Latin lookalike finds the Cyrillic line in the filter', (
    tester,
  ) async {
    await _pump(tester, catalog: _mixed);

    // Latin A and T typed as given, on a Latin keyboard
    await tester.enterText(find.byType(TextField), 'A01');
    await tester.pump();
    expect(_chip('b1'), findsOneWidget);
    expect(_chip('t1'), findsNothing);

    await tester.enterText(find.byType(TextField), 'T01');
    await tester.pump();
    expect(_chip('b1'), findsNothing);
    expect(_chip('t1'), findsOneWidget);
  });

  testWidgets('a set the server refuses to show says why', (tester) async {
    // The test binding answers every request 400
    await _pump(
      tester,
      sets: const Sets(
        sets: [
          RouteSet(id: 'set-1', name: 'home', routes: ['r48'], ord: 0),
        ],
        active: null,
        pins: [],
        places: [],
      ),
    );

    await tester.tap(find.text(txt.setsMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('home'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('The server said 400'), findsOneWidget);
  });

  testWidgets('a set made but not activated is listed, saying why', (
    tester,
  ) async {
    allowRealHttp();
    final server = (await tester.runAsync(_refusingActivation))!;
    addTearDown(() => server.close(force: true));
    await _pump(
      tester,
      picked: {0},
      server: 'http://${server.address.host}:${server.port}',
    );

    await tester.tap(find.byTooltip(txt.saveAsSet));
    await tester.pumpAndSettle();
    final dialog = find.byType(SaveSet);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'home',
    );
    await tester.pump();
    await tester.tap(
      find.descendant(of: dialog, matching: find.text(txt.save)),
    );
    await pumpUntil(tester, () => tester.any(find.text('down')));

    // The lines watched are the set's, so the pill names it
    await tester.tap(find.byTooltip(txt.setsMenu));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsNWidgets(2));
  });

  testWidgets('a line skips a row that ends its trip and says it ends at the '
      'last stop', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final api = (await tester.runAsync(Api.open))!;
    final live = Live(api, onRenewed: () {})
      ..arrivals = {
        0: [
          Arrival(route: 0, veh: 7, t: now + 300, ends: true),
          Arrival(route: 0, veh: 8, t: now + 600),
        ],
        1: [Arrival(route: 0, veh: 7, t: now + 900, ends: true)],
      };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinePanel(
            catalog: _mixed,
            live: live,
            route: 0,
            ways: const [
              (dir: 0, stops: [0, 1]),
            ],
            way: 0,
            onWay: (_) {},
            onStop: (_) {},
            onBack: () {},
            folded: false,
            onFold: (_) {},
          ),
        ),
      ),
    );

    expect(find.text(txt.minutes(10)), findsOneWidget);
    expect(find.text(txt.minutes(5)), findsNothing);
    expect(find.text(txt.minutes(15)), findsNothing);
    expect(find.text(txt.lineEnds), findsOneWidget);
  });

  testWidgets(
    'a line lists its stops one way, with the bus due and where it is',
    (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      const minute = 60;
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final api = (await tester.runAsync(Api.open))!;
      final live = Live(api, onRenewed: () {})
        ..arrivals = {
          1: [Arrival(route: 0, veh: 7, t: now + 5 * minute)],
        };
      var way = 0;
      var folded = false;
      int? stop;
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => LinePanel(
                catalog: _mixed,
                live: live,
                route: 0,
                ways: const [
                  (dir: 0, stops: [0, 1]),
                  (dir: 1, stops: [1, 0]),
                ],
                way: way,
                onWay: (w) => setState(() => way = w),
                onStop: (s) => stop = s,
                onBack: () {},
                folded: folded,
                onFold: (f) => setState(() => folded = f),
              ),
            ),
          ),
        ),
      );

      expect(find.text(txt.towards('C')), findsOneWidget);
      expect(find.text(txt.minutes(5)), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('A')).dy,
        lessThan(tester.getTopLeft(find.text('C')).dy),
      );
      expect(find.bySemanticsLabel(RegExp(txt.vehicleHere)), findsOneWidget);
      final vehicle = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == txt.vehicleHere,
      );
      expect(
        tester.getCenter(vehicle).dy,
        closeTo(tester.getCenter(find.text('C')).dy, 8),
      );

      await tester.tap(find.text(txt.towards('C')));
      await tester.pumpAndSettle();
      expect(find.text(txt.towards('A')), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('C')).dy,
        lessThan(tester.getTopLeft(find.text('A')).dy),
      );

      await tester.tap(find.text('C'));
      expect(stop, 1);

      await tester.tap(find.byTooltip(txt.hideStops));
      await tester.pumpAndSettle();
      expect(find.text('A'), findsNothing);
      expect(find.textContaining('→'), findsNothing);
      // The folded title opens it as the chevron does
      await tester.tap(find.text('A to B'));
      await tester.pumpAndSettle();
      expect(find.text('A'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets('the way takes the width of the panel, and only then shortens', (
    tester,
  ) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final live = Live((await tester.runAsync(Api.open))!, onRenewed: () {});
    Future<RenderParagraph> way(String end) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LinePanel(
              catalog: Catalog(
                routes: _mixed.routes,
                stops: [
                  _mixed.stops.first,
                  Stop(
                    id: 'e',
                    name: end,
                    code: '',
                    lat: 0,
                    lon: 0,
                    routes: [0],
                  ),
                ],
                index: _mixed.index,
                stopIndex: const {'a': 0, 'e': 1},
              ),
              live: live,
              route: 0,
              ways: const [
                (dir: 0, stops: [0, 1]),
              ],
              way: 0,
              onWay: (_) {},
              onStop: (_) {},
              onBack: () {},
              folded: false,
              onFold: (_) {},
            ),
          ),
        ),
      );
      return tester.renderObject<RenderParagraph>(find.text(txt.towards(end)));
    }

    // Short enough to fit the panel in the test's square glyphs
    expect((await way('Sykhiv')).didExceedMaxLines, isFalse);
    expect((await way('Pohulianka' * 4)).didExceedMaxLines, isTrue);
  });

  testWidgets('without a live feed the open line claims no last vehicle', (
    tester,
  ) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    // Never connected: no times, which is not the same as none to come
    final live = Live((await tester.runAsync(Api.open))!, onRenewed: () {});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinePanel(
            catalog: _mixed,
            live: live,
            route: 0,
            ways: const [
              (dir: 0, stops: [0]),
            ],
            way: 0,
            onWay: (_) {},
            onStop: (_) {},
            onBack: () {},
            folded: false,
            onFold: (_) {},
          ),
        ),
      ),
    );

    expect(find.text(_mixed.stops.first.name), findsOneWidget);
    expect(find.text(txt.noMoreToday), findsNothing);
    // And no heading over times that are not there
    expect(find.text(txt.nextAtStop), findsNothing);
  });

  testWidgets('the open line says when it runs, from its first stop this way', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final live = Live((await tester.runAsync(Api.open))!, onRenewed: () {});
    const gapS = 8 * 60;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final dep = [for (var k = -2; k <= 2; k++) now + k * gapS];
    final asked = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinePanel(
            catalog: _mixed,
            live: live,
            route: 0,
            ways: const [
              (dir: 0, stops: [1, 0]),
            ],
            way: 0,
            onWay: (_) {},
            onStop: (_) {},
            onBack: () {},
            folded: false,
            onFold: (_) {},
            departures: (route, stop) async {
              asked.add((route, stop));
              return dep;
            },
          ),
        ),
      ),
    );
    await tester.pump();

    expect(asked, [(0, 1)]);
    expect(find.text(txt.firstDeparture(clockTime(dep.first))), findsOneWidget);
    expect(find.text(txt.lastDeparture(clockTime(dep.last))), findsOneWidget);
    expect(find.text(txt.everyMinutes(8)), findsOneWidget);
  });
}
