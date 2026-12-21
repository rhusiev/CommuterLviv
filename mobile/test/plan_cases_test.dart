/// The phone's scheduled planner against the committed fixture: every case
/// in `tests/plan_cases.json` must answer exactly as the server's does -
/// same options, order, legs, stops, backups and times. `pts` is left out
/// everywhere: where a leg goes is drawn separately.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:commuterlviv/src/models.dart';
import 'package:commuterlviv/src/offline.dart';
import 'package:commuterlviv/src/plan/plan.dart';

/// `CLV_PLAN_CASES` points the same test at a real-city parity file from
/// `python -m commuterlviv plan --parity`; nothing in the test changes.
Map<String, dynamic> _fixture() => jsonDecode(
  File(Platform.environment['CLV_PLAN_CASES'] ?? '../tests/plan_cases.json')
      .readAsStringSync(),
) as Map<String, dynamic>;

/// The test city's catalog, as the fixture carries it, so the wire's
/// catalog positions match the fixture's.
Catalog _catalog(Map<String, dynamic> fixture) =>
    Catalog.fromJson(fixture['catalog'] as Map<String, dynamic>);

/// The answer as the fixture carries it: JSON maps, comparable with `equals`.
dynamic _norm(dynamic v) {
  if (v is List) return [for (final x in v) _norm(x)];
  if (v is Map) {
    final m = v.map((k, val) => MapEntry(k as String, val));
    if (m.containsKey('option') && m.containsKey('rides')) {
      // A backup: the wire carries `planned` per ride, the models
      // round-trip at the backup level. Unify them.
      final rides = (m['rides'] as List).cast<Map>();
      final planned = m['planned'] is List
          ? (m['planned'] as List).toList()
          : [for (final r in rides) r['planned']];
      return {
        'rides': [
          for (var i = 0; i < rides.length; i++)
            {
              'route': rides[i]['route'],
              'dep': rides[i]['dep'],
              'arr': rides[i]['arr'],
              'a': rides[i]['a'],
              'b': rides[i]['b'],
              'live': rides[i]['live'],
              'planned': planned[i],
            },
        ],
        'arr': m['arr'],
        'walk': m['walk'],
        'option': m['option'],
      };
    }
    if (m['kind'] == 'walk') {
      return {
        'kind': 'walk',
        'dep': m['dep'],
        'arr': m['arr'],
        'a': m['a'],
        'b': m['b'],
      };
    }
    final out = <String, dynamic>{};
    for (final e in m.entries) {
      final k = e.key;
      if (k == 'pts' || k == 'later') continue;
      if ((k == 'aboard' || k == 'hurry') && e.value == false) continue;
      if (k == 'stops' && e.value == null) continue;
      out[k] = _norm(e.value);
    }
    return out;
  }
  return v;
}

List<dynamic> _answerJson(List<Journey> options) =>
    _norm([for (final o in options) jsonDecode(jsonEncode(o.toJson()))])
        as List<dynamic>;

void main() {
  late Map<String, dynamic> fixture;
  late Map<String, dynamic> bundle;
  late Catalog catalog;

  setUpAll(() {
    fixture = _fixture();
    bundle = fixture['bundle'] as Map<String, dynamic>;
    catalog = _catalog(fixture);
  });

  /// The fixture's service day, whatever zone the test runner is in: the
  /// planner derives a day per search, so the test states which one it means.
  ({int midnight, List<String> days}) dayOf(double now) {
    final base = (fixture['midnight'] as num).toInt();
    final days = [for (final d in fixture['days'] as List) d as String];
    final k = ((now - base) / 86400).floor();
    final day = DateTime.parse(days[1]).add(Duration(days: k));
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return (
      midnight: base + k * 86400,
      days: [
        iso(day.subtract(const Duration(days: 1))),
        iso(day),
        iso(day.add(const Duration(days: 1))),
      ],
    );
  }

  LocalPlanner makePlanner({double? clock}) => LocalPlanner.fromBundle(
    bundle,
    catalog,
    midnight: (fixture['midnight'] as num).toInt(),
    days: [for (final d in fixture['days'] as List) d as String],
    dayOf: dayOf,
    clock: () => clock ?? (fixture['now'] as num).toDouble(),
  );

  LatLng latLng(List<dynamic> p) =>
      LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble());

  test('every case plans exactly what the server sent', () async {
    final planner = makePlanner();
    for (final c in fixture['cases'] as List) {
      final caseMap = c as Map<String, dynamic>;
      final answer = await planner.plan(
        latLng(caseMap['from'] as List),
        latLng(caseMap['to'] as List),
        at: (caseMap['at'] as num).toDouble(),
        speed: (caseMap['speed'] as num).toDouble(),
        hurry: (caseMap['hurry'] as num?)?.toDouble(),
        avoid: {for (final a in caseMap['avoid'] as List) a as String},
        close: caseMap['close'] as bool,
      );
      expect(
        _answerJson(answer.options),
        equals((caseMap['answer'] as Map)['options']),
        reason: caseMap['name'] as String,
      );
    }
  });

  group('with the timetable off', () {
    late Map<String, dynamic> asked;
    late double at;

    setUp(() {
      asked = (fixture['cases'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere(
            (c) => ((c['answer'] as Map)['options'] as List).any(
              (o) => ((o as Map)['rides'] as num) > 0,
            ),
          );
      at = (asked['at'] as num).toDouble();
    });

    Future<List<Journey>> options(double clock, {required bool later}) async {
      final answer = await makePlanner(clock: clock).plan(
        latLng(asked['from'] as List),
        latLng(asked['to'] as List),
        at: later ? at : null,
        speed: (asked['speed'] as num).toDouble(),
        hurry: (asked['hurry'] as num?)?.toDouble(),
        avoid: {for (final a in asked['avoid'] as List) a as String},
        close: asked['close'] as bool,
        timetable: false,
      );
      return answer.options;
    }

    test('a journey leaving now rides nothing', () async {
      final got = await options(at, later: false);
      expect(got, isNotEmpty);
      expect(got.every((j) => j.rides == 0), isTrue);
    });

    test('a later one rides what leaves after vehicles are tracked', () async {
      final got = await options(at - 40 * 60, later: true);
      final rides = [
        for (final j in got)
          for (final leg in j.legs)
            if (leg.kind == 'ride') leg.dep,
      ];
      expect(rides, isNotEmpty);
      expect(rides.every((dep) => dep >= at + 5 * 60), isTrue);
    });

    test('one on another day answers as with the timetable on', () async {
      expect(
        _answerJson(await options(at - 86400, later: true)),
        equals((asked['answer'] as Map)['options']),
      );
    });
  });

  test('departures come from the bundle the way they do on the server', () {
    for (final d in fixture['departures'] as List) {
      final dep = d as Map<String, dynamic>;
      final days = fixture['days'] as List;
      expect(
        bundleDepartures(
          bundle,
          dep['route'] as String,
          dep['stop'] as String,
          midnight: (fixture['midnight'] as num).toInt(),
          days: [days[0] as String, days[1] as String],
        ),
        equals([for (final t in dep['dep'] as List) t as int]),
        reason: '${dep['route']} ${dep['stop']}',
      );
    }
  });

  test('a bundle it does not know is refused by name', () {
    Map<String, dynamic> copy() =>
        jsonDecode(jsonEncode(bundle)) as Map<String, dynamic>;

    final old = copy()..['v'] = 1;
    expect(
      () => LocalPlanner.fromBundle(
        old,
        catalog,
        midnight: 0,
        days: const ['2026-10-04', '2026-10-05', '2026-10-06'],
      ),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', contains(' v ')),
      ),
    );

    final changed = copy()..['planner']['constants']['keep'] = 7;
    expect(
      () => LocalPlanner.fromBundle(
        changed,
        catalog,
        midnight: 0,
        days: const ['2026-10-04', '2026-10-05', '2026-10-06'],
      ),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', contains('keep')),
      ),
    );
  });

  test('a backup takes the leg after its boarding stop', () async {
    final planner = makePlanner();
    // The first option with a backup to take.
    (Map<String, dynamic>, int, int)? picked;
    outer:
    for (final c in fixture['cases'] as List) {
      final caseMap = c as Map<String, dynamic>;
      final options = (caseMap['answer'] as Map)['options'] as List;
      for (var oi = 0; oi < options.length; oi++) {
        // A hurry option's wire walk is clamped to the ride's departure, while
        // its backup keeps the internal walk; the server's backup does too.
        if ((options[oi] as Map)['hurry'] == true) continue;
        final legs = (options[oi] as Map)['legs'] as List;
        for (var li = 0; li < legs.length; li++) {
          final backs = (legs[li] as Map)['backups'] as List?;
          if ((backs ?? const []).isNotEmpty) {
            picked = (caseMap, oi, li);
            break outer;
          }
        }
      }
    }
    expect(picked, isNotNull, reason: 'no shipped case carries backups');
    final (caseMap, oi, li) = picked!;

    // Held by answer identity: plan once, then take backups off it twice.
    final answer = await planner.plan(
      latLng(caseMap['from'] as List),
      latLng(caseMap['to'] as List),
      at: (caseMap['at'] as num).toDouble(),
      speed: (caseMap['speed'] as num).toDouble(),
      hurry: (caseMap['hurry'] as num?)?.toDouble(),
      avoid: {for (final a in caseMap['avoid'] as List) a as String},
      close: caseMap['close'] as bool,
    );
    final first = await planner.backup(answer, oi, li, 0);
    final second = await planner.backup(answer, oi, li, 0);
    expect(jsonEncode(second.toJson()), jsonEncode(first.toJson()));

    final option = answer.options[oi];
    final got =
        _norm(jsonDecode(jsonEncode(first.toJson()))) as Map<String, dynamic>;
    final wantLegs =
        _norm(jsonDecode(jsonEncode(option.toJson()))) as Map<String, dynamic>;
    // The legs up to the boarding stop are the option's own.
    expect(
      (got['legs'] as List).sublist(0, li),
      equals((wantLegs['legs'] as List).sublist(0, li)),
    );
    // Then the backup's way to the door: rides with their walks between.
    final back = ((wantLegs['legs'] as List)[li] as Map)['backups'] as List;
    final rides = ((back[0] as Map)['rides'] as List).cast<Map>();
    var at = li;
    final legs = got['legs'] as List;
    for (var k = 0; k < rides.length; k++) {
      final ride = legs[at++] as Map;
      expect(ride['kind'], 'ride');
      expect(ride['live'], isFalse);
      expect(ride['veh'], isNull);
      expect(ride['confidence'], 'schedule');
      expect(ride['dep'], rides[k]['dep']);
      expect(ride['arr'], rides[k]['arr']);
      final to = k + 1 < rides.length ? rides[k + 1]['a'] : -1;
      if (to != ride['b']) {
        final walk = legs[at++] as Map;
        expect(walk['kind'], 'walk');
        expect(walk['b'], to);
      }
    }
    expect(at, legs.length);
    expect((legs.last as Map)['b'], -1);
  });
}
