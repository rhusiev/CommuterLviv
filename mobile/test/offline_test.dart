import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/offline.dart';

/// A two-stop line: service 0 weekdays, service 1 weekends; trip A runs
/// service 0 at 08:00 from s0 to s1, trip B runs service 1 at 09:00.
Map<String, dynamic> bundle() => {
  'v': 1,
  'services': ['wk', 'we'],
  'calendar': {
    'weekly': {
      'wk': [
        [0, 1, 2, 3, 4],
        '20260101',
        '20261231',
      ],
      'we': [
        [5, 6],
        '20260101',
        '20261231',
      ],
    },
    'changed': {
      '20260615': {'we': true},
    },
  },
  'patterns': [
    {
      'r': 'r1',
      's': ['s0', 's1'],
      't': [
        [8 * 3600, 8 * 3600 + 600],
        [9 * 3600, 9 * 3600 + 600],
      ],
      'v': [0, 1],
    },
  ],
};

/// The service day of the test: a Monday, and the ISO days before and on it.
final midnight = DateTime(2026, 6, 15).millisecondsSinceEpoch ~/ 1000;
const days = ['2026-06-14', '2026-06-15'];

void main() {
  test('departures come from the services running that day', () {
    final at = bundleDepartures(
      bundle(),
      'r1',
      's0',
      midnight: midnight,
      days: days,
    );
    // Monday: the weekday trip, plus the weekend trip the changed map puts
    // on this Monday as well.
    expect(
      at.map((t) => DateTime.fromMillisecondsSinceEpoch(t * 1000).hour),
      containsAll([8, 9]),
    );
    expect(at.first, midnight + 8 * 3600);
  });

  test('a pattern ending at the stop does not leave it', () {
    expect(
      bundleDepartures(bundle(), 'r1', 's1', midnight: midnight, days: days),
      isEmpty,
    );
  });

  test('an unknown route or stop has no departures', () {
    expect(
      bundleDepartures(bundle(), 'nope', 's0', midnight: midnight, days: days),
      isEmpty,
    );
    expect(
      bundleDepartures(bundle(), 'r1', 'nope', midnight: midnight, days: days),
      isEmpty,
    );
  });

  test('a service the weekly table never names runs nothing', () {
    final dated = bundle();
    (dated['patterns'] as List).add({
      'r': 'r1',
      's': ['s0', 's1'],
      't': [
        [10 * 3600, 10 * 3600 + 600],
      ],
      'v': [2],
    });
    (dated['services'] as List).add('ghost');

    expect(
      bundleDepartures(dated, 'r1', 's0', midnight: midnight, days: days),
      isNotEmpty,
    );
    expect(
      bundleDepartures(dated, 'r1', 's0', midnight: midnight, days: days),
      isNot(contains(midnight + 10 * 3600)),
    );
  });

  test('the store keeps a downloaded bundle whole or not at all', () async {
    final dir = await Directory.systemTemp.createTemp('offline');
    final store = OfflineStore(dir);

    expect(store.load(), isNull);
    await store.save('{"v": 2, "planner": {"v": 2}}', 'etag-1');
    expect(store.load(), {
      'v': 2,
      'planner': {'v': 2},
    });
    expect(store.tag, 'etag-1');
  });

  test('a bundle in a format this build does not read is missing', () async {
    final dir = await Directory.systemTemp.createTemp('offline');
    final store = OfflineStore(dir);

    for (final body in [
      '{"v": 1}',
      '{"v": 2}',
      '{"v": 2, "planner": {"v": 1}}',
      '{"v": 2, "planner": {"v": 3}}',
      'not json',
    ]) {
      await store.save(body, 'etag');
      expect(store.load(), isNull, reason: body);
    }
  });
}
