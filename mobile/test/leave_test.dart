import 'package:commuterlviv/src/leave.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final noon = DateTime(2026, 12, 21, 12);
  final tomorrow =
      noon.add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;

  test('a leave time outlasts a short look elsewhere', () {
    final held = HeldLeave()
      ..hold(tomorrow)
      ..leftAt(noon);

    final soon = noon.add(HeldLeave.awayFor - const Duration(seconds: 1));
    expect(held.open(soon), tomorrow);
    // The time in sight since is not time away
    expect(held.back(soon.add(HeldLeave.awayFor)), isFalse);
  });

  test('a leave time is now again after an hour out of sight', () {
    final held = HeldLeave()
      ..hold(tomorrow)
      ..leftAt(noon);

    expect(held.open(noon.add(HeldLeave.awayFor)), isNull);
    // and stays so
    expect(held.open(noon), isNull);
  });

  test('a planner opened past its leave time leaves now', () {
    final soon = noon.add(const Duration(minutes: 5));
    final held = HeldLeave()..hold(soon.millisecondsSinceEpoch ~/ 1000);

    expect(held.open(soon), isNull);
  });
}
