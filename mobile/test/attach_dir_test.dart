import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/walk.dart';

void main() {
  test('the forward direction wins the tied segment', () {
    // Nodes 187738/187585 of the real bundle, one segment both ways with
    // the bundle's directional seconds: the reverse projects 1 ulp nearer
    // under a naive sqrt, equal under hypot.
    final walk = Walk(
      lat: const [49.85316, 49.85318],
      lon: const [24.036641, 24.036807],
      to: const [1, 0],
      secs: const [8.45, 12.0],
      start: const [0, 1, 2],
    );
    final spot = walk.attach(49.85312772694202, 24.036701658493524)!;
    expect(spot.u, 0);
    expect(spot.v, 1);
    expect(spot.edge, 8.45);
  });
}
