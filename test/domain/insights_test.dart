import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/domain/models/insights.dart';

void main() {
  test('coverage detects a collection gap and an incomplete first day', () {
    final start = DateTime(2026, 11, 1);
    final middle = DateTime(2026, 11, 2);
    final end = DateTime(2026, 11, 3);
    final paused = Insights(
      enabled: true,
      buckets: const [],
      coverage: [
        InsightCoverage(start, middle),
        InsightCoverage(middle.add(const Duration(hours: 1)), null),
      ],
    );
    expect(paused.covers(start, end), isFalse);
    expect(paused.covers(middle.add(const Duration(hours: 2)), end), isTrue);
    expect(
      paused.covers(start.subtract(const Duration(hours: 1)), end),
      isFalse,
    );
  });
}
