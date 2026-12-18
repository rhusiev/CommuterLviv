import 'dart:io';
import 'dart:typed_data';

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

  test('the accounts answer is kept for an offline start', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      if (req.uri.path == '/api/health') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          '{"registration":"code","accounts":false,"tiles":false}',
        );
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
    await api.setBase('http://${server.address.host}:${server.port}');
    await api.health();
    expect(api.accountsRequired, isFalse);

    // The next start has no network: the last answer stands, so a held city
    // still opens as a guest.
    final again = await Api.open();
    expect(again.accountsRequired, isFalse);

    // Another server is another policy until its health answers.
    expect(await again.setBase('http://127.0.0.1:2'), isTrue);
    expect(again.accountsRequired, isTrue);
    final moved = await Api.open();
    expect(moved.accountsRequired, isTrue);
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

  test('the timetable is on until turned off, and is kept', () async {
    expect(api.useTimetable, isTrue);

    await api.setUseTimetable(false);

    expect(api.useTimetable, isFalse);
    final reopened = await Api.open();
    expect(reopened.useTimetable, isFalse);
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
      expect(api.localSets().sets, isEmpty);
      expect(api.localSets().pins, isEmpty);
      expect(api.localSets().places, isEmpty);
      expect(api.localSets().active, isNull);

      final made = await api.createLocalSet('Work', ['r1', 'r2']);
      expect(made.name, 'Work');
      await api.activateLocalSet(made.id);
      await api.setLocalPins(['s1']);
      final saved = await api.setLocalPlaces([
        const Place(name: 'Home', at: LatLng(49.84, 24.03)),
      ]);

      expect(saved.map((p) => p.name), ['Home']);
      final reopened = await Api.open();
      expect(reopened.localSets().sets.map((s) => s.name), ['Work']);
      expect(reopened.localSets().active, made.id);
      expect(reopened.localSets().pins, ['s1']);
      expect(reopened.localSets().places.map((p) => p.name), ['Home']);

      await reopened.updateLocalSet(made.id, 'Office', ['r1']);
      await reopened.deleteLocalSet(made.id);
      final dropped = await Api.open();
      expect(dropped.localSets().sets, isEmpty);
      expect(dropped.localSets().active, isNull);
      expect(dropped.localSets().pins, ['s1']);
    },
  );

  test('a guest and an account keep separate local lists', () async {
    await api.setLocalPins(['g']);
    await api.setLocalPins(['o'], user: 'olena');
    await api.setLocalPins(['u'], user: 'олена');

    expect(api.localSets().pins, ['g']);
    expect(api.localSets(user: 'olena').pins, ['o']);
    expect(api.localSets(user: 'олена').pins, ['u']);
    expect(Api.localSetsKeyFor('olena'), isNot(Api.localSetsKey));
    expect(Api.localSetsKeyFor(''), Api.localSetsKey);

    await api.clearLocalSets(user: 'olena');
    expect(api.localSets(user: 'olena').pins, isEmpty);
    expect(api.localSets().pins, ['g']);
    expect(api.localSets(user: 'олена').pins, ['u']);
  });

  test('signing in adopts what the guest lists hold that the account lacks', () {
    final server = Sets(
      sets: [RouteSet(id: 's1', name: 'Work', routes: ['r1'], ord: 0)],
      active: 's1',
      pins: ['p1'],
      places: [Place(name: 'Home', at: LatLng(49.8, 24.0))],
    );
    final guest = Sets(
      sets: [
        RouteSet(id: 'local-1', name: 'Work', routes: ['r1'], ord: 0),
        RouteSet(id: 'local-2', name: 'Trips', routes: ['r2', 'r3'], ord: 1),
        RouteSet(id: 'local-3', name: 'Work', routes: ['r9'], ord: 2),
      ],
      active: 'local-2',
      pins: ['p1', 'p2'],
      places: [
        Place(name: 'Home', at: LatLng(49.9, 24.1)),
        Place(name: 'Cabin', at: LatLng(49.7, 23.9)),
      ],
    );

    final adopt = guestAdoption(server, guest);

    expect(adopt?.pins, ['p1', 'p2']);
    // The account's own "Home" wins over the guest copy of the name
    expect(adopt?.places.map((p) => p.name), ['Home', 'Cabin']);
    expect(adopt?.places.first.at, server.places.first.at);
    // "Work" with the same routes is already the account's; "Trips" is new,
    // and the other "Work" (different routes) is renamed, since the server
    // rejects duplicate names outright
    expect(adopt?.create.map((s) => s.name), ['Trips', 'Work (2)']);
    expect(adopt?.create.last.routes, ['r9']);

    // A retry after "Work (2)" landed recognizes it instead of minting "(3)"
    final retried = guestAdoption(
      Sets(
        sets: [...server.sets, RouteSet(id: 's9', name: 'Work (2)', routes: ['r9'], ord: 1)],
        active: server.active,
        pins: server.pins,
        places: server.places,
      ),
      guest,
    );
    expect(retried?.create.map((s) => s.name), ['Trips']);

    // A name past the server's 40-character limit is fitted to it
    final longAdopt = guestAdoption(
      server,
      Sets(
        sets: [RouteSet(id: 'l1', name: 'x' * 45, routes: ['r1'], ord: 0)],
        active: null,
        pins: const [],
        places: const [],
      ),
    );
    expect(longAdopt?.create.single.name, 'x' * 40);

    // A fit landing on a space is trimmed as the server trims, so a retry
    // recognizes the stored 39-character name instead of resubmitting it
    final spaced = Sets(
      sets: [RouteSet(id: 'l2', name: '${'x' * 39} zz', routes: ['r1'], ord: 0)],
      active: null,
      pins: const [],
      places: const [],
    );
    expect(guestAdoption(server, spaced)?.create.single.name, 'x' * 39);
    final landed = guestAdoption(
      Sets(
        sets: [
          ...server.sets,
          RouteSet(id: 's8', name: 'x' * 39, routes: ['r1'], ord: 1),
        ],
        active: server.active,
        pins: server.pins,
        places: server.places,
      ),
      spaced,
    );
    expect(landed?.create, isEmpty);
    expect(
      guestAdoption(server, const Sets(sets: [], active: null, pins: [], places: [])),
      isNull,
    );
  });

  test('liveSnapshot reads the epoch body, and null on a 304', () async {
    final heldBody = _snapshotBody();
    const etag = 'W/"1790000000-99"';
    final seen = <String?>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      seen.add(req.headers.value('if-none-match'));
      if (req.uri.path != '/api/live' || req.uri.query.isNotEmpty) {
        req.response.statusCode = HttpStatus.badRequest;
        req.response.close();
        return;
      }
      if (req.headers.value('if-none-match') == etag) {
        req.response.statusCode = HttpStatus.notModified;
      } else {
        req.response.headers.set('etag', etag);
        req.response.headers.contentType = ContentType.binary;
        req.response.add(heldBody);
      }
      req.response.close();
    });
    await api.setBase('http://${server.address.host}:${server.port}');

    final first = await api.liveSnapshot();
    expect(first, isNotNull);
    expect(first!.bytes, heldBody);
    expect(first.tag, etag);

    // The held body still served: no bytes, and the data held stays.
    expect(await api.liveSnapshot(tag: first.tag), isNull);
    expect(seen.last, etag);
  });

  test('liveSnapshot throws the server\'s words on a refusal', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      req.response.statusCode = HttpStatus.serviceUnavailable;
      req.response.headers.contentType = ContentType.json;
      req.response.write('{"error":"The live data is getting ready"}');
      req.response.close();
    });
    await api.setBase('http://${server.address.host}:${server.port}');

    ApiError? err;
    try {
      await api.liveSnapshot();
    } on ApiError catch (e) {
      err = e;
    }
    expect(err, isNotNull);
    expect(err!.status, HttpStatus.serviceUnavailable);
    expect(err.message, 'The live data is getting ready');
  });
}

/// One empty snapshot body: the bytes do not matter here, only that they
/// round-trip untouched.
Uint8List _snapshotBody() {
  final out = BytesBuilder();
  out.add(const [0x43, 0x4c, 0x56, 0x4c, 1]); // CLVL, version 1
  out.add(
    (ByteData(4)..setUint32(0, 1790000000, Endian.little)).buffer.asUint8List(),
  );
  const tag = 'W/"abc123"';
  out.addByte(tag.length);
  out.add(tag.codeUnits);
  out.add(
    (ByteData(4)
          ..setUint16(0, 0, Endian.little)
          ..setUint16(2, 0, Endian.little))
        .buffer
        .asUint8List(),
  );
  return out.toBytes();
}
