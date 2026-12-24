import 'dart:io' show File, Platform, SocketException;
import 'dart:typed_data' show ByteData;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/here.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/route_badge.dart';
import 'package:commuterlviv/src/searched.dart';
import 'package:commuterlviv/src/stop_search.dart';
import 'package:commuterlviv/src/strings.dart';
import 'package:commuterlviv/src/theme.dart' show Floating;

const _catalog = Catalog(
  routes: [
    TransitRoute(
      id: 'r0',
      short: 'Тр25',
      long: 'Market - Depot',
      type: 'trolleybus',
    ),
  ],
  stops: [
    Stop(
      id: 's0',
      name: 'Market',
      code: '100',
      lat: 49.84,
      lon: 24.03,
      routes: [0],
    ),
    Stop(
      id: 's1',
      name: 'Depot',
      code: '101',
      lat: 49.841,
      lon: 24.03,
      routes: [],
    ),
    Stop(
      id: 's2',
      name: 'Airport',
      code: '102',
      lat: 49.82,
      lon: 23.96,
      routes: [],
    ),
  ],
  index: {},
  stopIndex: {'s0': 0, 's1': 1, 's2': 2},
);

const _home = Place(name: 'Market home', at: LatLng(49.85, 24.04));
const _work = Place(name: 'Work', at: LatLng(49.83, 24.02));

/// Past the debounce, so the service has been asked and has failed: tests get
/// no network
const _settled = Duration(seconds: 1);

/// About 22 m north of Depot and 111 m more of Market, the first in the
/// catalog; Airport is 5.5 km off
const _me = LatLng(49.8412, 24.03);

/// Locates at [at] when started, or is refused with none
class _Here extends Here {
  _Here(this.at) : super(onFirstFix: (_) {});

  final LatLng? at;
  int started = 0;

  @override
  Future<LatLng?> start({bool gpsOnly = false}) async {
    started++;
    final at = this.at;
    if (at == null) {
      state = Locating.denied;
    } else {
      fix = Fix(at, 5, 0);
      state = Locating.on;
    }
    notifyListeners();
    return at;
  }
}

/// A service whose place search finds nothing
class _NoPlaces implements Api {
  @override
  List<Searched> get searched => const [];

  @override
  bool get gpsOnly => false;

  @override
  Future<List<Found>> find(String q) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A service whose place search fails
class _PlacesDown implements Api {
  @override
  List<Searched> get searched => const [];

  @override
  bool get gpsOnly => false;

  @override
  Future<List<Found>> find(String q) async => throw Exception('down');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A service whose place search cannot reach the network
class _Offline implements Api {
  @override
  List<Searched> get searched => const [];

  @override
  bool get gpsOnly => false;

  @override
  Future<List<Found>> find(String q) async =>
      throw const SocketException('offline');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A service that has kept [searched] and finds no place
class _Picked implements Api {
  _Picked(this.searched);

  @override
  final List<Searched> searched;

  @override
  bool get gpsOnly => false;

  @override
  Future<List<Found>> find(String q) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Two stops of one name, told apart by their codes, and one of its own
const _twinned = Catalog(
  routes: [],
  stops: [
    Stop(
      id: 't0',
      name: 'Opera (12)',
      code: '0012',
      lat: 49.84,
      lon: 24.03,
      routes: [],
    ),
    Stop(
      id: 't1',
      name: 'Opera (13)',
      code: '0013',
      lat: 49.841,
      lon: 24.03,
      routes: [],
    ),
    Stop(
      id: 't2',
      name: 'Depot',
      code: '101',
      lat: 49.842,
      lon: 24.03,
      routes: [],
    ),
  ],
  index: {},
  stopIndex: {'t0': 0, 't1': 1, 't2': 2},
);

/// Opens the search over [places]; the hit it closes with lands in [picked]
Future<void> open(
  WidgetTester tester,
  void Function(Hit?) picked, {
  Here? here,
  Api? service,
  LatLng? around,
  List<int> pinned = const [],
  void Function(int stop)? onPinStop,
  List<Place> places = const [_work, _home],
  Catalog catalog = _catalog,
  bool picking = false,
  VoidCallback? onMap,
  String? hint,
  ({String label, IconData icon})? end,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final api = service ?? await Api.open();
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => picked(
            await searchStops(
              context,
              StopSearch(
                api: api,
                catalog: catalog,
                places: places,
                onSave: (_, _) {},
                pinned: pinned,
                onPinStop: onPinStop,
                here: here,
                around: around,
                actions: picking
                    ? (_, _) => [ListTile(title: Text(txt.useHere))]
                    : null,
                onMap: onMap,
                hint: hint,
                end: end,
              ),
            ),
          ),
          child: const Text('search'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('search'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a stop row pin toggles its own icon twice in one search', (
    tester,
  ) async {
    final pinned = <int>[];
    await open(
      tester,
      (_) {},
      pinned: pinned,
      onPinStop: (i) => pinned.contains(i) ? pinned.remove(i) : pinned.add(i),
    );
    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pump(_settled);

    expect(find.byTooltip(txt.pin), findsOneWidget);
    await tester.tap(find.byTooltip(txt.pin));
    await tester.pump();
    expect(find.byTooltip(txt.unpin), findsOneWidget);
    await tester.tap(find.byTooltip(txt.unpin));
    await tester.pump();
    expect(find.byTooltip(txt.pin), findsOneWidget);
    expect(pinned, isEmpty);
  });

  testWidgets('the clear and back buttons say what they do', (tester) async {
    Hit? picked;
    await open(tester, (hit) => picked = hit);
    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pump(_settled);

    await tester.tap(find.byTooltip(txt.clear));
    await tester.pump();
    expect(find.text('mark'), findsNothing);
    expect(find.byTooltip(txt.clear), findsNothing);

    final back = MaterialLocalizations.of(
      tester.element(find.byType(TextField)),
    ).backButtonTooltip;
    await tester.tap(find.byTooltip(back));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(picked, isNull);
  });

  testWidgets('a saved place the query matches comes nearest the field, and '
      'is picked as a place', (tester) async {
    Hit? picked;
    await open(tester, (hit) => picked = hit);

    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pump(_settled);

    expect(find.text(_work.name), findsNothing);
    // Read upward from the field: each heading over its rows
    final order = [txt.foundStops, 'Market', txt.places, _home.name];
    final tops = [for (final t in order) tester.getTopLeft(find.text(t)).dy];
    expect(tops, orderedEquals([...tops]..sort()));
    await tester.tap(find.text(_home.name));
    await tester.pumpAndSettle();
    expect(picked, isA<PlaceHit>().having((p) => p.at, 'at', _home.at));
  });

  testWidgets('a stop picked is offered again first before anything is typed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final api = await Api.open();
    await open(tester, (_) {}, service: api);
    // The Recent toggle alone, with no heading over picks
    expect(find.text(txt.recentSearches), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pump(_settled);
    await tester.tap(find.text('Market'));
    await tester.pumpAndSettle();

    await open(tester, (_) {}, service: api);

    expect(find.text(txt.recentSearches), findsNWidgets(2));
    expect(find.text('Market'), findsOneWidget);
  });

  testWidgets('a stop found names its routes by their badges, not by the '
      "feed's names", (tester) async {
    await open(tester, (_) {});

    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pump(_settled);

    expect(find.byType(RouteBadge), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.textContaining('Тр25'), findsNothing);
  });

  testWidgets('a query nothing matches says so once places have been looked '
      'for', (tester) async {
    await open(tester, (_) {}, service: _NoPlaces());

    await tester.enterText(find.byType(TextField), 'nowhere');
    await tester.pump();
    expect(find.text(txt.nothingFound), findsNothing);
    await tester.pump(_settled);

    expect(find.text(txt.nothingFound), findsOneWidget);
  });

  test('the stops near a point are those within reach, nearest first', () {
    expect(nearest(_catalog, _me).map((n) => n.$1), [1, 0]);
  });

  test('only so many of the stops near a point are listed', () {
    final crowded = Catalog(
      routes: const [],
      stops: [
        for (var i = 0; i <= nearCount; i++)
          Stop(
            id: 's$i',
            name: '$i',
            code: '$i',
            lat: _me.latitude,
            lon: _me.longitude,
            routes: const [],
          ),
      ],
      index: const {},
      stopIndex: const {},
    );

    expect(nearest(crowded, _me), hasLength(nearCount));
  });

  testWidgets('with nothing typed, the stops near the phone are offered once '
      'asked for, and one is picked as a stop', (tester) async {
    Hit? picked;
    final here = _Here(_me);
    await open(tester, (hit) => picked = hit, here: here);

    expect(here.started, 0);
    expect(find.text('Depot'), findsNothing);
    await tester.tap(find.text(txt.nearMe));
    await tester.pumpAndSettle();

    expect(here.started, 1);
    expect(find.text('Airport'), findsNothing);
    expect(find.text(txt.away(22)), findsOneWidget);
    // The nearest lowest, next to the field
    final depot = tester.getTopLeft(find.text('Depot')).dy;
    expect(tester.getTopLeft(find.text('Market')).dy, lessThan(depot));
    // The same row as a typed result's: its routes under its name, as well
    // as how far it is
    final market = find.ancestor(
      of: find.text('Market'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: market, matching: find.byType(RouteBadge)),
      findsOneWidget,
    );
    await tester.tap(find.text('Market'));
    await tester.pumpAndSettle();
    expect(picked, isA<StopHit>().having((h) => h.stop, 'stop', 0));
  });

  testWidgets('a refusal says how to allow it', (tester) async {
    await open(tester, (_) {}, here: _Here(null));

    await tester.tap(find.text(txt.nearMe));
    await tester.pumpAndSettle();

    expect(find.text(txt.noLocation), findsOneWidget);
  });

  testWidgets('a phone far from every stop is told so', (tester) async {
    await open(tester, (_) {}, here: _Here(const LatLng(50.45, 30.52)));

    await tester.tap(find.text(txt.nearMe));
    await tester.pumpAndSettle();

    expect(find.text(txt.nothingNear), findsOneWidget);
  });

  testWidgets('a point held on the map lists the stops near it, nearest '
      'first, without asking where the phone is', (tester) async {
    final here = _Here(null);
    await open(tester, (_) {}, here: here, around: _me);

    expect(here.started, 0);
    expect(find.text(txt.nearHere), findsOneWidget);
    expect(find.text(txt.away(22)), findsOneWidget);
    expect(find.text('Airport'), findsNothing);
    // The nearest lowest, next to the field
    final depot = tester.getTopLeft(find.text('Depot')).dy;
    expect(tester.getTopLeft(find.text('Market')).dy, lessThan(depot));
  });

  testWidgets('a point held far from every stop is told so', (tester) async {
    await open(tester, (_) {}, around: const LatLng(50.45, 30.52));

    expect(find.text(txt.nothingNearHere), findsOneWidget);
  });

  testWidgets('a failed place search under stops found is a quiet row after '
      'them naming its cause, and one kind of row goes unnamed', (
    tester,
  ) async {
    await open(tester, (_) {}, service: _PlacesDown());
    await tester.enterText(find.byType(TextField), 'depot');
    await tester.pump();
    await tester.pump(_settled);

    expect(find.text('Depot'), findsOneWidget);
    expect(find.text(txt.noStopFound), findsNothing);
    expect(find.text(txt.foundStops), findsNothing);
    // After the stops, so above them, away from the field
    expect(
      tester.getTopLeft(find.text(txt.noSearch)).dy,
      lessThan(tester.getTopLeft(find.text('Depot')).dy),
    );
  });

  testWidgets('a failed place search over a list taller than the panel '
      'stays whole inside the panel (B-10)', (tester) async {
    final many = Catalog(
      routes: const [],
      stops: [
        for (var i = 0; i < 20; i++)
          Stop(
            id: 's$i',
            name: 'Stop $i',
            code: '$i',
            lat: 49.84 + i / 1000,
            lon: 24.03,
            routes: const [],
          ),
      ],
      index: const {},
      stopIndex: {for (var i = 0; i < 20; i++) 's$i': i},
    );
    await open(tester, (_) {}, service: _PlacesDown(), catalog: many);
    await tester.enterText(find.byType(TextField), 'stop');
    await tester.pump();
    await tester.pump(_settled);

    final panel = tester.getRect(
      find
          .ancestor(of: find.text('Stop 0'), matching: find.byType(Floating))
          .first,
    );
    final said = tester.getRect(find.text(txt.noSearch));
    expect(said.top, greaterThanOrEqualTo(panel.top + 4));
    expect(said.bottom, lessThanOrEqualTo(panel.bottom));
    // Not under the fade at the top of the scrolled rows either
    final row = tester.getRect(find.text('Stop 0'));
    expect(said.bottom, lessThanOrEqualTo(row.top));
  });

  testWidgets('a place search failed for want of a connection says so', (
    tester,
  ) async {
    await open(tester, (_) {}, service: _Offline());
    await tester.enterText(find.byType(TextField), 'depot');
    await tester.pump();
    await tester.pump(_settled);

    expect(find.text('Depot'), findsOneWidget);
    expect(find.text(txt.placesNeedConnection), findsOneWidget);
  });

  testWidgets('a search that finds nothing offers the stops near you', (
    tester,
  ) async {
    await open(tester, (_) {}, service: _NoPlaces(), here: _Here(_me));
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump();
    await tester.pump(_settled);

    expect(find.text(txt.nothingFound), findsOneWidget);
    await tester.tap(find.text(txt.nearMe));
    await tester.pumpAndSettle();
    // The text typed stays, for typing on (A-9)
    expect(find.text('zzzz'), findsOneWidget);
    expect(find.text('Depot'), findsOneWidget);
  });

  testWidgets('the map stays in sight under the search, and a tap on the '
      'veil closes it with nothing', (tester) async {
    var closed = false;
    Hit? picked;
    await open(tester, (hit) {
      closed = true;
      picked = hit;
    });

    // What opened it is still drawn under the veil
    expect(find.text('search'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect((closed, picked), (true, null));
  });

  testWidgets('the veil is not offered to a screen reader as a control', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, (_) {});

    final back = MaterialLocalizations.of(
      tester.element(find.byType(TextField)),
    ).backButtonTooltip;
    expect(find.bySemanticsLabel(back), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('dismiss', caseSensitive: false)),
      findsNothing,
    );
    semantics.dispose();
  });

  testWidgets('before anything is typed, a few saved places stand by the '
      'field', (tester) async {
    Hit? picked;
    await open(tester, (hit) => picked = hit);

    expect(find.text(_work.name), findsOneWidget);
    expect(find.text(_home.name), findsOneWidget);
    await tester.tap(find.text(_work.name));
    await tester.pumpAndSettle();
    expect(picked, isA<PlaceHit>().having((p) => p.at, 'at', _work.at));
  });

  testWidgets('only the first saved places stand by the field, the Saved '
      'toggle listing them all for the text to narrow', (tester) async {
    final many = [
      for (var i = 0; i <= savedShown; i++)
        Place(name: 'Place $i', at: LatLng(49.84 + i / 1000, 24.03)),
      _work,
    ];
    await open(tester, (_) {}, places: many);
    expect(find.text('Place $savedShown'), findsNothing);
    expect(find.text(_work.name), findsNothing);

    await tester.tap(find.text(txt.savedToggle));
    await tester.pump();
    expect(find.text(txt.places), findsOneWidget);
    expect(find.text('Place $savedShown'), findsOneWidget);
    expect(find.text(_work.name), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, txt.searchSaved);

    await tester.enterText(find.byType(TextField), 'wor');
    await tester.pump(_settled);
    expect(find.text(_work.name), findsOneWidget);
    expect(find.text('Place 0'), findsNothing);
    // A saved place's list asks the place search nothing
    expect(find.text('Market'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(_settled);
    expect(find.text(txt.noSavedMatch), findsOneWidget);

    // Off again, the text is searched as ever
    await tester.tap(find.text(txt.savedToggle));
    await tester.pump(_settled);
    expect(find.text(txt.noSavedMatch), findsNothing);
  });

  testWidgets('with no saved place the Saved toggle says how to save one', (
    tester,
  ) async {
    await open(tester, (_) {}, places: const []);

    await tester.tap(find.text(txt.savedToggle));
    await tester.pump();

    expect(find.text(txt.noSavedYet), findsOneWidget);
    expect(find.text(txt.howToSave), findsOneWidget);
  });

  testWidgets('the Recent toggle lists every pick kept, past the few offered, '
      'for the text to narrow', (tester) async {
    final api = _Picked([
      for (var i = 0; i < searchedShown + 1; i++)
        Searched.place('Spot $i', LatLng(49.84, 24.03 + i / 1000)),
      const Searched.stop('s0'),
    ]);
    await open(tester, (_) {}, service: api);
    expect(find.text('Spot $searchedShown'), findsNothing);

    await tester.tap(find.widgetWithText(FilterChip, txt.recentSearches));
    await tester.pump();
    expect(find.text('Spot $searchedShown'), findsOneWidget);
    expect(find.text('Market'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, txt.searchRecent);

    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pump(_settled);
    expect(find.text('Market'), findsOneWidget);
    expect(find.text('Spot 0'), findsNothing);
  });

  testWidgets('with nothing picked yet the Recent toggle says what fills it', (
    tester,
  ) async {
    await open(tester, (_) {}, service: _NoPlaces());

    await tester.tap(find.widgetWithText(FilterChip, txt.recentSearches));
    await tester.pump();

    expect(find.text(txt.noRecentYet), findsOneWidget);
    expect(find.text(txt.howRecent), findsOneWidget);
  });

  testWidgets('a search that picks a journey end offers no pin on a stop', (
    tester,
  ) async {
    await open(tester, (_) {}, picking: true, onPinStop: (_) {});
    await tester.enterText(find.byType(TextField), 'mark');
    await tester.pump(_settled);

    expect(find.text('Market'), findsOneWidget);
    expect(find.byTooltip(txt.pin), findsNothing);
    expect(find.byTooltip(txt.savePlace), findsNothing);
  });

  testWidgets("a stop's code is a tag only where another stop has its name", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, (_) {}, catalog: _twinned);
    await tester.enterText(find.byType(TextField), 'opera');
    await tester.pump(_settled);

    expect(find.text('Opera'), findsNWidgets(2));
    expect(find.bySemanticsLabel(RegExp('${txt.stopCode} 12')), findsOneWidget);
    expect(find.text('Opera (12)'), findsNothing);

    await tester.enterText(find.byType(TextField), 'depot');
    await tester.pump(_settled);
    expect(find.text('Depot'), findsOneWidget);
    expect(find.text('101'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a long name wraps rather than being cut short', (tester) async {
    const long = 'Market of the Long Street by the Old Railway Depot Gate';
    await open(
      tester,
      (_) {},
      places: const [Place(name: long, at: LatLng(49.84, 24.03))],
    );
    await tester.tap(find.text(txt.savedToggle));
    await tester.pump();

    final name = tester.widget<Text>(find.text(long));
    expect(name.overflow, isNot(TextOverflow.ellipsis));
    expect(name.maxLines, isNull);
  });

  for (final lang in Lang.values) {
    testWidgets('the toggles and the saved places fit at 1.3 times the text '
        'in ${lang.name}', (tester) async {
      useLang(lang);
      addTearDown(() => useLang(Lang.uk));
      await open(tester, (_) {}, here: _Here(_me), textScale: 1.3);

      expect(tester.takeException(), isNull);
      for (final label in [txt.savedToggle, txt.recentSearches, txt.nearMe]) {
        final box = tester.getRect(find.text(label));
        expect(box.right, lessThanOrEqualTo(800));
      }
      await tester.tap(find.text(txt.savedToggle));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an end\'s search offers the stops near me, with no pin on '
      'them (A-4)', (tester) async {
    await open(tester, (_) {}, picking: true, here: _Here(_me));

    await tester.tap(find.text(txt.nearMe));
    await tester.pumpAndSettle();
    expect(find.text('Depot'), findsOneWidget);
    expect(find.text('Market'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin_outlined), findsNothing);
  });

  testWidgets('nothing found in an end\'s search offers Choose on the map '
      '(A-8)', (tester) async {
    var mapped = 0;
    Hit? closedWith = const StopHit(-1);
    await open(
      tester,
      (hit) => closedWith = hit,
      picking: true,
      onMap: () => mapped++,
      service: _NoPlaces(),
    );
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump();
    await tester.pump(_settled);

    expect(find.text(txt.nothingFound), findsOneWidget);
    await tester.tap(find.text(txt.chooseOnMap));
    await tester.pumpAndSettle();
    expect(mapped, 1);
    expect(closedWith, isNull);
  });

  testWidgets('a filled end\'s search says what it holds (A-6)', (
    tester,
  ) async {
    await open(tester, (_) {}, picking: true, hint: 'Stop 4');

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, 'Stop 4');
  });

  testWidgets('a stop\'s row is one line with no leading icon, its bus '
      'said once by its badge (A-13)', (tester) async {
    await open(tester, (_) {});
    await tester.enterText(find.byType(TextField), 'Market');
    await tester.pump();

    expect(find.byIcon(Icons.directions_bus_outlined), findsNothing);
    final name = tester.getCenter(
      find.descendant(of: find.byType(ListTile), matching: find.text('Market')),
    );
    final badge = tester.getCenter(find.byType(RouteBadge).first);
    expect((badge.dy - name.dy).abs(), lessThan(8));
  });

  testWidgets('the field stands on an opaque strip, so nothing under the '
      'veil shows through it (A-3)', (tester) async {
    await open(tester, (_) {});

    final strip = tester.widget<ColoredBox>(
      find.byKey(const Key('search-field-row')),
    );
    expect(strip.color.a, 1);
    final field = tester.getRect(find.byType(TextField));
    final row = tester.getRect(find.byKey(const Key('search-field-row')));
    expect(row.left, 0);
    expect(row.top, lessThan(field.top));
  });

  for (final l in Lang.values) {
    testWidgets('a long list at 1.3 times the text stops below the status '
        'bar, under a fade at its top, in ${l.name} (A-15)', (tester) async {
      addTearDown(() => useLang(Lang.en));
      useLang(l);
      tester.view.padding = const FakeViewPadding(top: 96);
      addTearDown(tester.view.resetPadding);
      final many = [
        for (var i = 0; i < 20; i++)
          Place(name: 'Place $i', at: LatLng(49.8 + i / 1000, 24.0)),
      ];
      await open(tester, (_) {}, places: many, textScale: 1.3);
      await tester.tap(find.text(txt.savedToggle));
      await tester.pumpAndSettle();

      final top = 96 / tester.view.devicePixelRatio;
      final list = tester.getRect(find.byKey(const Key('search-scroll-cue')));
      expect(list.top, greaterThanOrEqualTo(top));
      expect(tester.takeException(), isNull);
    });
  }
  // Last: the phone's font it loads stays for the tests after it
  testWidgets("an end's word leads the field whole on a small phone at 1.3 "
      'times the text, its hint still in sight (B-5)', (tester) async {
    // Measured in the phone's own font: the test font's square letters are
    // wider than any word a phone draws
    final roboto = File(
      '${Platform.environment['FLUTTER_ROOT'] ?? '/hdd/flutter/flutter'}'
      '/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    );
    if (!roboto.existsSync()) {
      markTestSkipped('No Roboto in the Flutter SDK at ${roboto.path}');
      return;
    }
    await tester.runAsync(() async {
      final bytes = await roboto.readAsBytes();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    });
    for (final lang in Lang.values) {
      useLang(lang);
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(
        tester,
        (_) {},
        picking: true,
        end: (label: txt.from, icon: Icons.trip_origin),
        textScale: 1.3,
      );

      final field = tester.getRect(find.byType(TextField));
      final word = tester.getRect(find.text(txt.from));
      expect(word.left, greaterThanOrEqualTo(field.left), reason: '$lang');
      expect(word.right, lessThan(field.right), reason: '$lang');
      // The hint beside it whole, not cut to "Stop or…"
      final hint = tester.renderObject<RenderParagraph>(
        find.text(txt.findStop),
      );
      expect(hint.didExceedMaxLines, isFalse, reason: '$lang');
      expect(tester.takeException(), isNull, reason: '$lang');
      await tester.pumpWidget(const SizedBox());
    }
    useLang(Lang.uk);
  });
}
