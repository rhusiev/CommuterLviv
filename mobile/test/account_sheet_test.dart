import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/sheets.dart';
import 'package:commuterlviv/src/strings.dart';

Widget _sheet({
  required double? hurry,
  VoidCallback? onSpeed,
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
      server: 'https://example.org',
      speed: 4.5,
      hurry: hurry,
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
      onLanguage: () {},
      onSpeed: onSpeed ?? () {},
      onServer: () {},
      onPassword: canChangePassword ? onPassword ?? () {} : null,
      onOut: onOut ?? () {},
    ),
  ),
);

void main() {
  testWidgets('the speeds row names both speeds and opens their sheet', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(_sheet(hurry: 6, onSpeed: () => opened = true));

    expect(find.text(txt.paces), findsOneWidget);
    expect(find.text(txt.pacesNow(4.5, 6)), findsOneWidget);
    expect(txt.pacesNow(4.5, 6), contains(txt.kmh(6)));
    await tester.tap(find.text(txt.paces));
    expect(opened, isTrue);
  });

  testWidgets('the speeds row says when hurrying is off', (tester) async {
    await tester.pumpWidget(_sheet(hurry: null));

    expect(find.text(txt.pacesNow(4.5, null)), findsOneWidget);
    expect(txt.pacesNow(4.5, null), isNot(txt.pacesNow(4.5, 4.5)));
  });

  testWidgets('the route refresh switch is off until asked', (tester) async {
    var on = false;
    await tester.pumpWidget(_sheet(hurry: null, onRouteRefresh: (v) => on = v));

    expect(find.text(txt.journeyRefresh), findsOneWidget);
    await tester.tap(find.text(txt.journeyRefresh));

    expect(on, isTrue);
  });

  testWidgets('the password row opens the change', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      _sheet(hurry: null, onPassword: () => opened = true),
    );

    await tester.scrollUntilVisible(find.text(txt.changePassword), 100);
    await tester.tap(find.text(txt.changePassword));

    expect(opened, isTrue);
  });

  testWidgets('no password row where the service does not allow a change', (
    tester,
  ) async {
    await tester.pumpWidget(_sheet(hurry: null, canChangePassword: false));

    expect(find.text(txt.changePassword), findsNothing);
  });

  testWidgets('sign out is reachable on a short screen', (tester) async {
    tester.view.physicalSize = const Size(360, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var out = false;
    await tester.pumpWidget(_sheet(hurry: null, onOut: () => out = true));

    await tester.ensureVisible(find.text(txt.signOut));
    await tester.tap(find.text(txt.signOut));

    expect(out, isTrue);
  });

  testWidgets('the private switch tells what it does, and flips', (
    tester,
  ) async {
    var on = false;
    await tester.pumpWidget(_sheet(hurry: null, onPrivateMode: (v) => on = v));

    expect(find.text(txt.privateMode), findsOneWidget);
    expect(find.text(txt.privateModeHint), findsOneWidget);
    await tester.tap(find.text(txt.privateMode));

    expect(on, isTrue);
  });

  testWidgets('in private mode the route update stays hidden', (tester) async {
    await tester.pumpWidget(_sheet(hurry: null, privateMode: true));

    expect(find.text(txt.privateMode), findsOneWidget);
    expect(find.text(txt.journeyRefresh), findsNothing);
  });

  testWidgets('the GPS-only switch shows in private mode, and flips', (
    tester,
  ) async {
    var on = false;
    await tester.pumpWidget(
      _sheet(
        hurry: null,
        privateMode: true,
        gpsOnly: false,
        onGpsOnly: (v) => on = v,
      ),
    );

    expect(find.text(txt.gpsOnly), findsOneWidget);
    expect(find.text(txt.gpsOnlyHint), findsOneWidget);
    await tester.tap(find.text(txt.gpsOnly));

    expect(on, isTrue);
  });

  testWidgets('the GPS-only switch hides without a choice, or online', (
    tester,
  ) async {
    // No choice where the platform offers none, as on iOS.
    await tester.pumpWidget(_sheet(hurry: null, privateMode: true));

    expect(find.text(txt.gpsOnly), findsNothing);

    // The switch belongs to the private section.
    await tester.pumpWidget(
      _sheet(
        hurry: null,
        privateMode: false,
        gpsOnly: false,
        onGpsOnly: (_) {},
      ),
    );

    expect(find.text(txt.gpsOnly), findsNothing);
  });

  testWidgets('private mode says reports are off', (tester) async {
    await tester.pumpWidget(_sheet(hurry: null, privateMode: true));

    expect(find.text(txt.privateNoReports), findsOneWidget);

    await tester.pumpWidget(_sheet(hurry: null, privateMode: false));

    expect(find.text(txt.privateNoReports), findsNothing);
  });

  testWidgets('a guest is told nothing syncs, and signs in, not out', (
    tester,
  ) async {
    var in_ = false;
    await tester.pumpWidget(
      _sheet(hurry: null, guest: true, onSignIn: () => in_ = true),
    );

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
        hurry: null,
        offlineReady: false,
        citySize: '18.4 MB',
        onDownloadCity: () => fetched = true,
      ),
    );

    expect(find.text(txt.downloadCity), findsOneWidget);
    expect(find.text(txt.cityOnDevice('18.4 MB')), findsOneWidget);
    await tester.tap(find.text(txt.downloadCity));

    expect(fetched, isTrue);
  });

  testWidgets('the city download hides once a bundle is held', (tester) async {
    await tester.pumpWidget(_sheet(hurry: null, offlineReady: true));

    expect(find.text(txt.downloadCity), findsNothing);
  });
}
