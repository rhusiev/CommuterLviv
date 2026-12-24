import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/eta.dart';
import 'package:commuterlviv/src/hurry_pill.dart';
import 'package:commuterlviv/src/end_field.dart' show EndField, endIcon;
import 'package:commuterlviv/src/search_field.dart';
import 'package:commuterlviv/src/journey_option.dart';
import 'package:commuterlviv/src/journey_options.dart';
import 'package:commuterlviv/src/journey_panel.dart';
import 'package:commuterlviv/src/leave.dart';
import 'package:commuterlviv/src/leave_picker.dart';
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
  ValueListenable<bool>? inSight,
  Journey? following,
  Journey? followingLive,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  FlutterSecureStorage.setMockInitialValues({});
  final api = await Api.open();
  if (server != null) await api.setBase(server);
  api.leave.hold(leaveAt == null ? null : _leavingAt(leaveAt));
  var folded = false;
  var asking = ask;
  await tester.pumpWidget(
    MaterialApp(
      // As the app's own: Flutter's words localize in its own locale
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('en', 'GB'), Locale('uk')],
      home: Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: inSight ?? ValueNotifier(true),
          builder: (context, shown, _) => StatefulBuilder(
            builder: (context, setState) => JourneyPanel(
              inSight: shown,
              following: following,
              followingLive: followingLive,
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
              onFollow: (_, _, _) {},
              ask: asking,
              onAsked: () => setState(() {
                asking = false;
                onAsked?.call();
              }),
            ),
          ),
        ),
      ),
    ),
  );
  return api;
}

/// [at], unix seconds, as the leave day and time a rider sets: to the minute
Leaving _leavingAt(int at) {
  final t = DateTime.fromMillisecondsSinceEpoch(at * 1000);
  return Leaving(t, t.hour * 60 + t.minute);
}

/// The leave time's field and what is typed in it
final _timeField = find.descendant(
  of: find.byType(LeaveTime),
  matching: find.byType(TextField),
);
String _timeTyped(WidgetTester tester) =>
    tester.widget<TextField>(_timeField).controller!.text;
String? _timeHint(WidgetTester tester) =>
    tester.widget<TextField>(_timeField).decoration!.hintText;

/// The day chip that reads [text]
Finder _day(String text) => find.widgetWithText(ChoiceChip, text);
bool _picked(WidgetTester tester, String text) =>
    tester.widget<ChoiceChip>(_day(text)).selected;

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
Finder get _length => find.text(txt.minutes(12));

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
Finder get _card => find.ancestor(of: _length, matching: find.byType(Card));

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
  testWidgets('empty today, the time reads Now and leaves now', (tester) async {
    final api = await pump(tester);

    expect(find.text(txt.departAt), findsOneWidget);
    expect(_timeTyped(tester), '');
    expect(_timeHint(tester), txt.now);
    expect(_picked(tester, txt.today), isTrue);
    expect(find.byTooltip(txt.clearTime), findsNothing);
    expect(api.leave.open(DateTime.now()), isNull);
  });

  testWidgets('tomorrow at 09:00 is a tap on Tomorrow, the time typed and '
      'Find, with no dialog', (tester) async {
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

    await tester.tap(_day(txt.tomorrow));
    await tester.pump();
    await tester.tap(_timeField);
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
    await tester.enterText(_timeField, '0900');
    await tester.pump();
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);

    final now = DateTime.now();
    final nine = DateTime(now.year, now.month, now.day + 1, 9);
    expect(
      asked.single.queryParameters['at'],
      '${nine.millisecondsSinceEpoch ~/ 1000}',
    );
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(find.byType(TimePickerDialog), findsNothing);
  });

  testWidgets('the time is on the 24 h clock, typed or stepped, in both '
      'languages', (tester) async {
    for (final lang in Lang.values) {
      useLang(lang);
      // A fresh panel, not the last one's field
      await tester.pumpWidget(const SizedBox());
      final at = DateTime.now().add(const Duration(days: 1));
      final evening = DateTime(at.year, at.month, at.day, 21, 30);
      final api = await pump(
        tester,
        leaveAt: evening.millisecondsSinceEpoch ~/ 1000,
      );
      expect(_timeTyped(tester), '21:30', reason: '$lang');

      await tester.tap(find.byTooltip(txt.later));
      await tester.pump();
      expect(_timeTyped(tester), '21:45', reason: '$lang');
      expect(api.leave.open(DateTime.now())?.time, 21 * 60 + 45);
      expect(find.textContaining(RegExp(r'\b(AM|PM)\b')), findsNothing);

      await tester.enterText(_timeField, '1730');
      await tester.pump();
      expect(api.leave.open(DateTime.now())?.time, 17 * 60 + 30);
    }
    useLang(Lang.uk);
  });

  testWidgets('picking a day sets no time, and Find says a time is needed', (
    tester,
  ) async {
    final api = await pump(
      tester,
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    final find0 = find.widgetWithText(FilledButton, txt.findJourney);
    final before = tester.getRect(find0);

    await tester.tap(_day(txt.tomorrow));
    await tester.pump();

    expect(_picked(tester, txt.tomorrow), isTrue);
    expect(_timeTyped(tester), '');
    // The day goes on to its time: the field, typed in, shows the format,
    // and left empty asks for a time
    expect(_timeHint(tester), '07:30');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(_timeHint(tester), txt.timeNeeded);
    final tomorrow = dayAhead(DateTime.now(), 1);
    expect(api.leave.open(DateTime.now()), Leaving(tomorrow, null));
    expect(tester.widget<FilledButton>(find0).onPressed, isNull);
    expect(find.text(txt.setTimeFirst), findsOneWidget);
    // Nothing moves as the day changes
    expect(tester.getRect(find0), before);

    await tester.enterText(_timeField, '10:15');
    await tester.pump();
    expect(tester.widget<FilledButton>(find0).onPressed, isNotNull);
    expect(tester.getRect(find0), before);
  });

  testWidgets('a time typed short is shown on the clock, and what is not a '
      'time stays as typed, marked, and holds Find', (tester) async {
    await pump(
      tester,
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    final find0 = find.widgetWithText(FilledButton, txt.findJourney);
    final before = tester.getRect(find0);
    await tester.tap(_day(txt.tomorrow));
    await tester.pump();

    await tester.enterText(_timeField, '7:5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(_timeTyped(tester), '07:05');
    expect(tester.widget<FilledButton>(find0).onPressed, isNotNull);

    await tester.enterText(_timeField, '2599');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    // Read as a clock, as on the web, and said right over the field, the
    // day chips left in sight: another day may be the fix
    expect(_timeTyped(tester), '25:99');
    expect(find.text(txt.badTime), findsOneWidget);
    final field = tester.getRect(_timeField);
    final said = tester.getRect(find.text(txt.badTime));
    expect(field.top - said.bottom, inInclusiveRange(0, 16));
    expect(said.left, greaterThanOrEqualTo(field.left));
    for (final day in [txt.today, txt.tomorrow]) {
      expect(said.overlaps(tester.getRect(_day(day))), isFalse);
    }
    expect(tester.widget<FilledButton>(find0).onPressed, isNull);
    expect(tester.getRect(find0), before);

    await tester.enterText(_timeField, '0730');
    await tester.pump();
    expect(find.text(txt.badTime), findsNothing);
    expect(tester.widget<FilledButton>(find0).onPressed, isNotNull);
  });

  testWidgets('the empty time field shows the format to type while typed in', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text(txt.now), findsOneWidget);

    await tester.tap(_timeField);
    await tester.pump();

    expect(find.text('07:30'), findsOneWidget);
    expect(find.text(txt.now), findsNothing);
  });

  testWidgets('the day chips and the time are the same shape as the ends', (
    tester,
  ) async {
    await pump(tester);

    ShapeBorder? drawn(Finder of) => tester
        .widget<Material>(
          find.descendant(of: of, matching: find.byType(Material)).first,
        )
        .shape;
    expect(drawn(find.byType(OutlinedButton).first), isA<StadiumBorder>());
    for (final chip in find.byType(ChoiceChip).evaluate()) {
      expect(drawn(find.byWidget(chip.widget)), isA<StadiumBorder>());
    }
    final border = tester.widget<TextField>(_timeField).decoration!.border;
    expect(
      (border! as OutlineInputBorder).borderRadius.topLeft.x,
      greaterThanOrEqualTo(kMinInteractiveDimension / 2),
    );
  });

  testWidgets('the cross on the time leaves now, not the time it was pressed', (
    tester,
  ) async {
    final now = DateTime.now();
    final later = now.add(const Duration(minutes: 30));
    final at = later.millisecondsSinceEpoch ~/ 1000;
    final api = await pump(tester, leaveAt: at);
    expect(_timeTyped(tester), clockTime(at));

    await tester.tap(find.byTooltip(txt.clearTime));
    await tester.pumpAndSettle();

    expect(_timeTyped(tester), '');
    expect(find.byTooltip(txt.clearTime), findsNothing);
    // After 23:30 the time falls on tomorrow, and clearing it keeps that day.
    final sameDay = later.day == now.day;
    expect(
      api.leave.open(DateTime.now()),
      sameDay ? isNull : Leaving(later, null),
    );
  });

  testWidgets('clearing the time keeps the day', (tester) async {
    final later = DateTime.now().add(const Duration(days: 2));
    final api = await pump(
      tester,
      leaveAt: later.millisecondsSinceEpoch ~/ 1000,
    );
    final day = txt.shortDay(later);
    expect(_picked(tester, day), isTrue);

    await tester.tap(find.byTooltip(txt.clearTime));
    await tester.pumpAndSettle();

    expect(_timeTyped(tester), '');
    expect(_picked(tester, day), isTrue);
    expect(
      api.leave.open(DateTime.now()),
      Leaving(DateUtils.dateOnly(later), null),
    );
  });

  testWidgets('a time passed says so before the ends are set', (tester) async {
    final hourAgo = DateTime.now().subtract(const Duration(hours: 1));
    if (hourAgo.day != DateTime.now().day) return;
    await pump(tester);

    await tester.enterText(_timeField, clockOf(hourAgo.hour * 60));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(find.text(txt.pastTimeFirst), findsOneWidget);
    expect(find.text(txt.setBothEnds), findsNothing);
  });

  testWidgets('a later day is one step away, under a chip named for it', (
    tester,
  ) async {
    final api = await pump(tester);

    await tester.tap(_day(txt.otherDay));
    await tester.pumpAndSettle();
    final third = dayAhead(DateTime.now(), 2);
    expect(find.byType(Dialog), findsNothing);
    // Titled, with a way out, and from the day after tomorrow to the last the
    // server plans, a week a row
    expect(find.text(txt.otherDayTitle), findsOneWidget);
    expect(find.byTooltip(txt.close), findsOneWidget);
    final days = [
      for (var i = 2; i <= lastDay; i++)
        find.bySemanticsLabel(txt.shortDay(dayAhead(DateTime.now(), i))),
    ];
    for (final d in days) {
      expect(d, findsOneWidget);
    }
    final rows = {for (final d in days) tester.getRect(d).top.round()};
    expect(rows.length, lessThanOrEqualTo(5));
    for (final d in days) {
      expect(tester.getRect(d).height, greaterThanOrEqualTo(_tapPx));
    }
    await tester.tap(find.bySemanticsLabel(txt.shortDay(third)));
    await tester.pumpAndSettle();

    expect(_picked(tester, txt.shortDay(third)), isTrue);
    expect(_timeTyped(tester), '');
    expect(api.leave.open(DateTime.now()), Leaving(third, null));
    // A day with no time goes on to its time
    expect(tester.widget<TextField>(_timeField).focusNode!.hasFocus, isTrue);
  });

  testWidgets('the leave rows keep their place and their size in every '
      'state, on a small phone at 1.3 times the text', (tester) async {
    for (final lang in Lang.values) {
      useLang(lang);
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(
        tester,
        catalog: _twoLines,
        from: const LatLng(49.84, 24.03),
        to: const LatLng(49.81, 24.05),
      );
      final today = _day(txt.today);
      final find0 = find.widgetWithText(FilledButton, txt.findJourney);
      List<Rect> rects() => [
        tester.getRect(today),
        tester.getRect(_timeField),
        tester.getRect(find0),
      ];
      final before = rects();
      for (final r in [...before, tester.getRect(_day(txt.otherDay))]) {
        expect(r.height, greaterThanOrEqualTo(_tapPx), reason: '$lang');
      }

      await tester.tap(_day(txt.tomorrow));
      await tester.pump();
      expect(rects(), before, reason: '$lang tomorrow');
      await tester.enterText(_timeField, '0900');
      await tester.pump();
      expect(rects(), before, reason: '$lang typed');
      await tester.tap(_day(txt.otherDay));
      await tester.pumpAndSettle();
      final last = dayAhead(DateTime.now(), lastDay);
      await tester.tap(find.bySemanticsLabel(txt.shortDay(last)));
      await tester.pumpAndSettle();
      expect(rects(), before, reason: '$lang other day');
      await tester.tap(find.byTooltip(txt.clearTime));
      await tester.pump();
      expect(rects(), before, reason: '$lang cleared');
      // Nothing overflowed on the way: an overflow fails the test as it is
      // laid out
    }
    useLang(Lang.uk);
  });

  testWidgets('a journey\'s pace starts at the usual one and never '
      'changes it', (tester) async {
    await pump(tester, prefs: {'commuterlviv.walk': 7.5});
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    Finder sheet(Finder f) =>
        find.descendant(of: find.byType(JourneyOptions), matching: f);
    expect(sheet(find.text(txt.kmh(7.5))), findsOneWidget);
    final back = find.byTooltip(txt.backToUsual(txt.kmh(7.5)));
    expect(back, findsNothing);

    // The options' own +, not the leave time's under the sheet
    final faster = find.descendant(
      of: find.byType(JourneyOptions),
      matching: find.widgetWithIcon(IconButton, Icons.add),
    );
    await tester.tap(faster);
    await tester.pump();
    expect(sheet(find.text(txt.kmh(8))), findsOneWidget);
    // The trigger under the sheet names the pace changed, in words
    expect(
      find.descendant(
        of: find.byType(JourneyPanel),
        matching: find.text(txt.kmh(8)),
      ),
      findsOneWidget,
    );
    expect(tester.widget<IconButton>(faster).onPressed, isNull);
    // How the rider feels now is not how they usually walk
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('commuterlviv.walk'), 7.5);

    await tester.tap(back);
    await tester.pump();
    expect(sheet(find.text(txt.kmh(7.5))), findsOneWidget);
    expect(back, findsNothing);
  });

  testWidgets('a leave time is now again after an hour under another tab', (
    tester,
  ) async {
    final at = DateTime.now().add(const Duration(days: 1));
    final sight = ValueNotifier(true);
    final api = await pump(
      tester,
      leaveAt: at.millisecondsSinceEpoch ~/ 1000,
      inSight: sight,
    );
    final clock = clockTime(at.millisecondsSinceEpoch ~/ 1000);

    // A glance at another tab keeps it
    sight.value = false;
    await tester.pump();
    sight.value = true;
    await tester.pump();
    await tester.pump();
    expect(_timeTyped(tester), clock);

    sight.value = false;
    await tester.pump();
    api.leave.leftAt(DateTime.now().subtract(HeldLeave.awayFor));
    sight.value = true;
    await tester.pump();
    await tester.pump();
    expect(_timeTyped(tester), '');
    expect(_picked(tester, txt.today), isTrue);
  });

  testWidgets('a usual speed out of range is the service\'s own', (
    tester,
  ) async {
    await pump(tester, prefs: {'commuterlviv.walk': 30.0});
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    expect(find.text(txt.kmh(walkKmh.usual)), findsOneWidget);
  });

  testWidgets('a leave time is now again after long out of sight', (
    tester,
  ) async {
    final at = DateTime.now().add(const Duration(days: 1));
    final api = await pump(tester, leaveAt: at.millisecondsSinceEpoch ~/ 1000);
    final clock = clockTime(at.millisecondsSinceEpoch ~/ 1000);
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
    expect(_timeTyped(tester), clock);

    // The notification shade does not put the planner out of sight, so no
    // time away is counted from it
    go([AppLifecycleState.inactive]);
    expect(api.leave.back(DateTime.now().add(HeldLeave.awayFor)), isFalse);
    go([AppLifecycleState.resumed]);
    await tester.pump();
    expect(_timeTyped(tester), clock);

    go(away);
    api.leave.leftAt(DateTime.now().subtract(HeldLeave.awayFor));
    go(back);
    await tester.pump();
    expect(_timeTyped(tester), '');
    expect(_picked(tester, txt.today), isTrue);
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

    await tester.tap(find.widgetWithText(FilledButton, txt.useTimetable));
    await pumpUntil(tester, () => asked.length > 1);
    expect(asked.last.queryParameters['timetable'], isNot('0'));
    // The timetable has no ride either, which the rider is told
    await pumpUntil(tester, () => tester.any(find.text(txt.onNoRide)));
    expect(find.text(txt.offNoRide), findsNothing);

    // A search again, the timetable still on, still says so
    final asks = asked.length;
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.length > asks);
    await pumpUntil(tester, () => tester.any(find.text(txt.onNoRide)));
  });

  testWidgets('a walk alone found with the timetable on says there is no '
      'ride at this time, above it', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(
      () => _serve(asked, walkOnly: true),
    ))!;
    addTearDown(() => server.close(force: true));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      prefs: {'commuterlviv.timetable': true},
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => tester.any(find.text(txt.noRideNow)));

    expect(find.text(txt.offNoRide), findsNothing);
    expect(
      tester.getRect(find.text(txt.noRideNow)).bottom,
      lessThanOrEqualTo(tester.getRect(find.text(txt.wholeWalk)).top),
    );
  });

  testWidgets('in the options, a choice is checked, and only the timetable\'s '
      'switch and label turn it', (tester) async {
    await pump(tester);
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();

    final chosen = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, txt.prefer(Prefer.fastest)),
    );
    expect(chosen.selected && chosen.showCheckmark == true, isTrue);
    expect(find.text(txt.walkHeading), findsOneWidget);
    final toggle = find.descendant(
      of: find.byType(JourneyOptions),
      matching: find.byType(Switch),
    );
    bool on() => tester.widget<Switch>(toggle).value;
    final was = on();
    final label = tester.getRect(find.text(txt.useTimetable));
    final knob = tester.getRect(toggle);
    // The empty middle of the row does nothing
    await tester.tapAt(
      Offset((label.right + 48 + knob.left) / 2, knob.center.dy),
    );
    await tester.pump();
    expect(on(), was);
    await tester.tap(find.text(txt.useTimetable));
    await tester.pump();
    expect(on(), !was);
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
    final button = find.widgetWithText(FilledButton, txt.useTimetable);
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

  testWidgets('a leave time no longer ahead at the search is searched as '
      'now', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    final api = await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    // The minute it is: held to the minute, a time set seconds ahead is no
    // longer ahead by the time the panel reads the wall clock again
    final now = DateTime.now();
    await tester.enterText(_timeField, clockOf(now.hour * 60 + now.minute));
    await tester.pump();
    expect(_timeTyped(tester), isNot(''));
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

  testWidgets('a type left out in the options is sent, and searched again', (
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
    // The sheet hides the panel from a screen reader until it closes
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    // The summary names what is ridden, not the type left out: the trigger
    // shows the ridden types' icons and says the sentence
    final trigger = find.bySemanticsLabel(
      RegExp(RegExp.escape(txt.allBut(['tram']))),
    );
    expect(trigger, findsOneWidget);
    expect(
      find.descendant(of: trigger, matching: find.byType(ModeIcon)),
      findsNWidgets(2),
    );

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, txt.kinds['bus']!));
    await pumpUntil(tester, () => asked.length == 3);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    final only = find.bySemanticsLabel(
      RegExp(RegExp.escape(txt.onlyKind('trolleybus'))),
    );
    expect(only, findsOneWidget);
    expect(
      find.descendant(of: only, matching: find.byType(ModeIcon)),
      findsOneWidget,
    );
  });

  testWidgets('a ridden type\'s check stands before its icon, not over it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();

    final bus = find.widgetWithText(FilterChip, txt.kinds['bus']!);
    final check = tester.getRect(
      find.descendant(of: bus, matching: find.byIcon(Icons.check)),
    );
    final icon = tester.getRect(
      find.descendant(of: bus, matching: find.byType(ModeIcon)),
    );
    expect(check.right, lessThanOrEqualTo(icon.left));
  });

  testWidgets('editing the ends hides the options until the search is done', (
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

    await tester.tap(find.byTooltip(txt.editEnds));
    await tester.pump();
    expect(_length, findsNothing);
    expect(find.byType(EndField), findsNWidgets(2));

    await tester.tap(find.byTooltip(txt.done));
    await tester.pump();
    expect(_length, findsWidgets);
  });

  testWidgets('turning the timetable off in the options searches again '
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
    // For this journey only: the settings keep the rider's own choice
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('commuterlviv.timetable'), isNull);
  });

  testWidgets('results for another day say so', (tester) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    allowRealHttp();
    final server = (await tester.runAsync(() => _serve([])))!;
    addTearDown(() => server.close(force: true));
    final at = DateTime.now().add(const Duration(days: 1));
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      leaveAt: at.millisecondsSinceEpoch ~/ 1000,
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => tester.any(find.text(txt.minutes(12))));

    final clock = clockTime(at.millisecondsSinceEpoch ~/ 1000);
    // The day and time by a clock, no "Leave:", and not amber: amber is
    // the timetable's and warnings'
    final said = find.text('${txt.tomorrow} $clock');
    expect(said, findsOneWidget);
    expect(find.textContaining('${txt.departAt}:'), findsNothing);
    expect(tester.widget<Text>(said).style?.color, isNot(Colors.amber));
    expect(
      find.descendant(
        of: find.ancestor(of: said, matching: find.byType(Row)).first,
        matching: find.byIcon(Icons.schedule),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a long list has Edit at its foot too, and Find after results '
      'is a quiet act, not a disabled grey', (tester) async {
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
    await pumpUntil(tester, () => tester.any(_length));
    await tester.tap(_length);
    await tester.pumpAndSettle();

    final foot = find.widgetWithText(FilledButton, txt.editEnds);
    expect(foot, findsOneWidget);
    expect(find.byIcon(Icons.search), findsWidgets);
    await tester.ensureVisible(foot);
    await tester.pumpAndSettle();
    await tester.tap(foot);
    await tester.pumpAndSettle();
    expect(_timeField, findsOneWidget);
  });

  testWidgets('with an option open on a short screen, the foot\'s Edit is '
      'in sight without scrolling', (tester) async {
    tester.view.physicalSize = const Size(360, 460);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    await pumpUntil(tester, () => tester.any(_length));
    await tester.tap(_length);
    await tester.pumpAndSettle();

    final foot = find.widgetWithText(FilledButton, txt.editEnds);
    expect(foot.hitTestable(), findsOneWidget);
    final panel = tester.getRect(find.byType(JourneyPanel));
    expect(tester.getRect(foot).bottom, lessThanOrEqualTo(panel.bottom));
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
    // No saved place yet: the Saved toggle says how to save one
    await tester.tap(find.text(txt.savedToggle));
    await tester.pump();
    expect(find.text(txt.noSavedYet), findsOneWidget);
    expect(find.text(txt.howToSave), findsOneWidget);
    await tester.tap(find.text(txt.savedToggle));
    await tester.pump();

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
    expect(Arrival.fromJson(at).ends, isFalse);
    expect(Arrival.fromJson({...at, 'ends': true}).ends, isTrue);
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

  testWidgets('a picked option keeps its notes and hurry as pills that '
      'explain on a tap', (tester) async {
    await searched(tester, confidence: 'terminus');
    await toggle(tester);
    // No paragraph under the pills: the why is one tap away
    expect(find.text(txt.terminusWhy), findsNothing);
    expect(find.textContaining(txt.hurryHint), findsNothing);

    final note = find.widgetWithText(NotePill, txt.terminusPart);
    expect(note, findsOneWidget);
    final tip = find.descendant(of: note, matching: find.byType(InkWell));
    expect(tip, findsOneWidget);
    await _tapOn(tester, tip);
    // A floating bubble, not a dialog asking for OK; a tap closes it
    expect(find.byType(Dialog), findsNothing);
    expect(find.text(txt.terminusWhy), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text(txt.terminusWhy), findsNothing);

    await _tapOn(tester, find.byType(HurryPill).last);
    expect(find.textContaining(txt.hurryHint), findsOneWidget);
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
    // the summary, the hurry and the ride's note, the two stops, the line
    // and the backups
    expect(_targets(tester).toSet(), hasLength(7));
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
    // Open, the breakdown says the wait once: the strip is folded away
    expect(onCard(find.text(txt.minutes(3))), findsOneWidget);
    expect(tip(txt.rideLeg(7)), findsOneWidget);
  });

  for (final lang in Lang.values) {
    testWidgets('a picked option lays out every row on a small phone at 1.3 '
        'times the text, a ride\'s note on a line of its own, $lang', (
      tester,
    ) async {
      useLang(lang);
      addTearDown(() => useLang(Lang.uk));
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await searched(tester, confidence: 'terminus', wait: 180);
      await toggle(tester);

      // An overflow fails the test as it is laid out; the note stays whole
      final note = find.widgetWithText(NotePill, txt.terminusPart);
      expect(note, findsOneWidget);
      expect(
        tester.getRect(note).right,
        lessThanOrEqualTo(tester.getRect(_card).right),
      );
    });
  }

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
    expect(find.text(txt.backups), findsNothing);
    await _tapOn(tester, find.widgetWithText(TextButton, txt.backupCount(1)));
    await _tapOn(tester, find.byTooltip(txt.showJourney).last);
    await pumpUntil(tester, () => find.text(txt.backups).evaluate().isEmpty);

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

  testWidgets('a search is reported from a button that says what it sends '
      'and to whom', (tester) async {
    allowRealHttp();
    final server = (await tester.runAsync(() => _serve([])))!;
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

    expect(find.widgetWithText(FilledButton, txt.report), findsOneWidget);
    expect(
      _in(Lang.en, () => txt.report),
      'Send the results and live data to the developers',
    );
    expect(
      _in(Lang.uk, () => txt.report),
      'Надіслати результати й живі дані розробникам',
    );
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

  testWidgets('options to leave now are found again after a minute away', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final sight = ValueNotifier(true);
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    final api = await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
      inSight: sight,
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);
    await pumpQuiet(tester);

    // A glance at another tab keeps them
    sight.value = false;
    await tester.pump();
    sight.value = true;
    await pumpQuiet(tester);
    expect(asked, hasLength(1));

    sight.value = false;
    await tester.pump();
    api.leave.leftAt(DateTime.now().subtract(const Duration(seconds: 61)));
    sight.value = true;
    await pumpUntil(tester, () => asked.length > 1);
    await pumpQuiet(tester);

    expect(asked, hasLength(2));
    expect(asked.last.queryParameters.containsKey('at'), isFalse);
  });

  testWidgets('options found again reopen the one open and hide the old '
      'times meanwhile', (tester) async {
    allowRealHttp();
    final asked = <Uri>[];
    final gate = Completer<void>();
    final sight = ValueNotifier(true);
    final server = (await tester.runAsync(
      () => _serve(asked, holdSecond: () => gate.future),
    ))!;
    addTearDown(() => server.close(force: true));
    final api = await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
      inSight: sight,
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);
    await pumpQuiet(tester);
    await _tapOn(tester, _length);
    expect(find.byIcon(Icons.expand_less), findsOneWidget);

    sight.value = false;
    await tester.pump();
    api.leave.leftAt(DateTime.now().subtract(const Duration(seconds: 61)));
    sight.value = true;
    await pumpUntil(tester, () => asked.length > 1);
    await tester.pump();

    expect(_length.hitTestable(), findsNothing);
    gate.complete();
    await pumpUntil(tester, () => tester.any(_length.hitTestable()));
    await pumpQuiet(tester);
    expect(find.byIcon(Icons.expand_less), findsOneWidget);
  });

  testWidgets('options a journey is followed from stay after a minute away', (
    tester,
  ) async {
    allowRealHttp();
    final asked = <Uri>[];
    final sight = ValueNotifier(true);
    final server = (await tester.runAsync(() => _serve(asked)))!;
    addTearDown(() => server.close(force: true));
    final api = await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
      inSight: sight,
      following: Journey.fromJson(_journey(_ride(1, 900))),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);
    await pumpQuiet(tester);

    sight.value = false;
    await tester.pump();
    api.leave.leftAt(DateTime.now().subtract(const Duration(seconds: 61)));
    sight.value = true;
    await pumpQuiet(tester);

    expect(asked, hasLength(1));
  });

  testWidgets('the option followed is marked, with the live wait', (
    tester,
  ) async {
    useLang(Lang.en);
    addTearDown(() => useLang(Lang.uk));
    allowRealHttp();
    final asked = <Uri>[];
    final server = (await tester.runAsync(() => _serve(asked, wait: 120)))!;
    addTearDown(() => server.close(force: true));
    // The served option as planned, and as the follow card has it now: its
    // ride 3 min later, so 5 min waited at the stop rather than 2
    final planned = _ride(0, 180, arr: 660);
    final live = _ride(0, 360, arr: 840);
    await pump(
      tester,
      server: 'http://${server.address.host}:${server.port}',
      catalog: _twoLines,
      from: const LatLng(49.84, 24.03),
      to: const LatLng(49.81, 24.05),
      following: Journey.fromJson(_journey(planned, walk: _walk45m)),
      followingLive: Journey.fromJson(_journey(live, walk: _walk45m)),
    );
    await tester.tap(find.text(txt.findJourney));
    await pumpUntil(tester, () => asked.isNotEmpty);
    await pumpQuiet(tester);

    expect(find.text(txt.followingIt), findsOneWidget);
    expect(find.text(txt.waitLeg(5)), findsOneWidget);
    await _tapOn(tester, find.text(txt.followingIt));
    expect(find.text(txt.follow), findsNothing);
    expect(find.text(txt.followingIt), findsOneWidget);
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
  // Last: the phone's font it loads stays for the tests after it
  testWidgets('the timetable\'s label takes the free width of its row, at '
      '1.3 times the text, in either language', (tester) async {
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
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = const Size(411, 914);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester);
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      final label = find.descendant(
        of: find.byType(JourneyOptions),
        matching: find.text(txt.useTimetable),
      );
      final hint = tester.getRect(
        find.descendant(
          of: find.byType(JourneyOptions),
          matching: find.byTooltip(txt.timetableWhy),
        ),
      );
      final knob = tester.getRect(
        find.descendant(
          of: find.byType(JourneyOptions),
          matching: find.byType(Switch),
        ),
      );
      final text = tester.renderObject<RenderParagraph>(label);
      final whole =
          text.getMaxIntrinsicWidth(double.infinity) <= text.size.width + 0.5;
      // On one line, or wrapped with nothing left between its hint and the
      // switch: no room is kept empty while it breaks
      expect(whole || knob.left - hint.right < 8, isTrue, reason: '$lang');
      // and never inside a word
      expect(
        text.getMinIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(text.size.width + 0.5),
        reason: '$lang',
      );
    }
    useLang(Lang.uk);
  });

  testWidgets('both ends one place keep Find waiting and say so (A-5)', (
    tester,
  ) async {
    const here = LatLng(49.84, 24.03);
    await pump(tester, from: here, to: here);

    expect(find.text(txt.sameEnds), findsOneWidget);
    final find_ = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(txt.findJourney),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(find_.onPressed, isNull);
  });

  testWidgets('an end put where I am wraps its name, never cut, on a small '
      'phone at 1.3 times the text (B-3)', (tester) async {
    for (final lang in Lang.values) {
      useLang(lang);
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const at = LatLng(49.84, 24.03);
      final name = txt.hereAt('08:31');
      await pump(tester, from: at, named: {at: name});

      final shown = find.descendant(
        of: find.byType(EndField).first,
        matching: find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText() == name,
        ),
      );
      expect(shown, findsOneWidget, reason: '$lang');
      final paragraph = tester.renderObject<RenderParagraph>(shown);
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$lang');
    }
    useLang(Lang.en);
  });

  testWidgets("each end's field is read with its end, and its search sheet "
      'says which end it edits (B-4, B-5)', (tester) async {
    useLang(Lang.en);
    final handle = tester.ensureSemantics();
    await pump(tester);
    for (final (end, word) in [(0, txt.from), (1, txt.to)]) {
      final read = tester
          .getSemantics(
            find
                .descendant(
                  of: find.byType(EndField).at(end),
                  matching: find.byType(OutlinedButton),
                )
                .first,
          )
          .getSemanticsData();
      expect(read.label, contains(word));
      expect(read.label, contains(txt.findStop));
      expect(read.hasAction(SemanticsAction.tap), isTrue);
    }

    await tester.tap(find.byType(EndField).last);
    await tester.pumpAndSettle();
    final field = find.byType(SearchField);
    expect(
      find.descendant(of: field, matching: find.text(txt.to)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: field, matching: find.byIcon(endIcon(End.to))),
      findsOneWidget,
    );
    handle.dispose();
  });
}

/// [said] in [to], the app's language put back after
String _in(Lang to, String Function() said) {
  final was = lang;
  useLang(to);
  final out = said();
  useLang(was);
  return out;
}
