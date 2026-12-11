import 'dart:convert';
import 'dart:typed_data';

import 'package:commuterlviv/src/map_pack.dart';

/// The pack's bytes in memory: the magic, the manifest length, the manifest
/// as UTF-8 JSON, padding to 8 bytes, then each entry 8-byte aligned.
Uint8List packBytes(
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
