import 'package:commuterlviv/src/leave.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final noon = DateTime(2026, 12, 21, 12);
  final tomorrow =
      noon.add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;

  test('a leave time outlasts a short look elsewhere', () {
    final held = HeldLeave()..hold(tomorrow, noon);
    final left = noon.add(const Duration(hours: 3));
    held.leftAt(left);

    expect(
      held.at(left.add(HeldLeave.awayFor - const Duration(seconds: 1))),
      tomorrow,
    );
  });

  test('a leave time is now again after an hour out of sight', () {
    final held = HeldLeave()..hold(tomorrow, noon);

    expect(held.at(noon.add(HeldLeave.awayFor)), isNull);
    // and stays so
    expect(held.at(noon), isNull);
  });

  test('a leave time that has passed is now', () {
    final soon = noon.add(const Duration(minutes: 5));
    final held = HeldLeave()..hold(soon.millisecondsSinceEpoch ~/ 1000, noon);

    expect(held.at(soon), isNull);
  });
}
