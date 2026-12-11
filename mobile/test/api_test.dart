import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/strings.dart';

void main() {
  late Api api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    api = await Api.open();
  });

  test('a refusal is told in the server\'s own words', () {
    expect(api.failure(ApiError('too many places', 400)), 'too many places');
  });

  test('the route refresh is off until asked, and kept once asked', () async {
    expect(api.routeRefresh, isFalse);

    await api.setRouteRefresh(true);
    expect(api.routeRefresh, isTrue);

    await api.setRouteRefresh(false);
    expect(api.routeRefresh, isFalse);
  });

  test('GPS-only is off online and on in private mode, until chosen', () async {
    expect(api.gpsOnly, isFalse);

    await api.setSearchMode(SearchMode.private);
    expect(api.gpsOnly, isTrue);

    await api.setGpsOnly(false);
    expect(api.gpsOnly, isFalse);

    await api.setSearchMode(SearchMode.online);
    expect(api.gpsOnly, isFalse);

    await api.setGpsOnly(true);
    expect(api.gpsOnly, isTrue);

    final reopened = await Api.open();
    expect(reopened.gpsOnly, isTrue);
  });

  test('a server that did not answer is told as unreachable', () {
    expect(
      api.failure(const SocketException('refused')),
      txt.unreachable(api.base),
    );
  });

  test('a request private mode refused names the missing offline city', () {
    expect(api.failure(PrivateRequest('GET', '/api/plan')), txt.privateNoCity);
  });

  test(
    'the search mode is online until chosen, and kept once chosen',
    () async {
      expect(api.searchMode, SearchMode.online);

      await api.setSearchMode(SearchMode.private);
      expect(api.searchMode, SearchMode.private);

      final reopened = await Api.open();
      expect(reopened.searchMode, SearchMode.private);

      await api.setSearchMode(SearchMode.online);
      expect(api.searchMode, SearchMode.online);
    },
  );

  test('private mode allows city data and account actions only', () {
    for (final path in Api.privateReads) {
      expect(Api.allows(SearchMode.private, 'GET', '$path?tag=1'), isTrue);
    }
    for (final path in Api.privateWrites) {
      expect(Api.allows(SearchMode.private, 'POST', path), isTrue);
    }
    expect(Api.allows(SearchMode.private, 'GET', '/api/tiles/pack'), isTrue);

    const refused = [
      ('GET', '/api/plan?from=49.8,24.0&to=49.81,24.02&speed=4.5'),
      ('GET', '/api/backup?report=x&option=0&leg=0&backup=0'),
      ('GET', '/api/vehicle?veh=1'),
      ('GET', '/api/departures?route=1&stop=2'),
      ('GET', '/api/arrivals?stops=1,2,3'),
      ('GET', '/api/places'),
      ('GET', '/api/pins'),
      ('GET', '/api/sets'),
      ('GET', '/api/search?q=home'),
      ('GET', '/api/traffic'),
      ('POST', '/api/report'),
      ('POST', '/api/places'),
      ('POST', '/api/pins'),
      ('POST', '/api/sets'),
      ('GET', '/ws'),
    ];
    for (final (method, path) in refused) {
      expect(
        Api.allows(SearchMode.private, method, path),
        isFalse,
        reason: '$method $path',
      );
    }
  });

  test('online mode allows every request', () {
    expect(
      Api.allows(SearchMode.online, 'GET', '/api/plan?from=1,2&to=3,4'),
      isTrue,
    );
    expect(Api.allows(SearchMode.online, 'POST', '/api/sets'), isTrue);
    expect(Api.allows(SearchMode.online, 'GET', '/ws'), isTrue);
  });

  test('a private search is refused before anything is sent', () async {
    await api.setSearchMode(SearchMode.private);

    await expectLater(
      api.plan(
        const LatLng(49.8, 24.0),
        const LatLng(49.81, 24.02),
        speed: 4.5,
      ),
      throwsA(isA<PrivateRequest>()),
    );
    expect(() => api.socketUri(), throwsA(isA<PrivateRequest>()));
  });

  test(
    'local saved data round-trips on the device, and is never sent',
    () async {
      expect(api.localSets.sets, isEmpty);
      expect(api.localSets.pins, isEmpty);
      expect(api.localSets.places, isEmpty);
      expect(api.localSets.active, isNull);

      final made = await api.createLocalSet('Work', ['r1', 'r2']);
      expect(made.name, 'Work');
      await api.activateLocalSet(made.id);
      await api.setLocalPins(['s1']);
      final saved = await api.setLocalPlaces([
        const Place(name: 'Home', at: LatLng(49.84, 24.03)),
      ]);

      expect(saved.map((p) => p.name), ['Home']);
      final reopened = await Api.open();
      expect(reopened.localSets.sets.map((s) => s.name), ['Work']);
      expect(reopened.localSets.active, made.id);
      expect(reopened.localSets.pins, ['s1']);
      expect(reopened.localSets.places.map((p) => p.name), ['Home']);

      await reopened.updateLocalSet(made.id, 'Office', ['r1']);
      await reopened.deleteLocalSet(made.id);
      final dropped = await Api.open();
      expect(dropped.localSets.sets, isEmpty);
      expect(dropped.localSets.active, isNull);
      expect(dropped.localSets.pins, ['s1']);
    },
  );
}
