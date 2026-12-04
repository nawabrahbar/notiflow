class InsightBucket {
  const InsightBucket({
    required this.packageName,
    required this.appName,
    required this.hour,
    required this.allowed,
    required this.silenced,
  });

  final String packageName;
  final String appName;
  final DateTime hour;
  final int allowed;
  final int silenced;

  factory InsightBucket.fromJson(Map<String, dynamic> json) => InsightBucket(
    packageName: json['packageName'] as String,
    appName: json['appName'] as String,
    hour: DateTime.fromMillisecondsSinceEpoch(json['hourMs'] as int),
    allowed: json['allowed'] as int,
    silenced: json['silenced'] as int,
  );
}

class InsightCoverage {
  const InsightCoverage(this.start, this.end);
  final DateTime start;
  final DateTime? end;
}

class Insights {
  const Insights({
    required this.enabled,
    required this.buckets,
    required this.coverage,
  });
  final bool enabled;
  final List<InsightBucket> buckets;
  final List<InsightCoverage> coverage;

  factory Insights.fromJson(Map<String, dynamic> json) => Insights(
    enabled: json['enabled'] as bool,
    buckets: (json['buckets'] as List)
        .map(
          (item) =>
              InsightBucket.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(),
    coverage: (json['coverage'] as List).map((item) {
      final data = Map<String, dynamic>.from(item as Map);
      return InsightCoverage(
        DateTime.fromMillisecondsSinceEpoch(data['startMs'] as int),
        data['endMs'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(data['endMs'] as int),
      );
    }).toList(),
  );

  bool covers(DateTime start, DateTime end) {
    var cursor = start;
    for (final interval in coverage) {
      if (interval.start.isAfter(cursor)) return false;
      final intervalEnd = interval.end ?? end;
      if (intervalEnd.isAfter(cursor)) cursor = intervalEnd;
      if (!cursor.isBefore(end)) return true;
    }
    return false;
  }
}
