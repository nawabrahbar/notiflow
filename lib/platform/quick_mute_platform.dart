import '../domain/models/temporary_override.dart';

class GlobalOverrideState {
  final bool initialized;
  final List<TemporaryOverride> overrides;

  const GlobalOverrideState({
    required this.initialized,
    required this.overrides,
  });

  factory GlobalOverrideState.fromJson(Map<dynamic, dynamic> json) {
    final initialized = json['initialized'];
    final entries = json['overrides'];
    if (initialized is! bool || entries is! List) {
      throw const FormatException('Invalid native Quick Mute state');
    }
    final overrides = <TemporaryOverride>[];
    for (final entry in entries) {
      if (entry is! Map) {
        throw const FormatException('Invalid native global override');
      }
      final item = Map<String, dynamic>.from(entry);
      bool hasDate(String isoKey, String epochKey) =>
          (item[epochKey] is int && (item[epochKey] as int) > 0) ||
          (item[isoKey] is String &&
              DateTime.tryParse(item[isoKey] as String) != null);
      if (item['id'] is! String ||
          (item['id'] as String).isEmpty ||
          !const {
            'global',
            'global_mute',
            'global_allow',
          }.contains(item['appId']) ||
          !const {'allow', 'block'}.contains(item['mode']) ||
          !hasDate('startDateTime', 'startMs') ||
          !hasDate('endDateTime', 'endMs')) {
        throw const FormatException('Invalid native global override');
      }
      final override = TemporaryOverride.fromJson(item);
      if (!override.endDateTime.isAfter(override.startDateTime)) {
        throw const FormatException('Invalid native override interval');
      }
      overrides.add(override);
    }
    return GlobalOverrideState(
      initialized: initialized,
      overrides: overrides,
    );
  }
}

/// Optional capability for platforms with native writers such as Android widgets.
abstract interface class QuickMutePlatform {
  Future<GlobalOverrideState> readGlobalOverrides();
  Future<GlobalOverrideState> changeGlobalOverride({
    required String action,
    Duration? duration,
    TemporaryOverride? replacement,
  });
  void addGlobalOverridesListener(void Function() listener);
  void removeGlobalOverridesListener(void Function() listener);
}
