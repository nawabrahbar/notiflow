// ignore: deprecated_member_use
import 'package:flutter/material.dart';

enum ActivityDatePreset { all, today, last7Days, last30Days, custom }

final ValueNotifier<ActivityFilters> activityFilters =
    ValueNotifier<ActivityFilters>(ActivityFilters());

@immutable
class ActivityAppKey {
  const ActivityAppKey({required this.packageName, this.userId = 0});

  final String packageName;
  final int userId;

  @override
  bool operator ==(Object other) =>
      other is ActivityAppKey &&
      other.packageName == packageName &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(packageName, userId);
}

@immutable
class ActivityFilterApp {
  const ActivityFilterApp({
    required this.key,
    required this.displayName,
    this.profileName,
    this.icon,
  });

  final ActivityAppKey key;
  final String displayName;
  final String? profileName;
  final Widget? icon;
}

@immutable
class ActivityFilters {
  ActivityFilters({
    Set<ActivityAppKey> apps = const {},
    this.datePreset = ActivityDatePreset.all,
    this.customRange,
    this.unreadOnly = false,
  }) : apps = Set.unmodifiable(apps) {
    if (customRange != null && customRange!.start.isAfter(customRange!.end)) {
      throw ArgumentError.value(customRange, 'customRange', 'Invalid range');
    }
    if (datePreset == ActivityDatePreset.custom && customRange == null) {
      throw ArgumentError('A custom date preset requires a date range');
    }
  }

  final Set<ActivityAppKey> apps;
  final ActivityDatePreset datePreset;
  final DateTimeRange? customRange;
  final bool unreadOnly;

  ActivityFilters copyWith({
    Set<ActivityAppKey>? apps,
    ActivityDatePreset? datePreset,
    DateTimeRange? customRange,
    bool clearCustomRange = false,
    bool? unreadOnly,
  }) => ActivityFilters(
    apps: apps ?? this.apps,
    datePreset: datePreset ?? this.datePreset,
    customRange: clearCustomRange ? null : customRange ?? this.customRange,
    unreadOnly: unreadOnly ?? this.unreadOnly,
  );

  ActivityFilters reset() => ActivityFilters();

  bool hasActiveFor({required bool isDigest}) =>
      apps.isNotEmpty ||
      datePreset != ActivityDatePreset.all ||
      (isDigest && unreadOnly);

  bool matches(
    Map<String, dynamic> event, {
    required bool isDigest,
    DateTime? now,
  }) {
    if (apps.isNotEmpty &&
        !apps.contains(
          ActivityAppKey(
            packageName: event['packageName'] is String
                ? event['packageName'] as String
                : '',
            userId: event['userId'] is num
                ? (event['userId'] as num).toInt()
                : 0,
          ),
        )) {
      return false;
    }
    if (isDigest && unreadOnly && event['digestRead'] == true) return false;
    if (datePreset == ActivityDatePreset.all) return true;

    final timestamp = event['timestampMs'];
    if (timestamp is! num) return false;
    final DateTime eventDate;
    try {
      eventDate = DateTime.fromMillisecondsSinceEpoch(timestamp.toInt());
    } on ArgumentError {
      return false;
    }
    final today = _day((now ?? DateTime.now()).toLocal());
    final DateTime start;
    final DateTime end;
    switch (datePreset) {
      case ActivityDatePreset.all:
        return true;
      case ActivityDatePreset.today:
        start = today;
        end = DateTime(today.year, today.month, today.day + 1);
      case ActivityDatePreset.last7Days:
        start = DateTime(today.year, today.month, today.day - 6);
        end = DateTime(today.year, today.month, today.day + 1);
      case ActivityDatePreset.last30Days:
        start = DateTime(today.year, today.month, today.day - 29);
        end = DateTime(today.year, today.month, today.day + 1);
      case ActivityDatePreset.custom:
        start = _day(customRange!.start);
        final last = _day(customRange!.end);
        end = DateTime(last.year, last.month, last.day + 1);
    }
    return !eventDate.isBefore(start) && eventDate.isBefore(end);
  }
}

DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);
