import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/explain.dart';
import 'package:commuterlviv/src/sheets.dart';
import 'package:commuterlviv/src/strings.dart';
import 'package:commuterlviv/src/walk_speed.dart';

late Api _api;

Widget _sheet({
  VoidCallback? onPassword,
  VoidCallback? onOut,
  VoidCallback? onSignIn,
  bool canChangePassword = true,
  bool routeRefresh = false,
  ValueChanged<bool>? onRouteRefresh,
  bool privateMode = false,
  ValueChanged<bool>? onPrivateMode,
  bool guest = false,
  bool? gpsOnly,
  ValueChanged<bool>? onGpsOnly,
  bool offlineReady = true,
  String? citySize,
  VoidCallback? onDownloadCity,
}) => MaterialApp(
  home: Scaffold(
    body: AccountSheet(
      api: _api,
      server: 'https://example.org',
      followAway: false,
      onFollowAway: (_) {},
      routeRefresh: routeRefresh,
      onRouteRefresh: onRouteRefresh ?? (_) {},
      privateMode: privateMode,
      onPrivateMode: onPrivateMode ?? (_) {},
      guest: guest,
      onSignIn: onSignIn ?? () {},
      gpsOnly: gpsOnly,
      onGpsOnly: onGpsOnly,
      offlineReady: offlineReady,
      citySize: citySize,
      onDownloadCity: onDownloadCity ?? () {},
      onServer: () {},
      onPassword: canChangePassword ? onPassword ?? () {} : null,
      onOut: onOut ?? () {},
    ),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    _api = await Api.open();
  });

  testWidgets('the language, the speeds and the timetable are set on the '
      'settings page itself, with no sheet over it', (tester) async {
    addTearDown(() => useLang(Lang.en));
    useLang(Lang.en);
    tester.view.physicalSize = const Size(1080, 6000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_sheet());

    final usual = _api.walkSpeed;
    await tester.tap(find.byTooltip(txt.faster).first);
    await tester.pump();
    expect(_api.walkSpeed, usual + 0.5);
    expect(find.text(txt.kmh(usual + 0.5)), findsOneWidget);

    final timetable = _api.useTimetable;
    await tester.tap(find.text(txt.useTimetable));
    await tester.pump();
    expect(_api.useTimetable, !timetable);

    await tester.tap(find.text(txt.hurrySpeed));
    await tester.pump();
    expect(_api.hurrySpeed, usual + 1.5);
    expect(find.byType(SpeedStepper), findsNWidgets(2));

    await tester.tap(find.text('Українська'));
    await tester.pump();
    expect(lang, Lang.uk);
    // The page reads in the language chosen at once, and stays open
    expect(find.text(txt.settingsJourneys), findsOneWidget);
    expect(find.byType(AccountSheet), findsOneWidget);
  });

  for (final l in Lang.values) {
    testWidgets('every row fits at 1.3 text scale in ${l.name}, whys behind '
        'their ⓘ', (tester) async {
      addTearDown(() => useLang(Lang.en));
      useLang(l);
      tester.view.physicalSize = const Size(1080, 7000);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await _api.setHurrySpeed(6);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: _sheet(),
        ),
      );

      expect(tester.takeException(), isNull);
      for (final why in [
        txt.walkSpeedHint,
        txt.hurrySpeedHint,
        txt.closeOptionsHint,
        txt.useTimetableHint,
      ]) {
        expect(find.text(why), findsNothing);
        expect(find.byTooltip(why), findsOneWidget);
      }
      // Labels start at the left, as the group's heading
      expect(
        tester.getTopLeft(find.text(txt.walkSpeed)).dx,
        lessThan(tester.getTopLeft(find.text(txt.settingsJourneys)).dx + 1),
      );
    });
  }

  testWidgets('the route refresh switch is off until asked', (tester) async {
    var on = false;
    await tester.pumpWidget(_sheet(onRouteRefresh: (v) => on = v));

    expect(find.text(txt.journeyRefresh), findsOneWidget);
    await tester.tap(find.text(txt.journeyRefresh));

    expect(on, isTrue);
  });

  testWidgets('the password row opens the change', (tester) async {
    var opened = false;
    await tester.pumpWidget(_sheet(onPassword: () => opened = true));

    await tester.scrollUntilVisible(find.text(txt.changePassword), 100);
    await tester.tap(find.text(txt.changePassword));

    expect(opened, isTrue);
  });

  testWidgets('no password row where the service does not allow a change', (
    tester,
  ) async {
    await tester.pumpWidget(_sheet(canChangePassword: false));

    expect(find.text(txt.changePassword), findsNothing);
  });

  testWidgets('sign out is reachable on a short screen', (tester) async {
    tester.view.physicalSize = const Size(360, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var out = false;
    await tester.pumpWidget(_sheet(onOut: () => out = true));

    await tester.ensureVisible(find.text(txt.signOut));
    await tester.tap(find.text(txt.signOut));

    expect(out, isTrue);
  });

  testWidgets('the private switch tells what it does, and flips', (
    tester,
  ) async {
    var on = false;
    await tester.pumpWidget(_sheet(onPrivateMode: (v) => on = v));

    expect(find.text(txt.privateMode), findsOneWidget);
    expect(find.text(txt.privateModeHint), findsOneWidget);
    await tester.ensureVisible(find.text(txt.privateMode));
    await tester.pump();
    await tester.tap(find.text(txt.privateMode));

    expect(on, isTrue);
  });

  testWidgets('in private mode the route update stays hidden', (tester) async {
    await tester.pumpWidget(_sheet(privateMode: true));

    expect(find.text(txt.privateMode), findsOneWidget);
    expect(find.text(txt.journeyRefresh), findsNothing);
  });

  testWidgets('the GPS-only switch shows in private mode, and flips', (
    tester,
  ) async {
    var on = false;
    await tester.pumpWidget(
      _sheet(privateMode: true, gpsOnly: false, onGpsOnly: (v) => on = v),
    );

    expect(find.text(txt.gpsOnly), findsOneWidget);
    // What it does is a hint behind its ⓘ, not a sentence under the row
    expect(find.text(txt.gpsOnlyHint), findsNothing);
    expect(find.byTooltip(txt.gpsOnlyHint), findsOneWidget);
    await tester.ensureVisible(find.text(txt.gpsOnly));
    await tester.pump();
    await tester.tap(find.text(txt.gpsOnly));

    expect(on, isTrue);
  });

  testWidgets('the GPS-only switch hides without a choice, or online', (
    tester,
  ) async {
    // No choice where the platform offers none, as on iOS.
    await tester.pumpWidget(_sheet(privateMode: true));

    expect(find.text(txt.gpsOnly), findsNothing);

    // The switch belongs to the private section.
    await tester.pumpWidget(
      _sheet(privateMode: false, gpsOnly: false, onGpsOnly: (_) {}),
    );

    expect(find.text(txt.gpsOnly), findsNothing);
  });

  testWidgets('private mode says reports are off', (tester) async {
    await tester.pumpWidget(_sheet(privateMode: true));

    expect(find.text(txt.privateNoReports), findsOneWidget);

    await tester.pumpWidget(_sheet(privateMode: false));

    expect(find.text(txt.privateNoReports), findsNothing);
  });

  testWidgets('a guest is told nothing syncs, and signs in, not out', (
    tester,
  ) async {
    var in_ = false;
    await tester.pumpWidget(_sheet(guest: true, onSignIn: () => in_ = true));

    expect(find.text(txt.guest), findsOneWidget);
    await tester.ensureVisible(find.text(txt.signIn));
    await tester.tap(find.text(txt.signIn));

    expect(in_, isTrue);
    expect(find.text(txt.signOut), findsNothing);
  });

  testWidgets('the city download is offered with its size when known', (
    tester,
  ) async {
    var fetched = false;
    await tester.pumpWidget(
      _sheet(
        offlineReady: false,
        citySize: '18.4 MB',
        onDownloadCity: () => fetched = true,
      ),
    );

    expect(find.text(txt.downloadCity), findsOneWidget);
    expect(find.text(txt.cityOnDevice('18.4 MB')), findsOneWidget);
    await tester.ensureVisible(find.text(txt.downloadCity));
    await tester.pump();
    await tester.tap(find.text(txt.downloadCity));

    expect(fetched, isTrue);
  });

  testWidgets('the city download hides once a bundle is held', (tester) async {
    await tester.pumpWidget(_sheet(offlineReady: true));

    expect(find.text(txt.downloadCity), findsNothing);
  });

  testWidgets('the groups stand in the web order, signing out last', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 6000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_sheet());

    final rows = [
      txt.language,
      'Українська',
      'English',
      txt.settingsJourneys,
      txt.walkSpeed,
      txt.hurrySpeed,
      txt.closeOptions,
      txt.useTimetable,
      txt.journeyRefresh,
      txt.followAway,
      txt.settingsPrivacy,
      txt.privateMode,
      txt.settingsServer,
      txt.server,
      txt.changePassword,
      txt.signOut,
    ];
    final tops = [for (final r in rows) tester.getTopLeft(find.text(r)).dy];
    expect(tops, [...tops]..sort());
  });

  testWidgets('hurrying is turned on its row, its pace beside the switch, '
      'adding no row (A-14)', (tester) async {
    addTearDown(() => useLang(Lang.en));
    useLang(Lang.en);
    tester.view.physicalSize = const Size(1080, 6000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_sheet());
    final close = tester.getTopLeft(find.text(txt.closeOptions)).dy;

    await tester.tap(find.byType(Switch).first);
    await tester.pump();

    expect(find.byType(SpeedStepper), findsNWidgets(2));
    final pace = tester.getCenter(find.byType(SpeedStepper).last).dy;
    final turn = tester.getCenter(find.byType(Switch).first).dy;
    expect((pace - turn).abs(), lessThan(2));
    expect(tester.getTopLeft(find.text(txt.closeOptions)).dy, close);
  });

  testWidgets('no settings row has a leading icon, so the labels stand in '
      'one column (A-18)', (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_sheet(privateMode: true, offlineReady: false));

    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
      expect(tile.leading, isNull);
    }
    for (final row in tester.widgetList<SwitchRow>(find.byType(SwitchRow))) {
      expect(row.leading, isNull);
    }
  });

  testWidgets(
    'a tap on the empty space of a switch row turns nothing; the label '
    'and the switch do (B-1)',
    (tester) async {
      addTearDown(() => useLang(Lang.en));
      useLang(Lang.en);
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_sheet());

      final close = _api.closeOptions;
      final row = find.ancestor(
        of: find.text(txt.closeOptions),
        matching: find.byType(SwitchRow),
      );
      final turn = find.descendant(of: row, matching: find.byType(Switch));
      final why = find.descendant(
        of: row,
        matching: find.byIcon(Icons.info_outline),
      );
      final gap = Offset(
        (tester.getTopRight(why).dx + tester.getTopLeft(turn).dx) / 2,
        tester.getCenter(turn).dy,
      );
      expect(
        tester.getTopLeft(turn).dx - tester.getTopRight(why).dx,
        greaterThan(40),
      );
      await tester.tapAt(gap);
      await tester.pump();
      expect(_api.closeOptions, close);

      await tester.tap(find.text(txt.closeOptions));
      await tester.pump();
      expect(_api.closeOptions, !close);

      await tester.tap(turn);
      await tester.pump();
      expect(_api.closeOptions, close);

      // Hurrying's row too: its empty middle, left of the dimmed stepper
      final hurry = _api.hurrySpeed;
      final label = tester.getTopRight(find.text(txt.hurrySpeed));
      final stepper = tester.getTopLeft(find.byType(SpeedStepper).last);
      await tester.tapAt(
        Offset(
          (label.dx + stepper.dx) / 2 + 20,
          tester.getCenter(find.text(txt.hurrySpeed)).dy,
        ),
      );
      await tester.pump();
      expect(_api.hurrySpeed, hurry);
    },
  );
}
