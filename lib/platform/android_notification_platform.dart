import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

import '../domain/models/digest_window.dart';
import '../domain/models/dual_app_detection.dart';
import '../domain/models/insights.dart';
import '../domain/models/managed_app.dart';
import '../domain/models/schedule_rule.dart';
import '../domain/models/global_vip.dart';
import '../domain/models/temporary_override.dart';
import 'notification_platform_interface.dart';
import 'quick_mute_platform.dart';

/// Android implementation of [NotificationPlatformInterface] communicating via [MethodChannel].
class AndroidNotificationPlatform
    implements NotificationPlatformInterface, QuickMutePlatform {
  static const MethodChannel _channel = MethodChannel(
    'com.notificationhandler/bridge',
  );

  static Future<void> openPlayStore() =>
      _channel.invokeMethod<void>('openPlayStore');

  static Future<void> openSocialProfile(String profile) =>
      _channel.invokeMethod<void>('openSocialProfile', {'profile': profile});

  static Future<void> openPrivacyPolicy() =>
      _channel.invokeMethod<void>('openPrivacyPolicy');

  @override
  Future<Map<String, dynamic>> readBackupSnapshot({
    required Set<String> categories,
    required bool includeInsights,
  }) => getBackupSnapshot(
    categories: categories,
    includeInsights: includeInsights,
  );

  @override
  Future<Map<String, dynamic>> applyBackupSnapshot({
    required Map<String, dynamic> snapshot,
    required Set<String> activityPackages,
    required Set<String> categories,
    required bool activityReplace,
    required Set<String> insightsPackages,
    required bool insightsReplace,
  }) => restoreBackupSnapshot(
    snapshot: snapshot,
    activityPackages: activityPackages,
    categories: categories,
    activityReplace: activityReplace,
    insightsPackages: insightsPackages,
    insightsReplace: insightsReplace,
  );

  static Future<Insights> fetchInsights() async {
    final raw = await _channel.invokeMethod<String>('getInsights');
    if (raw == null) throw StateError('Insights data is unavailable.');
    return Insights.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
  }

  static Future<Map<String, dynamic>> getBackupSnapshot({
    required Set<String> categories,
    required bool includeInsights,
  }) async {
    final raw = await _channel.invokeMethod<String>('getBackupSnapshot', {
      'categories': categories.toList(),
      'includeInsights': includeInsights,
    });
    if (raw == null) throw StateError('Backup data is unavailable.');
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  static Future<Map<String, dynamic>> restoreBackupSnapshot({
    required Map<String, dynamic> snapshot,
    required Set<String> activityPackages,
    required Set<String> categories,
    required bool activityReplace,
    required Set<String> insightsPackages,
    required bool insightsReplace,
  }) async {
    final raw = await _channel.invokeMethod<String>('restoreBackupSnapshot', {
      'snapshot': jsonEncode(snapshot),
      'activityPackages': activityPackages.toList(),
      'categories': categories.toList(),
      'activityReplace': activityReplace,
      'insightsPackages': insightsPackages.toList(),
      'insightsReplace': insightsReplace,
    });
    if (raw == null) throw StateError('Backup restore returned no result.');
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  static Future<void> setInsightsEnabled(bool enabled) =>
      _channel.invokeMethod<void>('setInsightsEnabled', {'enabled': enabled});

  static Future<bool> getSensitiveContentProtectionEnabled() async {
    final enabled = await _channel.invokeMethod<bool>(
      'getSensitiveContentProtectionEnabled',
    );
    if (enabled == null) {
      throw StateError('Sensitive-content protection setting is unavailable.');
    }
    return enabled;
  }

  static Future<void> setSensitiveContentProtectionEnabled(bool enabled) =>
      _channel.invokeMethod<void>('setSensitiveContentProtectionEnabled', {
        'enabled': enabled,
      });

  static Future<void> clearInsights() =>
      _channel.invokeMethod<void>('clearInsights');

  static Future<void> resetAllData() =>
      _channel.invokeMethod<void>('resetAllData');

  static Future<void> deleteActivityForApps(
    List<String> packages, {
    String scope = 'all',
  }) => _channel.invokeMethod<void>('deleteActivityForApps', {
    'packages': packages,
    if (scope != 'all') 'scope': scope,
  });

  static Future<void> deleteAllActivityDetails({String scope = 'all'}) =>
      _channel.invokeMethod<void>(
        'deleteAllActivityDetails',
        scope == 'all' ? null : {'scope': scope},
      );

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async {
    try {
      final bool? granted = await _channel.invokeMethod<bool>(
        'isNotificationAccessGranted',
      );
      return granted ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> openNotificationAccessSettings() async {
    try {
      await _channel.invokeMethod<void>('openNotificationAccessSettings');
    } on PlatformException {
      // Failed to open settings
    }
  }

  @override
  Future<void> openAppDetailsSettings() async {
    try {
      await _channel.invokeMethod<void>('openAppDetailsSettings');
    } on PlatformException {
      // Failed to open app details
    }
  }

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async {
    try {
      final List<dynamic>? rawList = await _channel.invokeMethod<List<dynamic>>(
        'getInstalledApplications',
      );
      if (rawList == null) return [];

      return rawList.map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        return DiscoveredAppInfo(
          packageName: map['packageName'] as String,
          displayName: map['displayName'] as String,
          iconBytes: map['iconBytes'] as Uint8List?,
          isSystemApp: map['isSystemApp'] as bool? ?? false,
          androidCategory: map['category'] as int? ?? -1,
        );
      }).toList();
    } on PlatformException {
      return [];
    }
  }

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async {
    try {
      final rawList = await _channel.invokeMethod<List<dynamic>>(
        'getInstalledAppsLite',
      );
      if (rawList == null) return [];
      return rawList.map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        return DiscoveredAppInfo(
          packageName: map['packageName'] as String,
          displayName: map['displayName'] as String,
          isSystemApp: map['isSystemApp'] as bool? ?? false,
          androidCategory: map['category'] as int? ?? -1,
        );
      }).toList();
    } on PlatformException {
      return [];
    }
  }

  @override
  Future<Map<String, Uint8List>> getAppIcons(List<String> packageNames) async {
    if (packageNames.isEmpty) return {};
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getAppIcons',
        {'packageNames': packageNames},
      );
      if (raw == null) return {};
      return {
        for (final e in raw.entries)
          if (e.value is Uint8List) e.key as String: e.value as Uint8List,
      };
    } on PlatformException {
      return {};
    }
  }

  @override
  Future<Map<String, bool>> getInstalledStatus(
    List<String> packageNames,
  ) async {
    if (packageNames.isEmpty) return {};
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getInstalledStatus',
        {'packageNames': packageNames},
      );
      if (raw == null) return {};
      return {
        for (final e in raw.entries)
          if (e.value is bool) e.key as String: e.value as bool,
      };
    } on PlatformException {
      return {};
    }
  }

  @override
  Future<PackageChanges?> getChangedPackages(int sequenceNumber) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getChangedPackages',
        {'sequenceNumber': sequenceNumber},
      );
      if (raw == null) return null;
      return PackageChanges(
        sequenceNumber:
            (raw['sequenceNumber'] as num?)?.toInt() ?? sequenceNumber,
        packageNames: [
          for (final p in (raw['packageNames'] as List<dynamic>? ?? const []))
            p as String,
        ],
      );
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> syncSchedules({
    required List<ManagedApp> managedApps,
    required List<ScheduleRule> schedules,
    required List<TemporaryOverride> overrides,
    bool unmanagedAppsUntouched = true,
    bool vipEmergencyBypass = true,
    List<GlobalVip> globalVips = const [],
  }) async {
    final payload = jsonEncode({
      'managedApps': managedApps.map((a) => a.toJson()).toList(),
      'schedules': schedules.map((s) => s.toJson()).toList(),
      'overrides': overrides.map((o) => o.toJson()).toList(),
      'unmanagedAppsUntouched': unmanagedAppsUntouched,
      'vipEmergencyBypass': vipEmergencyBypass,
      'globalVips': globalVips.map((vip) => vip.toJson()).toList(),
    });

    await _channel.invokeMethod<void>('syncSchedules', {'payload': payload});
  }

  @override
  Future<GlobalOverrideState> readGlobalOverrides() async {
    final raw = await _channel.invokeMethod<String>('getGlobalOverrides');
    if (raw == null) throw StateError('Quick Mute state was not returned');
    return GlobalOverrideState.fromJson(jsonDecode(raw) as Map);
  }

  @override
  Future<GlobalOverrideState> changeGlobalOverride({
    required String action,
    Duration? duration,
    TemporaryOverride? replacement,
  }) async {
    final raw = await _channel.invokeMethod<String>('changeGlobalOverride', {
      'action': action,
      if (duration != null) 'durationMs': duration.inMilliseconds,
      if (replacement != null) 'replacement': jsonEncode(replacement.toJson()),
    });
    if (raw == null) throw StateError('Quick Mute state was not returned');
    return GlobalOverrideState.fromJson(jsonDecode(raw) as Map);
  }

  @override
  void addGlobalOverridesListener(void Function() listener) {
    _globalOverridesListeners.add(listener);
    _ensureMethodCallHandler();
  }

  @override
  void removeGlobalOverridesListener(void Function() listener) {
    _globalOverridesListeners.remove(listener);
  }

  @override
  Future<String?> exportBackupFile({
    required String fileName,
    required String content,
  }) async {
    try {
      final String? path = await _channel.invokeMethod<String>(
        'exportBackupFile',
        {'fileName': fileName, 'content': content},
      );
      return path;
    } on Exception {
      return null;
    }
  }

  @override
  Future<String?> pickBackupFile() =>
      _channel.invokeMethod<String>('pickBackupFile');

  static final Set<VoidCallback> _activityUpdatedListeners = {};
  static final Set<VoidCallback> _dualAppsChangedListeners = {};
  static final Set<VoidCallback> _globalOverridesListeners = {};
  static final Set<VoidCallback> _openDigestListeners = {};
  static final Set<VoidCallback> _openWidgetListeners = {};
  static final Set<VoidCallback> _openInsightsListeners = {};
  static bool _isMethodCallHandlerRegistered = false;

  static void _ensureMethodCallHandler() {
    if (_isMethodCallHandlerRegistered) return;
    _isMethodCallHandlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      final listeners = switch (call.method) {
        'onActivityUpdated' => _activityUpdatedListeners,
        'onDualAppsChanged' => _dualAppsChangedListeners,
        'onGlobalOverridesUpdated' => _globalOverridesListeners,
        'openDigest' => _openDigestListeners,
        'openWidget' => _openWidgetListeners,
        'openInsights' => _openInsightsListeners,
        _ => const <VoidCallback>{},
      };
      for (final l in List.of(listeners)) {
        l();
      }
    });
  }

  /// Registers a listener that is invoked whenever the native Android layer
  /// records or clears an activity log event in real time.
  static void addActivityUpdatedListener(VoidCallback listener) {
    _activityUpdatedListeners.add(listener);
    _ensureMethodCallHandler();
  }

  static void removeActivityUpdatedListener(VoidCallback listener) {
    _activityUpdatedListeners.remove(listener);
  }

  static void addDualAppsChangedListener(VoidCallback listener) {
    _dualAppsChangedListeners.add(listener);
    _ensureMethodCallHandler();
  }

  static void removeDualAppsChangedListener(VoidCallback listener) {
    _dualAppsChangedListeners.remove(listener);
  }

  static void addOpenWidgetListener(VoidCallback listener) {
    _openWidgetListeners.add(listener);
    _ensureMethodCallHandler();
  }

  static void removeOpenWidgetListener(VoidCallback listener) {
    _openWidgetListeners.remove(listener);
  }

  static Future<String?> consumePendingWidgetDestination() async {
    try {
      return await _channel.invokeMethod<String>(
        'consumePendingWidgetDestination',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('Could not open widget destination: $error');
      return null;
    }
  }

  /// Registers a listener invoked when the catch-up notification is tapped
  /// while the app is already running.
  static void addOpenDigestListener(VoidCallback listener) {
    _openDigestListeners.add(listener);
    _ensureMethodCallHandler();
  }

  static void removeOpenDigestListener(VoidCallback listener) {
    _openDigestListeners.remove(listener);
  }

  /// Returns true once if the app was opened from the catch-up notification.
  static Future<bool> consumePendingDigestOpen() async {
    try {
      return await _channel.invokeMethod<bool>('consumePendingDigestOpen') ??
          false;
    } on Exception {
      return false;
    }
  }

  /// Registers a listener invoked when the weekly Insights notification is
  /// tapped while the app is already running.
  static void addOpenInsightsListener(VoidCallback listener) {
    _openInsightsListeners.add(listener);
    _ensureMethodCallHandler();
  }

  static void removeOpenInsightsListener(VoidCallback listener) {
    _openInsightsListeners.remove(listener);
  }

  /// Returns true once if the app was opened from the weekly Insights
  /// notification.
  static Future<bool> consumePendingInsightsOpen() async {
    try {
      return await _channel.invokeMethod<bool>('consumePendingInsightsOpen') ??
          false;
    } on Exception {
      return false;
    }
  }

  /// Reads installed package metadata, including Flutter build overrides.
  static Future<({String version, String buildNumber})>
  fetchAppVersion() async {
    final raw = await _channel.invokeMapMethod<String, dynamic>(
      'getAppVersion',
    );
    final version = raw?['version'];
    final buildNumber = raw?['buildNumber'];
    if (version is! String ||
        version.trim().isEmpty ||
        buildNumber is! String ||
        buildNumber.trim().isEmpty) {
      throw const FormatException('Installed app version is unavailable.');
    }
    return (version: version, buildNumber: buildNumber);
  }

  /// Catch-up digest notification settings, or null when unavailable.
  static Future<DigestNotificationSettings?> fetchDigestSettings() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getDigestSettings',
      );
      if (raw == null) return null;
      return DigestNotificationSettings(
        enabled: raw['enabled'] as bool? ?? true,
        permissionGranted: raw['permissionGranted'] as bool? ?? false,
        morningMinutes:
            (raw['morningMinutes'] as num?)?.toInt() ??
            DigestNotificationSettings.defaultMorningMinutes,
        eveningMinutes:
            (raw['eveningMinutes'] as num?)?.toInt() ??
            DigestNotificationSettings.defaultEveningMinutes,
        weeklyInsightsEnabled: raw['weeklyInsightsEnabled'] as bool? ?? true,
      );
    } on Exception {
      return null;
    }
  }

  static Future<void> saveDigestSettings({
    bool? enabled,
    int? morningMinutes,
    int? eveningMinutes,
    bool? weeklyInsightsEnabled,
  }) async {
    try {
      await _channel.invokeMethod<void>('saveDigestSettings', {
        if (enabled != null) 'enabled': enabled,
        if (morningMinutes != null) 'morningMinutes': morningMinutes,
        if (eveningMinutes != null) 'eveningMinutes': eveningMinutes,
        if (weeklyInsightsEnabled != null)
          'weeklyInsightsEnabled': weeklyInsightsEnabled,
      });
    } on Exception {
      // Keep the previous native value.
    }
  }

  static Future<void> setDigestEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setDigestEnabled', {
        'enabled': enabled,
      });
    } on Exception {
      // Keep the previous native value.
    }
  }

  static Future<void> setDigestTimes({
    required int morningMinutes,
    required int eveningMinutes,
  }) async {
    try {
      await _channel.invokeMethod<void>('setDigestTimes', {
        'morningMinutes': morningMinutes,
        'eveningMinutes': eveningMinutes,
      });
    } on Exception {
      // Keep the previous native value.
    }
  }

  static Future<void> setWeeklyInsightsEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setWeeklyInsightsEnabled', {
        'enabled': enabled,
      });
    } on Exception {
      // Keep the previous native value.
    }
  }

  /// Asks for notification permission, or opens the app's notification
  /// settings when Android will no longer show the prompt. Returns whether
  /// Notiflow can post notifications now.
  static Future<bool> requestNotificationPermission() async {
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } on Exception {
      return false;
    }
  }

  /// Tells Android which launch screen to show next time: 'light', 'dark'
  /// or 'system' (follow the phone).
  static Future<void> setAppThemeMode(String mode) async {
    try {
      await _channel.invokeMethod<void>('setAppThemeMode', {'mode': mode});
    } on Exception {
      // Not available on this platform.
    }
  }

  /// Asks for notification permission once per install or update.
  static Future<void> requestNotificationPermissionOnStartup() async {
    try {
      await _channel.invokeMethod<bool>(
        'requestNotificationPermissionOnStartup',
      );
    } on Exception {
      // Not available on this platform.
    }
  }

  /// Launches an installed application by its [packageName] and profile [userId].
  static Future<bool> openApp(String packageName, {int userId = 0}) async {
    try {
      final bool? launched = await _channel.invokeMethod<bool>('openApp', {
        'packageName': packageName,
        'userId': userId,
      });
      return launched ?? false;
    } on Exception {
      return false;
    }
  }

  /// Opens the exact notification destination via its cached PendingIntent when
  /// available, falling back to a profile-scoped launch for [packageName] and
  /// [userId]. Never falls back to profile 0 when [userId] is non-zero.
  static Future<bool> openNotification({
    String? notificationKey,
    required String packageName,
    int userId = 0,
  }) async {
    try {
      final bool? launched = await _channel.invokeMethod<bool>(
        'openNotification',
        {
          if (notificationKey != null && notificationKey.isNotEmpty)
            'notificationKey': notificationKey,
          'packageName': packageName,
          'userId': userId,
        },
      );
      return launched ?? false;
    } on Exception {
      return false;
    }
  }

  /// Fetches detected cloned / dual-profile apps from the native Android layer.
  static Future<List<DetectedDualApp>> getDetectedDualApps({
    bool includeDismissed = false,
  }) async {
    try {
      final String? raw = await _channel.invokeMethod<String>(
        'getDetectedDualApps',
        {'includeDismissed': includeDismissed},
      );
      if (raw == null || raw.isEmpty) {
        throw StateError('Detected dual apps were not returned.');
      }
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map(
            (e) =>
                DetectedDualApp.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    } on MissingPluginException {
      return [];
    }
  }

  static Future<bool> claimDualAppPrompt(DetectedDualApp app) async =>
      await _channel.invokeMethod<bool>('claimDualAppPrompt', {
        'appKey': app.appKey,
        'resetGeneration': app.resetGeneration,
      }) ??
      false;

  static Future<void> releaseDualAppPrompt(DetectedDualApp app) async {
    await _channel.invokeMethod<bool>('releaseDualAppPrompt', {
      'appKey': app.appKey,
      'resetGeneration': app.resetGeneration,
    });
  }

  /// Fetches aggregate Dashboard counts without transferring full Activity or Digest payloads.
  static Future<DashboardMetrics?> fetchDashboardMetrics({
    bool throwOnError = false,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getDashboardMetrics',
      );
      if (raw == null) return null;
      final silenced = (raw['silencedCount'] as num?)?.toInt();
      final allowed = (raw['allowedCount'] as num?)?.toInt();
      final unreadDigest = (raw['unreviewedDigestCount'] as num?)?.toInt();
      if (silenced == null || allowed == null || unreadDigest == null) {
        return null;
      }
      return DashboardMetrics(
        silencedCount: silenced,
        allowedCount: allowed,
        unreviewedDigestCount: unreadDigest,
      );
    } on MissingPluginException {
      return null;
    } on Exception catch (error) {
      if (throwOnError) rethrow;
      debugPrint('Could not load Dashboard metrics: $error');
      return null;
    }
  }

  /// Fetches the triage activity log JSON from the native Android store.
  static Future<List<Map<String, dynamic>>> fetchNativeActivityLog({
    bool throwOnError = false,
  }) async {
    try {
      final String? raw = await _channel.invokeMethod<String>('getActivityLog');
      if (raw == null || raw.isEmpty) return [];
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } on Exception catch (error) {
      if (throwOnError) rethrow;
      debugPrint('Could not load activity log: $error');
      return [];
    }
  }

  /// Fetches active and ended Catch-Up Digest windows from the native store.
  static Future<List<DigestWindow>> fetchDigest({
    bool throwOnError = false,
  }) async {
    try {
      final String? raw = await _channel.invokeMethod<String>('getDigest');
      if (raw == null || raw.isEmpty) return [];
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map(
            (e) => DigestWindow.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    } on Exception catch (error) {
      if (throwOnError) rethrow;
      debugPrint('Could not load Digest: $error');
      return [];
    }
  }

  /// Marks only the displayed versions of the events as reviewed.
  static Future<void> markDigestReviewed(DigestWindow window) async {
    final events = window.events
        .map(
          (event) => {
            'id': int.parse(event['id'].toString()),
            'revision': (event['digestRevision'] as num).toInt(),
          },
        )
        .toList();
    await _channel.invokeMethod<void>('markDigestReviewed', {
      'windowId': window.id,
      'events': events,
    });
  }

  /// Deletes only unchanged versions of the selected Activity records.
  static Future<ActivityDeletionResult> deleteActivityEventVersions(
    List<Map<String, dynamic>> events,
  ) async {
    if (events.isEmpty) return const ActivityDeletionResult([], []);
    Map<String, int> version(Object? idValue, Object? revision) {
      final id = int.tryParse(idValue.toString());
      if (id == null || id <= 0 || revision is! int || revision <= 0) {
        throw const FormatException('Invalid Activity event version');
      }
      return {'id': id, 'revision': revision};
    }

    final versions = events.map((event) {
      final summaries = event['hiddenSummaryVersions'];
      if (summaries is! List) {
        throw const FormatException('Missing hidden summary snapshot');
      }
      final hiddenSummaries = summaries.map((summary) {
        if (summary is! Map) {
          throw const FormatException('Invalid hidden summary snapshot');
        }
        return version(summary['id'], summary['revision']);
      }).toList();
      return {
        ...version(event['id'], event['activityRevision']),
        'hiddenSummaries': hiddenSummaries,
      };
    }).toList();
    final result = await _channel.invokeMethod<Object?>(
      'deleteActivityEventVersions',
      {'events': versions},
    );
    if (result is! Map ||
        result['deletedIds'] is! List ||
        result['staleIds'] is! List ||
        !(result['deletedIds'] as List).every((id) => id is String) ||
        !(result['staleIds'] as List).every((id) => id is String)) {
      throw const FormatException('Invalid Activity deletion result');
    }
    final deleted = List<String>.from(result['deletedIds'] as List);
    final stale = List<String>.from(result['staleIds'] as List);
    final expected = versions.map((item) => item['id'].toString()).toSet();
    final received = [...deleted, ...stale];
    if (received.length != expected.length ||
        received.toSet().length != received.length ||
        !received.every(expected.contains)) {
      throw const FormatException('Invalid Activity deletion result');
    }
    return ActivityDeletionResult(deleted, stale);
  }

  /// Deletes single activity log entries (and their digest copies).
  static Future<void> deleteActivityEvents(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('deleteActivityEvents', {'ids': ids});
    } on Exception {
      // No-op when running in tests or non-Android platform
    }
  }

  /// Deletes only notifications captured in History-only mode for one profile.
  static Future<void> deleteHistoryForApp(
    String packageName, {
    int userId = 0,
  }) async {
    await _channel.invokeMethod<void>('deleteHistoryForApp', {
      'packageName': packageName,
      'userId': userId,
    });
  }

  /// Deletes everything the given digest windows silenced.
  static Future<void> deleteDigestWindows(List<int> windowIds) async {
    if (windowIds.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('deleteDigestWindows', {
        'ids': windowIds,
      });
    } on Exception {
      // No-op when running in tests or non-Android platform
    }
  }

  /// Clears the native Android triage activity log.
  static Future<void> clearNativeActivityLog() async {
    try {
      await _channel.invokeMethod<void>('clearActivityLog');
    } on Exception {
      // No-op when running in tests or non-Android platform
    }
  }
}

class DashboardMetrics {
  const DashboardMetrics({
    required this.silencedCount,
    required this.allowedCount,
    required this.unreviewedDigestCount,
  });

  final int silencedCount;
  final int allowedCount;
  final int unreviewedDigestCount;
}

class ActivityDeletionResult {
  const ActivityDeletionResult(this.deletedIds, this.staleIds);

  final List<String> deletedIds;
  final List<String> staleIds;
}

class DigestNotificationSettings {
  static const defaultMorningMinutes = 420;
  static const defaultEveningMinutes = 1140;

  const DigestNotificationSettings({
    required this.enabled,
    required this.permissionGranted,
    this.morningMinutes = defaultMorningMinutes,
    this.eveningMinutes = defaultEveningMinutes,
    this.weeklyInsightsEnabled = true,
  });

  final bool enabled;
  final bool permissionGranted;
  final int morningMinutes;
  final int eveningMinutes;
  final bool weeklyInsightsEnabled;

  DigestNotificationSettings copyWith({
    bool? enabled,
    bool? permissionGranted,
    int? morningMinutes,
    int? eveningMinutes,
    bool? weeklyInsightsEnabled,
  }) {
    return DigestNotificationSettings(
      enabled: enabled ?? this.enabled,
      permissionGranted: permissionGranted ?? this.permissionGranted,
      morningMinutes: morningMinutes ?? this.morningMinutes,
      eveningMinutes: eveningMinutes ?? this.eveningMinutes,
      weeklyInsightsEnabled:
          weeklyInsightsEnabled ?? this.weeklyInsightsEnabled,
    );
  }
}
