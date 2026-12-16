import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/plan/journey.dart';
import 'package:commuterlviv/src/plan/ranking.dart';

const _now = 1791180600.0;

/// From the door: a walk, one ride, a walk to the door.
PJourney _way(
  double walkS,
  double boards,
  double arr,
  String confidence, {
  bool live = false,
}) => PJourney([
  PLeg('walk', _now, _now + walkS, -1, 0),
  PLeg(
    'ride',
    _now + boards,
    _now + arr - 60,
    0,
    1,
    route: 'r',
    live: live,
    confidence: confidence,
  ),
  PLeg('walk', _now + arr - 60, _now + arr, 1, -1),
]);

void main() {
  test('a timetable way does not beat a tracked one out of the list', () {
    final onTime = _way(210, 240, 1620, 'schedule');
    final tracked = _way(306, 360, 1680, 'live', live: true);

    expect(rank([onTime, tracked], 8, null), [onTime, tracked]);
  });

  test('the best tracked way is offered when timetable ways fill the list', () {
    final ways = [
      for (var i = 0; i < 3; i++)
        _way(
          300.0 - 100.0 * i,
          240.0 + 60.0 * i,
          1620.0 + 80.0 * i,
          'schedule',
        ),
    ];
    final tracked = _way(400, 600, 1900, 'live', live: true);

    expect(rank([...ways, tracked], 2, null), [ways.first, tracked]);
  });

  test('a terminus ride is not a timetable ride here', () {
    expect(_way(210, 240, 1620, 'terminus', live: true).timetable, isFalse);
    expect(_way(210, 240, 1620, 'quiet').timetable, isTrue);
  });
}
