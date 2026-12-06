import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:commuterlviv/src/transfers.dart';
import 'package:commuterlviv/src/walk.dart';

/// A 111 m line walked in 80 s each way.
Walk line() => Walk(
  lat: const [0, 0],
  lon: const [0, 0.001],
  to: const [1, 0],
  secs: const [80, 80],
  start: const [0, 1, 2],
);

void main() {
  test('the matrix reads stops walked to, paced as told', () {
    const matrix = Transfers(
      to: [1, 2, 0, 2, 0, 1],
      cost: [10, 20, 10, 15, 20, 15],
      start: [0, 2, 4, 6],
    );

    expect(matrix.near(0).toList(), [(1, 10.0), (2, 20.0)]);
    expect(matrix.near(2).toList(), [(0, 20.0), (1, 15.0)]);
    expect(matrix.near(3), isEmpty);
    expect(matrix.near(-1), isEmpty);
    expect(matrix.paced(2).near(0).toList(), [(1, 20.0), (2, 40.0)]);
  });

  test('stands batch attach, null off the graph', () {
    final stands = Stands.stand(line(), const [
      LatLng(0, 0),
      LatLng(0, 0.001),
      LatLng(1, 1),
    ]);

    expect(stands.length, 3);
    expect(stands.u, [0, 1, -1]);
    expect(stands.t[0], 0);
    expect(stands.t[1], 0);
  });

  test('read reaches stops through the nearer end or along the edge', () {
    final walk = line();
    final spot = walk.attach(0, 0.0005)!;
    final seen = walk.reach(spot.ends(), 1000);
    final stands = Stands.stand(walk, const [
      LatLng(0, 0),
      LatLng(0, 0.001),
      LatLng(0, 0.0005),
      LatLng(1, 1),
    ]);

    final got = stands.read(seen, spot);

    // The ends themselves, through the nearer end.
    expect(got[0], seen[0]);
    expect(got[1], seen[1]);
    // The spot's own point: along the edge, not round the graph.
    expect(got[2], closeTo(2 * spot.off, 1e-9));
    // Off the graph, out of reach.
    expect(got[3], double.infinity);
  });

  test('read without the spot still walks through the ends', () {
    final walk = line();
    final spot = walk.attach(0, 0)!;
    final seen = walk.reach(spot.ends(), 1000);
    final stands = Stands.stand(walk, const [LatLng(0, 0.001)]);

    expect(stands.read(seen, null).single, seen[1]);
  });
}
