import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/map_tab.dart' show startZoom;
import 'package:commuterlviv/src/vehicle_layer.dart';

void main() {
  test(
    'every stop can be tapped from close in, a watched one from further out',
    () {
      const watched = [3];
      const faint = [7];

      expect(pickableStops(stopsZoom - 0.1, watched, faint), isEmpty);
      expect(pickableStops(stopsZoom, watched, faint), watched);
      expect(pickableStops(allStopsZoom - 0.1, watched, faint), watched);
      expect(pickableStops(allStopsZoom, watched, faint), [3, 7]);
    },
  );

  test('the map opens close enough that every stop is drawn and tapped', () {
    expect(pickableStops(startZoom, const [], const [7]), [7]);
  });

  test("an open line's stops can be tapped at the zoom it is framed at", () {
    expect(pickableStops(stopsZoom - 2, const [3], const [7], always: true), [
      3,
    ]);
  });
}
