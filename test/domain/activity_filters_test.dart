// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';

void main() {
  const primary = ActivityAppKey(packageName: 'example.app');
  const clone = ActivityAppKey(packageName: 'example.app', userId: 10);
  Map<String, dynamic> event(DateTime date, {int? userId, bool? read}) => {
    'packageName': 'example.app',
    'userId': ?userId,
    'timestampMs': date.millisecondsSinceEpoch,
    'digestRead': ?read,
  };

  test('copies immutable app selections and distinguishes profiles', () {
    final mutable = {clone};
    final filter = ActivityFilters(apps: mutable, unreadOnly: true);
    mutable.clear();
    expect(() => filter.apps.clear(), throwsUnsupportedError);
    expect(
      filter.matches(event(DateTime(2026), userId: 10), isDigest: false),
      isTrue,
    );
    expect(filter.matches(event(DateTime(2026)), isDigest: false), isFalse);
    expect(
      ActivityFilters(apps: {primary})
          .matches(event(DateTime(2026)), isDigest: false),
      isTrue,
    );
    expect(
      filter.matches(
        event(DateTime(2026), userId: 10, read: true),
        isDigest: true,
      ),
      isFalse,
    );
    expect(
      filter.matches(
        event(DateTime(2026), userId: 10, read: true),
        isDigest: false,
      ),
      isTrue,
    );
    expect(
      ActivityFilters(unreadOnly: true).hasActiveFor(isDigest: false),
      isFalse,
    );
    expect(
      ActivityFilters(unreadOnly: true).hasActiveFor(isDigest: true),
      isTrue,
    );
    expect(filter.reset().hasActiveFor(isDigest: true), isFalse);
  });

  test('calendar presets include today and exclude next midnight', () {
    final now = DateTime(2026, 3, 10, 12);
    for (final (preset, days) in [
      (ActivityDatePreset.today, 1),
      (ActivityDatePreset.last7Days, 7),
      (ActivityDatePreset.last30Days, 30),
    ]) {
      final filter = ActivityFilters(datePreset: preset);
      bool matches(DateTime date) =>
          filter.matches(event(date), isDigest: false, now: now);
      expect(matches(DateTime(2026, 3, 10, 23, 59)), isTrue);
      expect(matches(DateTime(2026, 3, 11)), isFalse);
      expect(matches(DateTime(2026, 3, 11 - days)), isTrue);
      expect(matches(DateTime(2026, 3, 10 - days, 23, 59)), isFalse);
      expect(filter.matches({}, isDigest: false, now: now), isFalse);
    }
  });

  test('custom dates are inclusive and require a range', () {
    final range = DateTimeRange(
      start: DateTime(2026, 10, 31),
      end: DateTime(2026, 11, 1),
    );
    final filter = ActivityFilters(
      datePreset: ActivityDatePreset.custom,
      customRange: range,
    );
    expect(
      filter.matches(event(DateTime(2026, 11, 1, 23, 59)), isDigest: false),
      isTrue,
    );
    expect(
      filter.matches(event(DateTime(2026, 11, 2)), isDigest: false),
      isFalse,
    );
    expect(
      () => ActivityFilters(datePreset: ActivityDatePreset.custom),
      throwsArgumentError,
    );
    expect(
      filter
          .copyWith(datePreset: ActivityDatePreset.all, clearCustomRange: true)
          .customRange,
      isNull,
    );
  });
}
