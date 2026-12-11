import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/map_pack.dart';

import 'pack_bytes.dart';

void main() {
  late HttpServer server;
  late Api api;
  late Directory dir;
  late Future<void> Function(HttpRequest) respond;

  final pack = packBytes({
    'tiles/osm-vector/1/0/0': [1, 2, 3],
    'assets/styles/colorful/style.json': utf8.encode('{"version":8}'),
  });

  Future<void> reply(
    HttpRequest req, {
    Uint8List? body,
    String? etag,
    bool notModified = false,
  }) async {
    final res = req.response;
    if (etag != null) res.headers.set('etag', etag);
    if (notModified) {
      res.statusCode = 304;
    } else {
      res.headers.contentType = ContentType('application', 'octet-stream');
      res.contentLength = body!.length;
      res.add(body);
    }
    await res.close();
  }

  setUp(() async {
    // The pack is allowed only in private mode
    SharedPreferences.setMockInitialValues({
      'commuterlviv.searchMode': 'private',
    });
    FlutterSecureStorage.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    api = await Api.open();
    await api.setBase('http://${server.address.host}:${server.port}');
    dir = await Directory.systemTemp.createTemp('pack-store');
    respond = (req) => reply(req, body: pack, etag: '"p1"');
    server.listen((req) => unawaited(respond(req)));
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test(
    'a download writes the pack and its tag, and a second is a 304',
    () async {
      final seen = <String?>[];
      respond = (req) async {
        seen.add(req.headers.value('if-none-match'));
        if (req.headers.value('if-none-match') == '"p1"') {
          return reply(req, etag: '"p1"', notModified: true);
        }
        return reply(req, body: pack, etag: '"p1"');
      };
      final store = MapPackStore(dir);

      expect(await store.download(api), isTrue);
      expect(store.holds, isTrue);
      expect(store.bytes, pack.length);
      expect(store.tag, '"p1"');
      expect((await store.load())!.manifest['built'], 1794481253);

      // Revalidating costs one bodiless request, and keeps the held pack
      expect(await store.download(api), isTrue);
      expect(seen, [null, '"p1"']);
    },
  );

  test('a server that sends no ETag still leaves one', () async {
    respond = (req) => reply(req, body: pack);
    final store = MapPackStore(dir);

    expect(await store.download(api), isTrue);
    expect(store.holds, isTrue);
    expect(store.tag, startsWith('W/"1794481253-'));
  });

  test('a truncated download is refused and the held pack stays', () async {
    var body = pack;
    var etag = '"p1"';
    respond = (req) => reply(
      req,
      body: body,
      etag: etag,
      notModified: req.headers.value('if-none-match') == etag,
    );
    final store = MapPackStore(dir);
    expect(await store.download(api), isTrue);
    final file = File('${dir.path}/map/pack.bin');
    final before = await file.readAsBytes();

    // The manifest is whole but the body stops before the last entry ends
    body = Uint8List.fromList(pack.sublist(0, pack.length - 8));
    etag = '"p2"';
    await expectLater(store.download(api), throwsA(isA<ApiError>()));

    expect(await file.readAsBytes(), before);
    expect(store.tag, '"p1"');
    // A failed download leaves no temp file behind
    expect(File('${dir.path}/map/pack.bin.tmp').existsSync(), isFalse);
  });

  test(
    'a 304 for an unreadable pack forgets its tag and downloads again',
    () async {
      final map = Directory('${dir.path}/map')..createSync(recursive: true);
      File('${map.path}/pack.bin').writeAsBytesSync([1, 2, 3]);
      File('${map.path}/pack.etag').writeAsStringSync('"old"');
      final seen = <String?>[];
      respond = (req) async {
        seen.add(req.headers.value('if-none-match'));
        if (req.headers.value('if-none-match') == '"old"') {
          return reply(req, etag: '"old"', notModified: true);
        }
        return reply(req, body: pack, etag: '"new"');
      };
      final store = MapPackStore(dir);

      expect(await store.download(api), isTrue);
      expect(seen, ['"old"', null]);
      expect(store.tag, '"new"');
      expect((await store.load())!.manifest['built'], 1794481253);
    },
  );

  test('a stalled body fails the download, and the next one runs', () async {
    var requests = 0;
    respond = (req) async {
      requests++;
      if (requests == 1) {
        final res = req.response;
        res.headers.contentType = ContentType('application', 'octet-stream');
        res.contentLength = pack.length;
        res.add(pack.sublist(0, 8));
        await res.flush();
        return;
      }
      return reply(req, body: pack, etag: '"p1"');
    };
    final store = MapPackStore(dir);
    final first = store.download(api, stall: const Duration(milliseconds: 100));
    final second = store.download(api);

    await expectLater(first, throwsA(isA<TimeoutException>()));
    expect(await second, isTrue);
    expect(requests, 2);
    expect(File('${dir.path}/map/pack.bin.tmp').existsSync(), isFalse);
  });

  test('a request that sends nothing fails on the stall timeout', () async {
    final never = Completer<void>();
    respond = (req) => never.future;
    final store = MapPackStore(dir);

    await expectLater(
      store.download(api, stall: const Duration(milliseconds: 100)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('a dropped body leaves no pack and no temp file', () async {
    respond = (req) async {
      final res = req.response;
      res.headers.contentType = ContentType('application', 'octet-stream');
      res.contentLength = pack.length + 100;
      res.add(pack);
      try {
        await res.close();
      } on Exception {
        // the client may close first when the length does not add up
      }
    };
    final store = MapPackStore(dir);

    await expectLater(store.download(api), throwsA(anything));
    expect(store.holds, isFalse);
    expect(File('${dir.path}/map/pack.bin.tmp').existsSync(), isFalse);
  });

  test('two downloads at once do not share the temp file', () async {
    final gate = Completer<void>();
    var requests = 0;
    respond = (req) async {
      requests++;
      if (req.headers.value('if-none-match') == '"p1"') {
        return reply(req, etag: '"p1"', notModified: true);
      }
      await gate.future;
      return reply(req, body: pack, etag: '"p1"');
    };
    final first = MapPackStore(dir).download(api);
    await Future<void>.delayed(Duration.zero);
    final second = MapPackStore(dir).download(api);

    gate.complete();
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(requests, 2);
  });
}
