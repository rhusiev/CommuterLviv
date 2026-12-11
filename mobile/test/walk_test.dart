import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:commuterlviv/src/walk.dart';

/// The checked-in answers in `test/fixtures/walk.json`, written by
/// `tests/walk_bundle_test.py` from the full-precision graph.
Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/walk.json').readAsStringSync())
        as Map<String, dynamic>;

Walk _walk(Map<String, dynamic> root) =>
    Walk.fromJson(root['walk'] as Map<String, dynamic>);

LatLng _point(List<dynamic> p) =>
    LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble());

/// Closeness within 1e-5 relative. The bundle rounds its seconds to
/// centiseconds, so answers built on them drift up to 4.5e-6 from the
/// full-precision fixture; 1e-5 is the tightest power of ten that holds.
Matcher closeEnough(double want) =>
    closeTo(want, 1e-12 + want.abs() * 1e-5);

void main() {
  test('attach answers the fixture queries', () {
    final root = _fixture();
    final walk = _walk(root);
    for (final q in root['queries'] as List) {
      final query = q as Map<String, dynamic>;
      final at = query['at'] as List;
      final got = walk.attach(
        (at[0] as num).toDouble(),
        (at[1] as num).toDouble(),
      );
      final want = query['spot'] as Map<String, dynamic>?;
      if (want == null) {
        expect(got, isNull);
        continue;
      }
      expect(got, isNotNull);
      final spot = got!;
      expect(
        spot.at.latitude,
        closeTo((want['lat'] as num).toDouble(), 1e-9),
      );
      expect(
        spot.at.longitude,
        closeTo((want['lon'] as num).toDouble(), 1e-9),
      );
      expect(spot.u, (want['u'] as num).toInt());
      expect(spot.v, (want['v'] as num).toInt());
      expect(spot.t, closeEnough((want['t'] as num).toDouble()));
      expect(spot.edge, closeEnough((want['edge'] as num).toDouble()));
      expect(spot.off, closeEnough((want['off'] as num).toDouble()));
    }
  });

  test('stands batches attach, null off the graph', () {
    final root = _fixture();
    final walk = _walk(root);
    final queries = root['queries'] as List;
    final spots = walk.stands([
      for (final q in queries)
        _point((q as Map<String, dynamic>)['at'] as List),
    ]);
    expect(spots.length, queries.length);
    expect(spots[0], isNotNull);
    expect(spots[0]!.u, 5);
    expect(spots[1], isNull);
  });

  test('reach reproduces the fixture seen', () {
    final root = _fixture();
    final walk = _walk(root);
    final fixture = root['reach'] as Map<String, dynamic>;
    final sources = [
      for (final List<dynamic> e in fixture['ends'] as List<dynamic>)
        (
          (e[0] as num).toInt(),
          (e[1] as num).toDouble(),
        ),
    ];
    final seen = walk.reach(sources, (fixture['limit'] as num).toDouble());
    final want = fixture['seen'] as List;
    expect(seen.length, want.length);
    for (var i = 0; i < want.length; i++) {
      expect(
        seen[i],
        closeEnough((want[i] as num).toDouble()),
        reason: 'node $i',
      );
    }
  });

  test('reach past the limit stays infinite', () {
    final root = _fixture();
    final walk = _walk(root);
    final fixture = root['reach'] as Map<String, dynamic>;
    final sources = [
      for (final List<dynamic> e in fixture['ends'] as List<dynamic>)
        (
          (e[0] as num).toInt(),
          (e[1] as num).toDouble(),
        ),
    ];
    final seen = walk.reach(sources, 0);
    expect(seen[0], 0);
    expect(seen.sublist(1), everyElement(double.infinity));
  });

  test('path reproduces the fixture points in order', () {
    final root = _fixture();
    final walk = _walk(root);
    final fixture = root['path'] as Map<String, dynamic>;
    final pts = walk.path(
      _point(fixture['a'] as List),
      _point(fixture['b'] as List),
      (fixture['limit'] as num).toDouble(),
    );
    final want = fixture['pts'] as List;
    expect(pts.length, want.length);
    for (var i = 0; i < want.length; i++) {
      final end = _point(want[i] as List);
      expect(
        pts[i].latitude,
        closeTo(end.latitude, 1e-9),
        reason: 'point $i latitude',
      );
      expect(
        pts[i].longitude,
        closeTo(end.longitude, 1e-9),
        reason: 'point $i longitude',
      );
    }
  });

  test('a point fenced all round falls back to the nearest edge', () {
    // One edge along the equator, and a point 5 m north of its middle boxed
    // in by a wall on all four sides: every join out crosses one, so attach
    // falls back to the nearest edge, the same spot as with no walls at all.
    const a = LatLng(0, 0);
    const b = LatLng(0, 0.001);
    final secs =
        metres(a.latitude, a.longitude, b.latitude, b.longitude) / Walk.speed;
    Walk walled(List<List<double>> wall) => Walk(
      lat: [a.latitude, b.latitude],
      lon: [a.longitude, b.longitude],
      to: [1, 0],
      secs: [secs, secs],
      start: [0, 1, 2],
      wall: wall,
    );
    const px = 0.00005;
    const pz = 0.0005;
    final box = [
      [px - 1e-5, pz - 1e-5, px - 1e-5, pz + 1e-5],
      [px - 1e-5, pz + 1e-5, px + 1e-5, pz + 1e-5],
      [px + 1e-5, pz + 1e-5, px + 1e-5, pz - 1e-5],
      [px + 1e-5, pz - 1e-5, px - 1e-5, pz - 1e-5],
    ];
    final open = walled(const []).attach(px, pz)!;
    final fenced = walled(box).attach(px, pz);
    expect(fenced, isNotNull);
    expect(fenced!.u, open.u);
    expect(fenced.v, open.v);
    expect(fenced.t, open.t);
    expect(fenced.edge, open.edge);
    expect(fenced.off, open.off);
    expect(fenced.at.latitude, open.at.latitude);
    expect(fenced.at.longitude, open.at.longitude);
  });

  test('far from every node attaches nothing', () {
    final walk = Walk(
      lat: const [49.84],
      lon: const [24.0],
      to: const [],
      secs: const [],
      start: const [0, 0],
    );
    expect(walk.attach(49.929831117499106, 24.0), isNull);
    expect(
      walk.stands([const LatLng(49.929831117499106, 24.0)]),
      [isNull],
    );
  });

  test('paced scales seconds, flat prices the level', () {
    final walk = _walk(_fixture());
    expect(walk.flat(125), 100);
    final hurried = walk.paced(2);
    expect(hurried.flat(125), 200);
    // Sources from each graph's own attach, so both sides rest on the same
    // edge weights: scaling the weights then scales every answer exactly.
    final at = _point(
      (_fixture()['path'] as Map<String, dynamic>)['a'] as List,
    );
    final sources = walk.attach(at.latitude, at.longitude)!.ends();
    final hurriedSources = hurried.attach(at.latitude, at.longitude)!.ends();
    expect(hurriedSources.length, sources.length);
    for (var i = 0; i < sources.length; i++) {
      expect(hurriedSources[i].$1, sources[i].$1);
      expect(hurriedSources[i].$2, sources[i].$2 * 2);
    }
    final seen = walk.reach(sources, 600);
    final paced = hurried.reach(hurriedSources, 1200);
    expect(paced.length, seen.length);
    for (var i = 0; i < seen.length; i++) {
      expect(paced[i], seen[i] * 2, reason: 'node $i');
    }
  });
}
