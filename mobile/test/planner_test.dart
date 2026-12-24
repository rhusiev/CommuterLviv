import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/journey_panel.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/planner.dart';
import 'package:commuterlviv/src/strings.dart';

/// A planner that answers from memory and records what it was asked.
class _Planner implements Planner {
  _Planner(this.options);

  final List<Journey> options;
  int searches = 0;
  int backups = 0;

  @override
  Future<PlanAnswer> plan(
    LatLng? from,
    LatLng to, {
    Aboard? aboard,
    num? at,
    required double speed,
    double? hurry,
    Set<String> avoid = const {},
    bool close = false,
    bool timetable = true,
  }) async {
    searches++;
    return PlanAnswer(options, null);
  }

  @override
  Future<Journey> backup(PlanAnswer held, int option, int leg, int n) async {
    backups++;
    return options[option];
  }
}

Journey _walk() {
  const now = 1000;
  return const Journey(
    dep: now,
    arr: now + 600,
    rides: 0,
    live: false,
    confidence: Confidence.schedule,
    legs: [Leg(kind: 'walk', dep: now, arr: now + 600, a: -1, b: -1)],
  );
}

void main() {
  testWidgets('the panel asks the planner it was given, not the server', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final api = await Api.open();
    final planner = _Planner([_walk()]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JourneyPanel(
            api: api,
            planner: planner,
            catalog: const Catalog(
              routes: [],
              stops: [],
              index: {},
              stopIndex: {},
            ),
            from: const LatLng(49.84, 24.0),
            to: const LatLng(49.85, 24.01),
            picking: null,
            onPick: (_) {},
            folded: false,
            onFold: (_) {},
            onSwap: () {},
            onHere: (_) {},
            onStop: (_) {},
            onLine: (_) {},
            places: const [],
            named: const {},
            onSave: (_, _) {},
            onPlace: (_, _) {},
            onShow: (_) {},
            onFollow: (_, _, _) {},
            ask: false,
            onAsked: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(txt.findJourney));
    await tester.pumpAndSettle();

    expect(planner.searches, 1);
    // A local answer names no search to report
    expect(find.text(txt.report), findsNothing);
  });
}
