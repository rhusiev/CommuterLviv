/// The whole basemap in one file, for private mode: `GET /api/tiles/pack`
/// serves every tile the styles draw in the held bbox, the eight style JSONs
/// and the one sprite set, and a client that downloads it once draws every
/// zoom with no later per-tile request. Layout: the magic `CLVMP1\n`, a
/// 4-byte big-endian manifest length, the manifest as UTF-8 JSON, padding to
/// 8 bytes, then each entry's bytes each starting at an 8-byte aligned
/// absolute offset. Keys are paths relative to the tile origin:
/// `tiles/osm-vector/14/9285/5569`, `assets/styles/colorful/style.json`,
/// `assets/sprites/base.json`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart';

import 'api.dart';
import 'basemap_style.dart';

/// The pack's magic, and the manifest version this code reads.
const packMagic = 'CLVMP1\n';
const packVersion = 1;

/// A key the pack does not hold, raised by [MapPack.entry].
class PackMissing implements Exception {
  PackMissing(this.key);

  final String key;

  @override
  String toString() => 'the map pack holds no $key';
}

/// A pack file on disk and its manifest. Entries are read off disk on demand
/// through a [RandomAccessFile], so the ~16 MB body is never held in memory.
class MapPack {
  MapPack._(this.file, this.manifest);

  final File file;

  /// Version, build time, bbox, tile set, sources and every entry's offset
  /// and length, as the server packed them.
  final Map<String, dynamic> manifest;

  /// The pack at [file], its manifest parsed and its entries left on disk.
  /// Null where no file is there; a garbled one throws [FormatException].
  static Future<MapPack?> open(File file) async {
    if (!await file.exists()) return null;
    final head = await file.open();
    try {
      final magic = await head.read(7);
      if (utf8.decode(magic, allowMalformed: true) != packMagic) {
        throw const FormatException('not a map pack');
      }
      final sizeBytes = await head.read(4);
      if (sizeBytes.length != 4) throw const FormatException('not a map pack');
      final size = ByteData.sublistView(sizeBytes).getUint32(0, Endian.big);
      final raw = await head.read(size);
      if (raw.length != size) throw const FormatException('not a map pack');
      final manifest = jsonDecode(utf8.decode(raw));
      if (manifest is! Map<String, dynamic> || manifest['v'] != packVersion) {
        throw const FormatException('not a map pack this code reads');
      }
      // A body cut short still holds a whole manifest: the file must reach
      // the end of every entry it names, or it is not a pack to move into
      // place.
      final entries = manifest['entries'];
      if (entries is! Map) {
        throw const FormatException('not a map pack this code reads');
      }
      var end = 0;
      for (final at in entries.values) {
        if (at is! List || at.length != 2 || at[0] is! num || at[1] is! num) {
          throw const FormatException('not a map pack this code reads');
        }
        final offset = (at[0] as num).toInt();
        final length = (at[1] as num).toInt();
        if (offset < 0 || length < 0) {
          throw const FormatException('not a map pack this code reads');
        }
        if (offset + length > end) end = offset + length;
      }
      if (await file.length() < end) {
        throw const FormatException('the map pack ends inside an entry');
      }
      return MapPack._(file, manifest);
    } finally {
      await head.close();
    }
  }

  Map<String, dynamic> get _entries =>
      (manifest['entries'] as Map).cast<String, dynamic>();

  /// One entry's bytes, read off disk.
  Future<Uint8List> entry(String key) async {
    final at = _entries[key];
    if (at is! List || at.length != 2) throw PackMissing(key);
    final offset = (at[0] as num).toInt();
    final length = (at[1] as num).toInt();
    final head = await file.open();
    try {
      await head.setPosition(offset);
      final bytes = await head.read(length);
      if (bytes.length != length) throw PackMissing(key);
      return bytes;
    } finally {
      await head.close();
    }
  }

  /// The vector tile of [source] at [z]/[x]/[y].
  Future<Uint8List> tile(String source, int z, int x, int y) =>
      entry('tiles/$source/$z/$x/$y');

  /// The style JSON of [id], decoded.
  Future<Map<String, dynamic>> style(String id) async {
    final raw = await entry('assets/styles/$id/style.json');
    final decoded = jsonDecode(utf8.decode(raw));
    if (decoded is! Map<String, dynamic>) throw PackMissing(id);
    return decoded;
  }

  /// One sprite file: `base.json`, `base.png` or `base@2x.png`.
  Future<Uint8List> sprite(String name) => entry('assets/sprites/$name');
}

/// A [VectorTileProvider] that serves the pack's tiles for one source, with
/// no request leaving the device.
class PackProvider implements VectorTileProvider {
  PackProvider({
    required this.pack,
    required this.path,
    required this.minimumZoom,
    required this.maximumZoom,
  });

  final MapPack pack;

  /// The source's path in the pack, e.g. `osm-vector`.
  final String path;

  @override
  final int minimumZoom;

  @override
  final int maximumZoom;

  @override
  TileProviderType get type => TileProviderType.vector;

  @override
  TileOffset get tileOffset => TileOffset.DEFAULT;

  @override
  Future<Uint8List> provide(TileIdentity tile) async {
    if (tile.z > maximumZoom || tile.z < minimumZoom || !tile.isValid()) {
      throw ProviderException(
        message: 'invalid tile $tile',
        retryable: Retryable.none,
        statusCode: 400,
      );
    }
    try {
      return await pack.tile(path, tile.z, tile.x, tile.y);
    } on PackMissing {
      throw ProviderException(
        message: 'no tile $tile in the map pack',
        retryable: Retryable.none,
        statusCode: 404,
      );
    }
  }
}

/// Where the pack lives: `map/pack.bin` under [dir], swapped atomically on
/// download, with its ETag beside it. In the app [dir] is the application
/// support directory, so clearing the cache empties the tile pictures but
/// leaves the pack; clearing the data drops it and the offline city together.
class MapPackStore {
  MapPackStore(this.dir);

  final Directory dir;

  File get _file => File('${dir.path}/map/pack.bin');
  File get _tag => File('${dir.path}/map/pack.etag');

  /// A pack and its ETag are both on disk.
  bool get holds => _file.existsSync() && tag != null;

  /// Bytes of the pack file on disk, or null when none was ever downloaded.
  int? get bytes {
    try {
      return _file.lengthSync();
    } on FileSystemException {
      return null;
    }
  }

  /// The held pack's ETag, for revalidation.
  String? get tag {
    try {
      return _tag.readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  /// The held pack, or null when none was ever downloaded whole or it is not
  /// one this code reads. A half-written download never shows: [download]
  /// writes beside the old file and moves it over.
  Future<MapPack?> load() async {
    try {
      return await MapPack.open(_file);
    } on Exception {
      return null;
    }
  }

  /// One download at a time: a quick mode flip discards a home's busy flag
  /// with the home, so two downloads could otherwise share one temp file.
  static Future<void> _queue = Future<void>.value();

  /// Fetches the pack: `If-None-Match` makes a fresh server a bodiless 304,
  /// so revalidating costs nothing. True when a pack is held afterwards, from
  /// this download or from before. A 404 means the server holds no pack, which
  /// is not an error. A request or body that stops arriving for [stall]
  /// fails the download, so the queue moves on. Only call in private mode:
  /// nowhere else draws from it.
  Future<bool> download(
    Api api, {
    void Function(int got, int? total)? onProgress,
    Duration stall = const Duration(seconds: 30),
  }) {
    final next = _queue.then(
      (_) => _download(api, onProgress: onProgress, stall: stall),
    );
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<bool> _download(
    Api api, {
    void Function(int got, int? total)? onProgress,
    Duration stall = const Duration(seconds: 30),
    bool retry = true,
  }) async {
    final res = await api.pack(tag).timeout(stall);
    if (res.statusCode == 304) {
      await res.drain<void>();
      if (await load() != null) return true;
      // The held file is not one this build reads: forget its tag too, or
      // every later download is another 304.
      await forget();
      if (retry) {
        return _download(
          api,
          onProgress: onProgress,
          stall: stall,
          retry: false,
        );
      }
      return false;
    }
    if (res.statusCode == 404) {
      await res.drain<void>();
      return false;
    }
    if (res.statusCode >= 400) {
      await res.drain<void>();
      throw ApiError(
        'The map pack would not load (${res.statusCode})',
        res.statusCode,
      );
    }
    final total = res.contentLength == -1 ? null : res.contentLength;
    await Directory('${dir.path}/map').create(recursive: true);
    final tmp = File('${dir.path}/map/pack.bin.tmp');
    final out = await tmp.open(mode: FileMode.write);
    var got = 0;
    var moved = false;
    try {
      try {
        await for (final chunk in res.timeout(stall)) {
          await out.writeFrom(chunk);
          got += chunk.length;
          onProgress?.call(got, total);
        }
      } finally {
        await out.close();
      }
      final MapPack? fresh;
      try {
        fresh = await MapPack.open(tmp);
      } on FormatException {
        throw ApiError('The map pack is not one this build reads', 200);
      }
      if (fresh == null) throw ApiError('The map pack is empty', 200);
      await tmp.rename(_file.path);
      moved = true;
      // A server or captive portal that sends no ETag must not leave the old
      // one beside the new file: `holds` would then lie.
      final tagSaid =
          res.headers.value('etag') ??
          'W/"${fresh.manifest['built']}-${await _file.length()}"';
      await _tag.writeAsString(tagSaid);
      return true;
    } finally {
      // A dropped connection must not leave up to a pack in the app's
      // support directory; clearing the cache does not touch it.
      if (!moved) {
        try {
          await tmp.delete();
        } on FileSystemException {
          // already gone
        }
      }
    }
  }

  /// Drops the pack and its ETag.
  Future<void> forget() async {
    try {
      await _file.delete();
    } on FileSystemException {
      // already gone
    }
    try {
      await _tag.delete();
    } on FileSystemException {
      // already gone
    }
  }
}

/// The last path segment before the `{z}/{x}/{y}` template of a style
/// source's `tiles[0]` URL, e.g. `osm-vector`. Null where the URL names none.
String? sourcePath(String url) {
  List<String> segments;
  try {
    segments = Uri.parse(url).pathSegments;
  } on FormatException {
    segments = url.split('/');
  }
  final kept = <String>[];
  for (final segment in segments) {
    // The template starts the per-tile part; an extensioned one reads
    // `{y}.pbf`, so any brace ends it.
    if (segment.contains('{')) break;
    kept.add(segment);
  }
  if (kept.isEmpty) return null;
  final last = kept.last.replaceAll(RegExp(r'\.(pbf|mvt|png)$'), '');
  return last.isEmpty ? null : last;
}

/// The style [themeId] from [pack], drawn with no tile, style or sprite
/// request: every source id maps to a [PackProvider] reading `tile(path, z,
/// x, y)`, where [path] comes from that source's `tiles[0]` URL (the two
/// sources read `osm-vector` and `landcover-vector`) and the zooms from the
/// manifest. The sprites come from `base.png`, or `base@2x.png` where the
/// pack holds no `base.png`. The theme keeps the phone's id, so the rendered
/// pictures do not collide with another style's in the tile cache.
Future<Style> packStyle(MapPack pack, String themeId) async {
  final raw = await pack.style(themeId);
  final json = readable(raw) as Map<String, dynamic>;
  final theme = ThemeReader().read(json).copyWith(id: themeId);
  final sources = json['sources'];
  if (sources is! Map) throw PackMissing(themeId);
  final packed =
      (pack.manifest['sources'] as Map?)?.cast<String, dynamic>() ??
      const <String, dynamic>{};
  final providers = <String, VectorTileProvider>{};
  for (final source in sources.entries) {
    final id = source.key as String;
    final from = source.value;
    if (from is! Map || from['type'] != 'vector') continue;
    String? path;
    final tiles = from['tiles'];
    if (tiles is List && tiles.isNotEmpty && tiles.first is String) {
      path = sourcePath(tiles.first as String);
    }
    // The URL's last segment is the pack's key - unless the server cut the
    // pack under another name, when the source id itself is.
    if (path == null || !packed.containsKey(path)) {
      path = packed.containsKey(id) ? id : path;
    }
    if (path == null) continue;
    final zooms = packed[path];
    providers[id] = PackProvider(
      pack: pack,
      path: path,
      minimumZoom:
          (zooms is Map ? (zooms['minzoom'] as num?)?.toInt() : null) ??
          (from['minzoom'] as num?)?.toInt() ??
          1,
      maximumZoom:
          (zooms is Map ? (zooms['maxzoom'] as num?)?.toInt() : null) ??
          (from['maxzoom'] as num?)?.toInt() ??
          14,
    );
  }
  if (providers.isEmpty) throw PackMissing(themeId);
  SpriteStyle? sprites;
  final sprite = json['sprite'];
  if (sprite is String && sprite.trim().isNotEmpty) {
    try {
      final index = SpriteIndexReader().read(
        jsonDecode(utf8.decode(await pack.sprite('base.json')))
            as Map<String, dynamic>,
      );
      Uint8List? atlas;
      for (final name in ['base.png', 'base@2x.png']) {
        try {
          atlas = await pack.sprite(name);
          break;
        } on PackMissing {
          continue;
        }
      }
      final png = atlas;
      if (png != null) {
        sprites = SpriteStyle(atlasProvider: () async => png, index: index);
      }
    } on PackMissing {
      // A style without its sprites still draws, without its icons.
    }
  }
  return Style(
    name: json['name'] as String?,
    theme: theme,
    providers: TileProviders(providers),
    sprites: sprites,
    center: _center(json),
    zoom: _zoom(json),
  );
}

/// The style's `center` as the map reads it: `[lon, lat]`, dropped with the
/// zoom below 2, as [StyleReader] drops it.
LatLng? _center(Map<String, dynamic> json) {
  final center = json['center'];
  if (center is List &&
      center.length == 2 &&
      center[0] is num &&
      center[1] is num) {
    if ((_zoom(json) ?? 99) < 2) return null;
    return LatLng((center[1] as num).toDouble(), (center[0] as num).toDouble());
  }
  return null;
}

double? _zoom(Map<String, dynamic> json) {
  final zoom = (json['zoom'] as num?)?.toDouble();
  return zoom != null && zoom < 2 ? null : zoom;
}
