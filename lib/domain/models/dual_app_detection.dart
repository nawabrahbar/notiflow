/// Represents a cloned / dual-profile application detected on the device.
class DetectedDualApp {
  final String packageName;
  final int userId;
  final String displayName;
  final DateTime detectedAt;
  final int resetGeneration;

  const DetectedDualApp({
    required this.packageName,
    required this.userId,
    required this.displayName,
    required this.detectedAt,
    this.resetGeneration = 0,
  }) : assert(userId != 0, 'DetectedDualApp userId must be non-zero');

  /// Composite key identifying this cloned app (`<packageName>#<userId>`).
  String get appKey => '$packageName#$userId';

  DetectedDualApp copyWith({
    String? packageName,
    int? userId,
    String? displayName,
    DateTime? detectedAt,
    int? resetGeneration,
  }) {
    return DetectedDualApp(
      packageName: packageName ?? this.packageName,
      userId: userId ?? this.userId,
      displayName: displayName ?? this.displayName,
      detectedAt: detectedAt ?? this.detectedAt,
      resetGeneration: resetGeneration ?? this.resetGeneration,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'packageName': packageName,
      'userId': userId,
      'displayName': displayName,
      'detectedAt': detectedAt.toIso8601String(),
      'resetGeneration': resetGeneration,
    };
  }

  factory DetectedDualApp.fromJson(Map<String, dynamic> json) {
    final userId = (json['userId'] as num).toInt();
    if (userId == 0) {
      throw const FormatException('DetectedDualApp userId must be non-zero');
    }

    final rawDetectedAt = json['detectedAt'];
    final DateTime detectedAt;
    if (rawDetectedAt is String) {
      detectedAt = DateTime.parse(rawDetectedAt);
    } else if (rawDetectedAt is num) {
      detectedAt = DateTime.fromMillisecondsSinceEpoch(rawDetectedAt.toInt());
    } else {
      detectedAt = DateTime.now();
    }

    return DetectedDualApp(
      packageName: json['packageName'] as String,
      userId: userId,
      displayName: json['displayName'] as String,
      detectedAt: detectedAt,
      resetGeneration: (json['resetGeneration'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DetectedDualApp &&
          runtimeType == other.runtimeType &&
          packageName == other.packageName &&
          userId == other.userId &&
          displayName == other.displayName &&
          detectedAt == other.detectedAt;

  @override
  int get hashCode =>
      Object.hash(packageName, userId, displayName, detectedAt);

  @override
  String toString() =>
      'DetectedDualApp(appKey: $appKey, displayName: $displayName, detectedAt: $detectedAt)';
}
