import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/main.dart';
import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/home.dart';
import 'package:commuterlviv/src/map_theme.dart';
import 'package:commuterlviv/src/sign_in.dart';
import 'package:commuterlviv/src/strings.dart';

import 'real_server.dart';

/// Material's index of Monday, the first day of its week from Sunday
const _monday = 1;

void main() {
  testWidgets("Flutter's own words and the week follow the app's language, "
      'also when it changes', (tester) async {
    useLang(Lang.uk);
    addTearDown(() => useLang(Lang.uk));
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final api = await Api.open();

    // The test binding refuses every request, so no session resumes and the
    // app stays on the sign-in screen
    await tester.pumpWidget(CommuterLvivApp(api: api));
    await tester.pumpAndSettle();
    MaterialLocalizations words() =>
        MaterialLocalizations.of(tester.element(find.byType(SignInScreen)));

    expect(words().backButtonTooltip, 'Назад');
    expect(words().datePickerHelpText, 'Вибрати дату');
    expect(words().firstDayOfWeekIndex, _monday);

    useLang(Lang.en);
    await tester.pumpAndSettle();

    expect(words().backButtonTooltip, 'Back');
    expect(words().datePickerHelpText, 'Select date');
  });

  testWidgets('an offline guest opens on the city it kept', (tester) async {
    allowRealHttp();
    useLang(Lang.uk);
    addTearDown(() => useLang(Lang.uk));
    SharedPreferences.setMockInitialValues({
      'commuterlviv.base': 'http://127.0.0.1:1',
      'commuterlviv.accounts': false,
      'commuterlviv.catalog': jsonEncode({'routes': [], 'stops': []}),
      'commuterlviv.catalog.tag': '"city"',
    });
    FlutterSecureStorage.setMockInitialValues({});
    // No hostname lookup: the style and tiles are refused on loopback
    setTileOrigin('http://127.0.0.1:1');
    addTearDown(() => setTileOrigin(null));
    final api = await Api.open();

    await tester.pumpWidget(CommuterLvivApp(api: api));
    await pumpUntil(
      tester,
      () =>
          tester.any(find.byType(HomeScreen)) ||
          tester.any(find.byType(SignInScreen)),
    );

    // No session, no network: the last health answer and the held city let a
    // guest in, as the docs say.
    expect(find.byType(SignInScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);

    // Stop the socket's retry timer before the binding checks for leaks, and
    // let a connection that was already refused finish.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();
  });
}
