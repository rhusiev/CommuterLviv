import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';

import 'package:commuterlviv/src/api.dart';
import 'package:commuterlviv/src/map_pack.dart';

/// The pack's bytes in memory: the magic, the manifest length, the manifest
/// as UTF-8 JSON, padding to 8 bytes, then each entry 8-byte aligned.
Uint8List _packBytes(
  Map<String, List<int>> entries, {
  Map<String, dynamic> sources = const {
    'osm-vector': {'minzoom': 0, 'maxzoom': 1},
    'landcover-vector': {'minzoom': 0, 'maxzoom': 0},
  },
}) {
  final sorted = entries.keys.toList()..sort();
  const head = 7 + 4;
  var manifest = <String, dynamic>{};
  var length = -1;
  final offsets = <String, int>{};
  while (true) {
    manifest = {
      'v': 1,
      'built': 1794481253,
      'sources': sources,
      'entries': {
        for (final key in sorted)
          key: [offsets[key] ?? 0, entries[key]!.length],
      },
      'missing': <String>[],
    };
    final raw = utf8.encode(jsonEncode(manifest));
    if (raw.length == length) break;
    length = raw.length;
    var at = head + length + (-(head + length) % 8);
    for (final key in sorted) {
      offsets[key] = at;
      at += entries[key]!.length + (-entries[key]!.length % 8);
    }
  }
  final raw = utf8.encode(jsonEncode(manifest));
  final out = BytesBuilder();
  out.add(utf8.encode(packMagic));
  final size = ByteData(4)..setUint32(0, raw.length, Endian.big);
  out.add(size.buffer.asUint8List());
  out.add(raw);
  out.add(Uint8List(-(head + raw.length) % 8));
  for (final key in sorted) {
    out.add(entries[key]!);
    out.add(Uint8List(-entries[key]!.length % 8));
  }
  return out.toBytes();
}

Future<MapPack> _packed(Map<String, List<int>> entries) async {
  final dir = await Directory.systemTemp.createTemp('pack-test');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/pack.bin');
  await file.writeAsBytes(_packBytes(entries));
  return (await MapPack.open(file))!;
}

/// A style as the pack holds it: one vector source drawn as a background and
/// a park fill, with the sprite the icons come from.
Map<String, dynamic> _style() => {
  'version': 8,
  'name': 'nothing',
  'sources': {
    'osm-vector': {
      'type': 'vector',
      'tiles': ['https://example.test/tiles/osm-vector/{z}/{x}/{y}'],
      'minzoom': 0,
      'maxzoom': 1,
    },
    'landcover-vector': {
      'type': 'vector',
      'tiles': ['https://example.test/tiles/landcover-vector/{z}/{x}/{y}'],
      'minzoom': 0,
      'maxzoom': 0,
    },
  },
  'sprite': 'https://example.test/assets/sprites/base',
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': '#ffffff'},
    },
  ],
};

Map<String, dynamic> _spriteIndex() => {
  'park': {'width': 16, 'height': 16, 'x': 0, 'y': 0, 'pixelRatio': 1},
};

void main() {
  test('a pack reads back every entry, 8-aligned', () async {
    final pack = await _packed({
      'tiles/osm-vector/1/0/0': [1, 2, 3],
      'tiles/landcover-vector/0/0/0': [4, 5],
    });
    final raw = await pack.file.readAsBytes();

    expect(raw.sublist(0, 7), utf8.encode(packMagic));
    final size = ByteData.sublistView(raw, 7, 11).getUint32(0, Endian.big);
    final manifest = jsonDecode(
      utf8.decode(raw.sublist(11, 11 + size)),
    ) as Map<String, dynamic>;
    expect(manifest['v'], 1);
    expect(pack.manifest['sources']['osm-vector'], {
      'minzoom': 0,
      'maxzoom': 1,
    });
    var at = 11 + size + (-(11 + size) % 8);
    for (final key in [
      'tiles/landcover-vector/0/0/0',
      'tiles/osm-vector/1/0/0',
    ]) {
      final entry = manifest['entries'][key] as List;
      expect(entry[0] % 8, 0);
      expect(entry[0], greaterThanOrEqualTo(at));
      expect(
        raw.sublist(entry[0] as int, (entry[0] as int) + (entry[1] as int)),
        await pack.entry(key),
      );
      at = (entry[0] as int) + (entry[1] as int);
      at += -at % 8;
    }
    expect(at, raw.length);
  });

  test('a tile builds its key, and a missing key throws', () async {
    final pack = await _packed({
      'tiles/osm-vector/1/0/0': [1, 2, 3],
    });

    expect(await pack.tile('osm-vector', 1, 0, 0), [1, 2, 3]);
    expect(() => pack.tile('osm-vector', 9, 9, 9), throwsA(isA<PackMissing>()));
    expect(() => pack.entry('nope'), throwsA(isA<PackMissing>()));
  });

  test('a garbled file is no pack', () async {
    final dir = await Directory.systemTemp.createTemp('pack-test');
    addTearDown(() => dir.delete(recursive: true));

    final bad = File('${dir.path}/bad.bin')..writeAsBytesSync([1, 2, 3]);
    expect(() => MapPack.open(bad), throwsA(isA<FormatException>()));

    final old = File('${dir.path}/old.bin');
    final manifest = utf8.encode(jsonEncode({'v': 99, 'entries': {}}));
    final out = BytesBuilder()
      ..add(utf8.encode(packMagic))
      ..add(
        (ByteData(
          4,
        )..setUint32(0, manifest.length, Endian.big)).buffer.asUint8List(),
      )
      ..add(manifest);
    await old.writeAsBytes(out.toBytes());
    expect(() => MapPack.open(old), throwsA(isA<FormatException>()));

    expect(await MapPack.open(File('${dir.path}/absent.bin')), isNull);
  });

  test('a provider serves the pack, and misses as a 404', () async {
    final pack = await _packed({
      'tiles/osm-vector/1/0/0': [1, 2, 3],
    });
    final provider = PackProvider(
      pack: pack,
      path: 'osm-vector',
      minimumZoom: 0,
      maximumZoom: 1,
    );

    expect(await provider.provide(TileIdentity(1, 0, 0)), [1, 2, 3]);

    final missing = provider.provide(TileIdentity(1, 1, 1));
    expect(
      missing,
      throwsA(
        isA<ProviderException>().having((e) => e.statusCode, 'status', 404),
      ),
    );
    expect(
      provider.provide(TileIdentity(2, 0, 0)),
      throwsA(isA<ProviderException>()),
    );
  });

  test('the style uri template names the pack path', () {
    expect(
      sourcePath('https://example.test/tiles/osm-vector/{z}/{x}/{y}'),
      'osm-vector',
    );
    expect(
      sourcePath('https://tiles.versatiles.org/tiles/osm/{z}/{x}/{y}.pbf'),
      'osm',
    );
    expect(sourcePath('https://example.test'), isNull);
  });

  test('a style from the pack maps its sources and sprites', () async {
    final pack = await _packed({
      'assets/styles/colorful/style.json': utf8.encode(jsonEncode(_style())),
      'assets/sprites/base.json': utf8.encode(jsonEncode(_spriteIndex())),
      'assets/sprites/base.png': [137, 80, 78, 71],
      'tiles/osm-vector/1/0/0': [1, 2, 3],
      'tiles/landcover-vector/0/0/0': [4, 5],
    });

    final style = await packStyle(pack, 'colorful');

    // The theme keeps the phone's id, so its pictures do not collide with
    // another style's in the tile cache.
    expect(style.theme.id, 'colorful');
    // Each source id reads its path's tiles at the manifest's zooms, with no
    // tile asked for over the network.
    for (final id in ['osm-vector', 'landcover-vector']) {
      final provider = style.providers.get(id);
      expect(provider, isA<PackProvider>());
      expect((provider as PackProvider).path, id);
      expect(provider.minimumZoom, 0);
    }
    final osm = style.providers.get('osm-vector') as PackProvider;
    expect(osm.maximumZoom, 1);
    expect(
      await osm.provide(TileIdentity(1, 0, 0)),
      await pack.tile('osm-vector', 1, 0, 0),
    );
    final land = style.providers.get('landcover-vector') as PackProvider;
    expect(land.maximumZoom, 0);
    // The icons come from the pack's base set, the @1x atlas first.
    expect(style.sprites, isNotNull);
    expect(style.sprites!.index.spriteByName['park'], isNotNull);
    expect(await style.sprites!.atlasProvider(), [137, 80, 78, 71]);
  });

  test('a style without its @1x atlas falls back to the @2x one', () async {
    final entries = {
      'assets/styles/colorful/style.json': utf8.encode(jsonEncode(_style())),
      'assets/sprites/base.json': utf8.encode(jsonEncode(_spriteIndex())),
      'assets/sprites/base@2x.png': [137, 80, 78, 71],
      'tiles/osm-vector/1/0/0': [1, 2, 3],
      'tiles/landcover-vector/0/0/0': [4, 5],
    };
    final pack = await _packed(entries);

    final style = await packStyle(pack, 'colorful');

    expect(await style.sprites!.atlasProvider(), [137, 80, 78, 71]);
  });

  test('private mode allows the pack, and nothing that carries a fix', () {
    expect(Api.allows(SearchMode.private, 'GET', '/api/tiles/pack'), isTrue);
    expect(Api.allows(SearchMode.private, 'HEAD', '/api/tiles/pack'), isTrue);
    expect(Api.allows(SearchMode.private, 'POST', '/api/tiles/pack'), isFalse);
  });
}
