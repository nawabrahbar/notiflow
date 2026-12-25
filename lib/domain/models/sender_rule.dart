import 'schedule_rule.dart';

/// Per-sender or per-group notification rule (including VIP breakthrough rules).
class SenderRule {
  final String id;
  final String appKey;
  final String packageName;
  final int userId;
  final String senderPattern;
  final bool isGroup;
  final bool isVip;
  final ScheduleMode mode;
  final TimeOfDayValue? startTime;
  final TimeOfDayValue? endTime;

  /// Days of the week when this rule is active:
  /// 1 = Monday, 2 = Tuesday, ..., 7 = Sunday (matches DateTime.weekday).
  final Set<int> daysOfWeek;

  /// Whether a VIP match triggers a strong alert (sound/vibration).
  final bool strongAlert;
  final bool enabled;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SenderRule({
    required this.id,
    required this.appKey,
    required this.packageName,
    this.userId = 0,
    required this.senderPattern,
    this.isGroup = false,
    this.isVip = false,
    this.mode = ScheduleMode.allDayAllow,
    this.startTime,
    this.endTime,
    this.daysOfWeek = const {1, 2, 3, 4, 5, 6, 7},
    this.strongAlert = false,
    this.enabled = true,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isOvernight =>
      startTime != null && endTime != null && startTime!.isAfter(endTime!);

  /// Returns true if [senderPattern] matches any non-empty notification sender field.
  bool matchesSender(
    String title,
    String conversationTitle,
    String subText,
  ) {
    final pattern = senderPattern.trim().toLowerCase();
    if (pattern.isEmpty) return false;

    final candidates = isGroup
        ? [conversationTitle, title, subText]
        : [title, conversationTitle, subText];

    for (final raw in candidates) {
      final candidate = raw.trim().toLowerCase();
      if (candidate.isEmpty) continue;
      if (candidate == pattern || candidate.contains(pattern)) {
        return true;
      }
    }
    return false;
  }

  SenderRule copyWith({
    String? id,
    String? appKey,
    String? packageName,
    int? userId,
    String? senderPattern,
    bool? isGroup,
    bool? isVip,
    ScheduleMode? mode,
    TimeOfDayValue? startTime,
    bool clearStartTime = false,
    TimeOfDayValue? endTime,
    bool clearEndTime = false,
    Set<int>? daysOfWeek,
    bool? strongAlert,
    bool? enabled,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SenderRule(
      id: id ?? this.id,
      appKey: appKey ?? this.appKey,
      packageName: packageName ?? this.packageName,
      userId: userId ?? this.userId,
      senderPattern: senderPattern ?? this.senderPattern,
      isGroup: isGroup ?? this.isGroup,
      isVip: isVip ?? this.isVip,
      mode: mode ?? this.mode,
      startTime: clearStartTime ? null : (startTime ?? this.startTime),
      endTime: clearEndTime ? null : (endTime ?? this.endTime),
      daysOfWeek: daysOfWeek ?? this.daysOfWeek,
      strongAlert: strongAlert ?? this.strongAlert,
      enabled: enabled ?? this.enabled,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'appKey': appKey,
      'packageName': packageName,
      'userId': userId,
      'senderPattern': senderPattern,
      'isGroup': isGroup,
      'isVip': isVip,
      'mode': mode.toJson(),
      if (startTime != null) 'startTime': startTime!.toJson(),
      if (endTime != null) 'endTime': endTime!.toJson(),
      'daysOfWeek': daysOfWeek.toList()..sort(),
      'strongAlert': strongAlert,
      'enabled': enabled,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory SenderRule.fromJson(Map<String, dynamic> json) {
    final rawDays = json['daysOfWeek'] as List<dynamic>?;
    final validDays = <int>{};
    if (rawDays != null) {
      for (final item in rawDays) {
        if (item is int && item >= 1 && item <= 7) {
          validDays.add(item);
        }
      }
    }
    if (validDays.isEmpty) {
      validDays.addAll(const {1, 2, 3, 4, 5, 6, 7});
    }

    final rawStart = json['startTime'];
    final rawEnd = json['endTime'];
    final now = DateTime.now();

    return SenderRule(
      id: json['id'] as String,
      appKey: json['appKey'] as String,
      packageName: json['packageName'] as String,
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      senderPattern: json['senderPattern'] as String? ?? '',
      isGroup: json['isGroup'] as bool? ?? false,
      isVip: json['isVip'] as bool? ?? false,
      mode: ScheduleMode.fromJson(
        json['mode'] as String? ?? ScheduleMode.allDayAllow.name,
      ),
      startTime: rawStart is Map
          ? TimeOfDayValue.fromJson(Map<String, dynamic>.from(rawStart))
          : null,
      endTime: rawEnd is Map
          ? TimeOfDayValue.fromJson(Map<String, dynamic>.from(rawEnd))
          : null,
      daysOfWeek: validDays,
      strongAlert: json['strongAlert'] as bool? ?? false,
      enabled: json['enabled'] as bool? ?? true,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ?? now,
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? now,
    );
  }
}

/// Configuration for offline signal importance detection.
class SignalImportanceConfig {
  final List<String> importantKeywords;
  final List<String> ignoredKeywords;
  final Map<String, List<String>> importantSenders;
  final Map<String, List<String>> ignoredSenders;
  final bool gentleAlertForImportant;

  const SignalImportanceConfig({
    this.importantKeywords = const [],
    this.ignoredKeywords = const [],
    this.importantSenders = const {},
    this.ignoredSenders = const {},
    this.gentleAlertForImportant = false,
  });

  SignalImportanceConfig copyWith({
    List<String>? importantKeywords,
    List<String>? ignoredKeywords,
    Map<String, List<String>>? importantSenders,
    Map<String, List<String>>? ignoredSenders,
    bool? gentleAlertForImportant,
  }) {
    return SignalImportanceConfig(
      importantKeywords: importantKeywords ?? this.importantKeywords,
      ignoredKeywords: ignoredKeywords ?? this.ignoredKeywords,
      importantSenders: importantSenders ?? this.importantSenders,
      ignoredSenders: ignoredSenders ?? this.ignoredSenders,
      gentleAlertForImportant:
          gentleAlertForImportant ?? this.gentleAlertForImportant,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'importantKeywords': importantKeywords,
      'ignoredKeywords': ignoredKeywords,
      'importantSenders': importantSenders,
      'ignoredSenders': ignoredSenders,
      'gentleAlertForImportant': gentleAlertForImportant,
    };
  }

  factory SignalImportanceConfig.fromJson(Map<String, dynamic> json) {
    List<String> parseStringList(Object? raw) {
      if (raw is! List) return const [];
      return raw.whereType<String>().toList();
    }

    Map<String, List<String>> parseSenderMap(Object? raw) {
      if (raw is! Map) return const {};
      final result = <String, List<String>>{};
      for (final entry in raw.entries) {
        if (entry.key is String && entry.value is List) {
          result[entry.key as String] =
              (entry.value as List).whereType<String>().toList();
        }
      }
      return result;
    }

    return SignalImportanceConfig(
      importantKeywords: parseStringList(json['importantKeywords']),
      ignoredKeywords: parseStringList(json['ignoredKeywords']),
      importantSenders: parseSenderMap(json['importantSenders']),
      ignoredSenders: parseSenderMap(json['ignoredSenders']),
      gentleAlertForImportant:
          json['gentleAlertForImportant'] as bool? ?? false,
    );
  }
}

/// Result of offline signal importance classification.
class ImportanceEvaluation {
  final bool isImportant;
  final String reason;

  const ImportanceEvaluation({
    required this.isImportant,
    this.reason = '',
  });
}

/// Pure Dart offline evaluator for notification signal importance.
class SignalImportanceEvaluator {
  static final RegExp _otpCodeRegex = RegExp(r'\b\d{4,8}\b');

  static const List<String> _otpContextKeywords = [
    'otp',
    'verify',
    'verification',
    'passcode',
    'security code',
    'one-time',
    'one time',
    'auth code',
    'login code',
    '2fa',
    'pin',
    'code is',
    'code:',
  ];

  static const List<String> _urgentKeywords = [
    'urgent',
    'asap',
    'emergency',
    'immediately',
    'critical',
    'action required',
  ];

  static const List<String> _securityKeywords = [
    'security alert',
    'suspicious',
    'unauthorized',
    'new sign-in',
    'login attempt',
    'password reset',
    'fraud',
    'locked',
  ];

  static const List<String> _paymentKeywords = [
    'payment',
    'debited',
    'credited',
    'transaction',
    'invoice',
    'receipt',
    'upi',
    'refund',
    'transfer',
    'paid',
  ];

  static const List<String> _deliveryKeywords = [
    'out for delivery',
    'delivered',
    'arriving',
    'arrived',
    'shipped',
    'dispatched',
    'parcel',
    'tracking',
  ];

  static ImportanceEvaluation evaluate({
    required String title,
    required String message,
    String subText = '',
    required String appKey,
    String senderName = '',
    bool isVip = false,
    int burstCount = 1,
    SignalImportanceConfig config = const SignalImportanceConfig(),
  }) {
    if (isVip) {
      return const ImportanceEvaluation(
        isImportant: true,
        reason: 'VIP sender',
      );
    }

    final effectiveSender =
        (senderName.trim().isNotEmpty ? senderName : title)
            .trim()
            .toLowerCase();

    if (effectiveSender.isNotEmpty) {
      final ignoredForApp = config.ignoredSenders[appKey] ?? const [];
      for (final ignored in ignoredForApp) {
        final norm = ignored.trim().toLowerCase();
        if (norm.isNotEmpty &&
            (effectiveSender == norm || effectiveSender.contains(norm))) {
          return const ImportanceEvaluation(isImportant: false);
        }
      }

      final importantForApp = config.importantSenders[appKey] ?? const [];
      for (final important in importantForApp) {
        final norm = important.trim().toLowerCase();
        if (norm.isNotEmpty &&
            (effectiveSender == norm || effectiveSender.contains(norm))) {
          return const ImportanceEvaluation(
            isImportant: true,
            reason: 'Important sender',
          );
        }
      }
    }

    final combined = '$title $message $subText'.toLowerCase();

    for (final ignoredKw in config.ignoredKeywords) {
      final norm = ignoredKw.trim().toLowerCase();
      if (norm.isNotEmpty && combined.contains(norm)) {
        return const ImportanceEvaluation(isImportant: false);
      }
    }

    for (final importantKw in config.importantKeywords) {
      final norm = importantKw.trim().toLowerCase();
      if (norm.isNotEmpty && combined.contains(norm)) {
        return const ImportanceEvaluation(
          isImportant: true,
          reason: 'Important keyword',
        );
      }
    }

    if (_otpCodeRegex.hasMatch(combined) &&
        _otpContextKeywords.any(combined.contains)) {
      return const ImportanceEvaluation(
        isImportant: true,
        reason: 'OTP detected',
      );
    }

    if (_urgentKeywords.any(combined.contains)) {
      return const ImportanceEvaluation(
        isImportant: true,
        reason: 'Urgent keyword',
      );
    }

    if (_securityKeywords.any(combined.contains)) {
      return const ImportanceEvaluation(
        isImportant: true,
        reason: 'Security',
      );
    }

    if (_paymentKeywords.any(combined.contains)) {
      return const ImportanceEvaluation(
        isImportant: true,
        reason: 'Payment',
      );
    }

    if (_deliveryKeywords.any(combined.contains)) {
      return const ImportanceEvaluation(
        isImportant: true,
        reason: 'Delivery',
      );
    }

    if (burstCount >= 3) {
      return const ImportanceEvaluation(
        isImportant: true,
        reason: 'Repeated messages',
      );
    }

    return const ImportanceEvaluation(isImportant: false);
  }
}
