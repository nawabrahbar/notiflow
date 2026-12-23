import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/domain/engine/overnight_schedule.dart';

void main() {
  group('computeOvernightWindow', () {
    test('daytime tap (4:00 PM) schedules 21:00 tonight to 06:00 tomorrow', () {
      final now = DateTime(2026, 12, 22, 16, 0);
      final window = computeOvernightWindow(now: now);

      expect(window.startsImmediately, isFalse);
      expect(window.start, DateTime(2026, 12, 22, 21, 0));
      expect(window.end, DateTime(2026, 12, 23, 6, 0));
      expect(window.duration, const Duration(hours: 9));
    });

    test('late-night tap (11:00 PM) starts immediately until 06:00 tomorrow', () {
      final now = DateTime(2026, 12, 22, 23, 0);
      final window = computeOvernightWindow(now: now);

      expect(window.startsImmediately, isTrue);
      expect(window.start, now);
      expect(window.end, DateTime(2026, 12, 23, 6, 0));
      expect(window.duration, const Duration(hours: 7));
    });

    test('midnight tap (12:00 AM) starts immediately until 06:00 same day', () {
      final now = DateTime(2026, 12, 23, 0, 0);
      final window = computeOvernightWindow(now: now);

      expect(window.startsImmediately, isTrue);
      expect(window.start, now);
      expect(window.end, DateTime(2026, 12, 23, 6, 0));
      expect(window.duration, const Duration(hours: 6));
    });

    test('early-morning tap (2:00 AM) starts immediately until 06:00 same day', () {
      final now = DateTime(2026, 12, 23, 2, 0);
      final window = computeOvernightWindow(now: now);

      expect(window.startsImmediately, isTrue);
      expect(window.start, now);
      expect(window.end, DateTime(2026, 12, 23, 6, 0));
      expect(window.duration, const Duration(hours: 4));
    });

    test('exact boundary times: 21:00 starts immediately, 06:00 schedules tonight', () {
      final atStart = DateTime(2026, 12, 22, 21, 0);
      final startWindow = computeOvernightWindow(now: atStart);
      expect(startWindow.startsImmediately, isTrue);
      expect(startWindow.start, atStart);
      expect(startWindow.end, DateTime(2026, 12, 23, 6, 0));

      final justBeforeEnd = DateTime(2026, 12, 23, 5, 59);
      final beforeEndWindow = computeOvernightWindow(now: justBeforeEnd);
      expect(beforeEndWindow.startsImmediately, isTrue);
      expect(beforeEndWindow.start, justBeforeEnd);
      expect(beforeEndWindow.end, DateTime(2026, 12, 23, 6, 0));

      final atEnd = DateTime(2026, 12, 23, 6, 0);
      final endWindow = computeOvernightWindow(now: atEnd);
      expect(endWindow.startsImmediately, isFalse);
      expect(endWindow.start, DateTime(2026, 12, 23, 21, 0));
      expect(endWindow.end, DateTime(2026, 12, 24, 6, 0));
    });

    test('custom overnight times (22:30 - 07:30)', () {
      const startMin = 22 * 60 + 30;
      const endMin = 7 * 60 + 30;

      final daytime = DateTime(2026, 12, 22, 18, 15);
      final scheduled = computeOvernightWindow(
        now: daytime,
        startMinutes: startMin,
        endMinutes: endMin,
      );
      expect(scheduled.startsImmediately, isFalse);
      expect(scheduled.start, DateTime(2026, 12, 22, 22, 30));
      expect(scheduled.end, DateTime(2026, 12, 23, 7, 30));

      final lateNight = DateTime(2026, 12, 22, 23, 15);
      final immediate = computeOvernightWindow(
        now: lateNight,
        startMinutes: startMin,
        endMinutes: endMin,
      );
      expect(immediate.startsImmediately, isTrue);
      expect(immediate.start, lateNight);
      expect(immediate.end, DateTime(2026, 12, 23, 7, 30));

      final earlyMorning = DateTime(2026, 12, 23, 6, 45);
      final morningImmediate = computeOvernightWindow(
        now: earlyMorning,
        startMinutes: startMin,
        endMinutes: endMin,
      );
      expect(morningImmediate.startsImmediately, isTrue);
      expect(morningImmediate.start, earlyMorning);
      expect(morningImmediate.end, DateTime(2026, 12, 23, 7, 30));
    });

    test('same-day window (01:00 - 07:00) handles before, inside, and after', () {
      const startMin = 1 * 60;
      const endMin = 7 * 60;

      final before = computeOvernightWindow(
        now: DateTime(2026, 12, 22, 0, 30),
        startMinutes: startMin,
        endMinutes: endMin,
      );
      expect(before.startsImmediately, isFalse);
      expect(before.start, DateTime(2026, 12, 22, 1, 0));
      expect(before.end, DateTime(2026, 12, 22, 7, 0));

      final inside = computeOvernightWindow(
        now: DateTime(2026, 12, 22, 3, 15),
        startMinutes: startMin,
        endMinutes: endMin,
      );
      expect(inside.startsImmediately, isTrue);
      expect(inside.start, DateTime(2026, 12, 22, 3, 15));
      expect(inside.end, DateTime(2026, 12, 22, 7, 0));

      final after = computeOvernightWindow(
        now: DateTime(2026, 12, 22, 9, 0),
        startMinutes: startMin,
        endMinutes: endMin,
      );
      expect(after.startsImmediately, isFalse);
      expect(after.start, DateTime(2026, 12, 23, 1, 0));
      expect(after.end, DateTime(2026, 12, 23, 7, 0));
    });
  });

  group('isValidOvernightGap', () {
    test('accepts default and custom gaps >= 60 minutes', () {
      expect(
        isValidOvernightGap(
          defaultOvernightStartMinutes,
          defaultOvernightEndMinutes,
        ),
        isTrue,
      );
      expect(isValidOvernightGap(22 * 60 + 30, 7 * 60 + 30), isTrue);
      expect(isValidOvernightGap(21 * 60, 22 * 60), isTrue);
      expect(isValidOvernightGap(23 * 60 + 30, 0 * 60 + 30), isTrue);
    });

    test('rejects gaps under 60 minutes including across midnight', () {
      expect(isValidOvernightGap(21 * 60, 21 * 60), isFalse);
      expect(isValidOvernightGap(21 * 60, 21 * 60 + 59), isFalse);
      expect(isValidOvernightGap(23 * 60 + 30, 0 * 60 + 15), isFalse);
      expect(isValidOvernightGap(0 * 60 + 10, 23 * 60 + 20), isFalse);
    });
  });

  group('formatMinutesLabel', () {
    test('formats 12-hour and 24-hour labels accurately', () {
      expect(
        formatMinutesLabel(defaultOvernightStartMinutes, use24Hour: false),
        '9:00 PM',
      );
      expect(
        formatMinutesLabel(defaultOvernightStartMinutes, use24Hour: true),
        '21:00',
      );
      expect(
        formatMinutesLabel(defaultOvernightEndMinutes, use24Hour: false),
        '6:00 AM',
      );
      expect(
        formatMinutesLabel(defaultOvernightEndMinutes, use24Hour: true),
        '06:00',
      );
      expect(formatMinutesLabel(0, use24Hour: false), '12:00 AM');
      expect(formatMinutesLabel(0, use24Hour: true), '00:00');
      expect(formatMinutesLabel(12 * 60, use24Hour: false), '12:00 PM');
      expect(formatMinutesLabel(12 * 60, use24Hour: true), '12:00');
      expect(formatMinutesLabel(22 * 60 + 30, use24Hour: false), '10:30 PM');
      expect(formatMinutesLabel(22 * 60 + 30, use24Hour: true), '22:30');
    });
  });
}
