import 'package:commuterlviv/src/leave.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final noon = DateTime(2026, 12, 21, 12);
  final tomorrowNine = Leaving(DateTime(2026, 12, 22), 9 * 60);

  test('a leave time outlasts a short look elsewhere', () {
    final held = HeldLeave()
      ..hold(tomorrowNine)
      ..leftAt(noon);

    final soon = noon.add(HeldLeave.awayFor - const Duration(seconds: 1));
    expect(held.open(soon), tomorrowNine);
    // The time in sight since is not time away
    expect(held.back(soon.add(HeldLeave.awayFor)), isFalse);
  });

  test('a leave time is now again after an hour out of sight', () {
    final held = HeldLeave()
      ..hold(tomorrowNine)
      ..leftAt(noon);

    expect(held.open(noon.add(HeldLeave.awayFor)), isNull);
    // and stays so
    expect(held.open(noon), isNull);
  });

  test('a planner opened past its leave time leaves now', () {
    final soon = noon.add(const Duration(minutes: 5));
    final held = HeldLeave()..hold(Leaving(noon, 12 * 60 + 5));

    expect(held.open(soon), isNull);
  });

  test('a later day still waiting for its time is kept', () {
    final held = HeldLeave()..hold(Leaving(DateTime(2026, 12, 22), null));

    expect(held.open(noon), Leaving(DateTime(2026, 12, 22), null));
  });

  group('leaving', () {
    final now = DateTime(2026, 12, 21, 18, 30, 40);
    final today = DateTime(2026, 12, 21);
    final tomorrow = DateTime(2026, 12, 22);
    int at(int y, int mo, int d, int h, int mi) =>
        DateTime(y, mo, d, h, mi).millisecondsSinceEpoch ~/ 1000;
    int? atOf(LeaveAt l) => l is LeaveAtTime ? l.at : null;

    test('today with no time is now, and a later day with none waits', () {
      expect(leaveAt(null, now), isA<LeaveNow>());
      expect(leaveAt(Leaving(today, null), now), isA<LeaveNow>());
      expect(leaveAt(Leaving(tomorrow, null), now), isA<LeaveNeedsTime>());
    });

    test('a time is on its own day, the one picked', () {
      expect(
        atOf(leaveAt(Leaving(tomorrow, 9 * 60), now)),
        at(2026, 12, 22, 9, 0),
      );
      expect(
        atOf(leaveAt(Leaving(today, 18 * 60 + 31), now)),
        at(2026, 12, 21, 18, 31),
      );
    });

    test('the current minute, or one just past, is now; a time well past '
        'today is not tomorrow', () {
      expect(leaveAt(Leaving(today, 18 * 60 + 30), now), isA<LeaveNow>());
      expect(leaveAt(Leaving(today, 18 * 60 + 26), now), isA<LeaveNow>());
      expect(leaveAt(Leaving(today, 18 * 60 + 25), now), isA<LeavePassed>());
    });

    test('a day gone by is today', () {
      final later = DateTime(2026, 12, 22, 0, 10);
      expect(settled(Leaving(today, null), later), isNull);
      expect(settled(Leaving(today, 60), later), Leaving(tomorrow, 60));
    });

    test('a time is read on the 24 h clock only', () {
      expect(parseClock('9'), 540);
      expect(parseClock('0900'), 540);
      expect(parseClock('930'), 570);
      expect(parseClock('21:30'), 21 * 60 + 30);
      expect(parseClock('21.30'), 21 * 60 + 30);
      expect(parseClock('24:00'), isNull);
      expect(parseClock('9:30 PM'), isNull);
      // One digit after the colon is the minutes; four digits are the clock
      expect(parseClock('7:5'), 7 * 60 + 5);
      expect(parseClock('730'), 7 * 60 + 30);
      expect(parseClock('0730'), 7 * 60 + 30);
      expect(parseClock('25:99'), isNull);
      expect(parseClock('7:'), isNull);
      expect(clockOf(21 * 60 + 5), '21:05');
    });

    test('a time typed digit by digit is taken only once whole', () {
      expect(wholeClock('1'), isFalse);
      expect(wholeClock('13'), isFalse);
      expect(wholeClock('130'), isFalse);
      expect(wholeClock('1300'), isTrue);
      expect(wholeClock('9:05'), isTrue);
      expect(wholeClock('2500'), isFalse);
    });

    test('a step moves by exactly 15 min, and back past the present today '
        'is now', () {
      expect(stepped(null, 1, true, now)?.to, 18 * 60 + 45);
      expect(stepped(null, -1, true, now), isNull);
      expect(stepped(18 * 60 + 45, -1, true, now), (to: null));
      expect(stepped(9 * 60, -1, false, now)?.to, 8 * 60 + 45);
      expect(stepped(9 * 60 + 5, 1, false, now)?.to, 9 * 60 + 20);
      expect(stepped(9 * 60 + 5, -1, false, now)?.to, 8 * 60 + 50);
      // From now at 18:34, +15 is 18:49, not the next quarter
      expect(
        stepped(null, 1, true, DateTime(2026, 12, 21, 18, 34))?.to,
        18 * 60 + 49,
      );
      expect(stepped(23 * 60 + 45, 1, false, now), isNull);
      expect(stepped(0, -1, false, now), isNull);
    });

    test('days are counted by the calendar, not by 24 hours', () {
      expect(daysAhead(DateTime(2026, 12, 22, 0, 5), now), 1);
      expect(daysAhead(DateTime(2026, 12, 21, 23, 59), now), 0);
    });
  });
}
