import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/point_label.dart';
import 'package:commuterlviv/src/strings.dart';

/// 1e-3 degrees of latitude is 111 m
const _catalog = Catalog(
  routes: [],
  stops: [
    Stop(
      id: 's0',
      name: 'Ринок (100)',
      code: '',
      lat: 49.842,
      lon: 24.03,
      routes: [],
    ),
    Stop(
      id: 's1',
      name: 'Підвальна',
      code: '',
      lat: 49.845,
      lon: 24.03,
      routes: [],
    ),
  ],
  index: {},
  stopIndex: {},
);

void main() {
  test('a point is named by the nearest stop, without its code', () {
    expect(
      pointLabel(_catalog, const LatLng(49.8431, 24.03)),
      txt.nearStop('Ринок'),
    );
    expect(
      pointLabel(_catalog, const LatLng(49.8441, 24.03)),
      txt.nearStop('Підвальна'),
    );
  });

  test('a point no stop is near is a point on the map', () {
    expect(pointLabel(_catalog, const LatLng(49.836, 24.03)), txt.pointOnMap);
  });

  test('a stop names a point as far as the web lets it, and no further', () {
    const degPerM = 1 / 111195;
    const edge = 49.842 - namesNearM * degPerM;
    expect(
      pointLabel(_catalog, const LatLng(edge + degPerM, 24.03)),
      txt.nearStop('Ринок'),
    );
    expect(
      pointLabel(_catalog, const LatLng(edge - degPerM, 24.03)),
      isNot(txt.nearStop('Ринок')),
    );
  });

  test('a saved place no stop is near says how far the nearest is', () {
    // 0.006 degrees south of Ринок, about 670 m
    expect(
      placeLabel(_catalog, const LatLng(49.836, 24.03)),
      txt.awayFrom(txt.away(667), 'Ринок'),
    );
    expect(
      placeLabel(_catalog, const LatLng(49.8431, 24.03)),
      txt.nearStop('Ринок'),
    );
  });

  test('a place at a stop is proposed the stop\'s name, and none away from '
      'it (A-7)', () {
    expect(stopNameAt(_catalog, const LatLng(49.842, 24.03)), 'Ринок');
    expect(stopNameAt(_catalog, const LatLng(49.8431, 24.03)), '');
  });
}
