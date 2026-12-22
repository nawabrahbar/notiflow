/// Pure calculation logic for the Overnight Quick Mute feature (NF-024).
///
/// Computes whether an overnight mute starts immediately (when the current time
/// is already inside the configured overnight window) or is scheduled for the
/// next upcoming window, validates minimum separation between start and end
/// times, and formats minute-of-day values for 12-hour or 24-hour display.
const int defaultOvernightStartMinutes = 21 * 60; // 9:00 PM
const int defaultOvernightEndMinutes = 6 * 60; // 6:00 AM
const int minOvernightGapMinutes = 60;
const int _minutesPerDay = 24 * 60;

/// SharedPreferences keys for customized overnight Quick Mute times.
const String prefOvernightStartMinutesKey = 'pref_overnight_start_minutes';
const String prefOvernightEndMinutesKey = 'pref_overnight_end_minutes';

/// Resolved overnight mute window produced by [computeOvernightWindow].
class OvernightWindow {
  final DateTime start;
  final DateTime end;
  final bool startsImmediately;

  const OvernightWindow({
    required this.start,
    required this.end,
    required this.startsImmediately,
  });

  Duration get duration => end.difference(start);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OvernightWindow &&
        other.start == start &&
        other.end == end &&
        other.startsImmediately == startsImmediately;
  }

  @override
  int get hashCode => Object.hash(start, end, startsImmediately);

  @override
  String toString() =>
      'OvernightWindow(start: $start, end: $end, startsImmediately: $startsImmediately)';
}

int _normalizeMinutes(int minutes) =>
    ((minutes % _minutesPerDay) + _minutesPerDay) % _minutesPerDay;

DateTime _dateAtMinutes(
  DateTime base,
  int dayOffset,
  int minutesFromMidnight,
) {
  final hour = minutesFromMidnight ~/ 60;
  final minute = minutesFromMidnight % 60;
  return base.isUtc
      ? DateTime.utc(base.year, base.month, base.day + dayOffset, hour, minute)
      : DateTime(base.year, base.month, base.day + dayOffset, hour, minute);
}

/// Computes the active or upcoming overnight window relative to [now].
///
/// - When [now] falls inside `[startMinutes, endMinutes)` (supporting both
///   overnight wrap when `startMinutes > endMinutes` and same-day windows when
///   `startMinutes < endMinutes`), returns `startsImmediately: true` with
///   `start: now` and `end` at the next occurrence of [endMinutes].
/// - Otherwise, returns `startsImmediately: false` with `start` at the next
///   occurrence of [startMinutes] and `end` at its matching [endMinutes].
OvernightWindow computeOvernightWindow({
  required DateTime now,
  int startMinutes = defaultOvernightStartMinutes,
  int endMinutes = defaultOvernightEndMinutes,
}) {
  final startMin = _normalizeMinutes(startMinutes);
  final endMin = _normalizeMinutes(endMinutes);
  final nowMinutes = now.hour * 60 + now.minute;

  if (startMin > endMin) {
    // Overnight wrap across midnight (e.g. 21:00 -> 06:00).
    if (nowMinutes >= startMin) {
      return OvernightWindow(
        start: now,
        end: _dateAtMinutes(now, 1, endMin),
        startsImmediately: true,
      );
    }
    if (nowMinutes < endMin) {
      return OvernightWindow(
        start: now,
        end: _dateAtMinutes(now, 0, endMin),
        startsImmediately: true,
      );
    }
    return OvernightWindow(
      start: _dateAtMinutes(now, 0, startMin),
      end: _dateAtMinutes(now, 1, endMin),
      startsImmediately: false,
    );
  }

  if (startMin < endMin) {
    // Same-day window (e.g. 01:00 -> 07:00).
    if (nowMinutes >= startMin && nowMinutes < endMin) {
      return OvernightWindow(
        start: now,
        end: _dateAtMinutes(now, 0, endMin),
        startsImmediately: true,
      );
    }
    final dayOffset = nowMinutes < startMin ? 0 : 1;
    return OvernightWindow(
      start: _dateAtMinutes(now, dayOffset, startMin),
      end: _dateAtMinutes(now, dayOffset, endMin),
      startsImmediately: false,
    );
  }

  // Degenerate equal-time fallback (validated inputs keep >= 60 min apart).
  if (nowMinutes == startMin) {
    return OvernightWindow(
      start: now,
      end: _dateAtMinutes(now, 1, endMin),
      startsImmediately: true,
    );
  }
  final startDayOffset = nowMinutes < startMin ? 0 : 1;
  return OvernightWindow(
    start: _dateAtMinutes(now, startDayOffset, startMin),
    end: _dateAtMinutes(now, startDayOffset + 1, endMin),
    startsImmediately: false,
  );
}

/// Returns true when the circular 24-hour distance between [startMinutes] and
/// [endMinutes] is at least [minOvernightGapMinutes] (60 minutes).
bool isValidOvernightGap(int startMinutes, int endMinutes) {
  final start = _normalizeMinutes(startMinutes);
  final end = _normalizeMinutes(endMinutes);
  final diff = (start - end).abs();
  final circular = diff < _minutesPerDay - diff ? diff : _minutesPerDay - diff;
  return circular >= minOvernightGapMinutes;
}

/// Formats a minute-of-day value (0..1439) in 12-hour or 24-hour notation.
String formatMinutesLabel(int minutes, {required bool use24Hour}) {
  final normalized = _normalizeMinutes(minutes);
  final hour = normalized ~/ 60;
  final minute = normalized % 60;
  final minuteStr = minute.toString().padLeft(2, '0');
  if (use24Hour) {
    final hourStr = hour.toString().padLeft(2, '0');
    return '$hourStr:$minuteStr';
  }
  final period = hour >= 12 ? 'PM' : 'AM';
  final hour12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$hour12:$minuteStr $period';
}
