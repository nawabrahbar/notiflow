import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/backup_codec.dart';
import 'package:notification_handler/data/services/backup_inspection.dart';
import 'package:notification_handler/domain/engine/app_category.dart';
import 'package:notification_handler/domain/engine/overnight_schedule.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _RecoverabilityPlatform extends Fake
    implements NotificationPlatformInterface {
  int syncCallCount = 0;
  bool failOptionalRestore = false;

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async => const [
    DiscoveredAppInfo(packageName: 'com.example.chat', displayName: 'Chat'),
  ];

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() =>
      getInstalledApplications();

  @override
  Future<Map<String, Uint8List>> getAppIcons(List<String> packageNames) async =>
      {};

  @override
  Future<Map<String, bool>> getInstalledStatus(
    List<String> packageNames,
  ) async => {for (final p in packageNames) p: true};

  @override
  Future<PackageChanges?> getChangedPackages(int sequenceNumber) async => null;

  @override
  Future<void> syncSchedules({
    required List<ManagedApp> managedApps,
    required List<ScheduleRule> schedules,
    required List<TemporaryOverride> overrides,
    bool unmanagedAppsUntouched = true,
    bool vipEmergencyBypass = true,
  }) async {
    syncCallCount++;
  }

  @override
  Future<Map<String, dynamic>> applyBackupSnapshot({
    required Map<String, dynamic> snapshot,
    required Set<String> activityPackages,
    required Set<String> categories,
    required bool activityReplace,
    required Set<String> insightsPackages,
    required bool insightsReplace,
  }) async {
    if (failOptionalRestore) {
      throw StateError('Simulated optional native restore failure');
    }
    return {'events': 1, 'buckets': 0};
  }
}

class _FailingPrefsStore extends SharedPreferencesStorePlatform {
  _FailingPrefsStore(this.delegate);

  final SharedPreferencesStorePlatform delegate;
  final Set<String> failSetKeys = {};
  final Set<String> failRemoveKeys = {};

  @override
  Future<bool> clear() => delegate.clear();

  @override
  Future<Map<String, Object>> getAll() => delegate.getAll();

  @override
  Future<bool> remove(String key) async {
    if (failRemoveKeys.any((k) => key.endsWith(k))) return false;
    return delegate.remove(key);
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failSetKeys.any((k) => key.endsWith(k))) return false;
    return delegate.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecoverabilityPlatform platform;
  late ScheduleRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    platform = _RecoverabilityPlatform();
    repository = ScheduleRepository(
      platformService: platform,
      system24HourFormatProvider: () => false,
    );
    await repository.initialize();
  });

  tearDown(() {
    repository.dispose();
  });

  test(
    'AUD-DATA-005: Failing optional native restore does not trigger premature syncSchedules',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final backupRaw = BackupCodec.encode({
        'version': 2,
        'managedApps': [
          ManagedApp(
            id: 'a0',
            packageName: 'com.example.chat',
            displayName: 'Chat',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ).toJson(),
        ],
        'schedules': <Map<String, dynamic>>[],
        'ruleTemplates': <Map<String, dynamic>>[],
        'activity': {
          'categories': ['allowed'],
          'ranges': [
            {
              'packageName': 'com.example.chat',
              'userId': 0,
              'category': 'allowed',
              'startMs': now - 5000,
              'endMs': now - 1000,
            },
          ],
          'events': [
            {
              'id': 'ev1',
              'packageName': 'com.example.chat',
              'userId': 0,
              'appName': 'Chat',
              'timestampMs': now - 2000,
              'action': 'allowed',
              'historyOnly': false,
            },
          ],
          'windows': <Map<String, dynamic>>[],
        },
      });

      platform.syncCallCount = 0;
      platform.failOptionalRestore = true;

      await expectLater(
        repository.importSelectiveBackup(
          backupRaw,
          const BackupImportSelection(
            rulePackages: {'com.example.chat'},
            activityPackages: {'com.example.chat'},
            activityCategories: {'allowed'},
            activityMode: BackupDataMode.merge,
          ),
        ),
        throwsStateError,
      );

      // Zero premature native activations happened before optional DB write failed.
      expect(platform.syncCallCount, 0);
      expect(repository.managedApps, isEmpty);
    },
  );

  test(
    'AUD-DATA-006: Overnight edits export immediately and unrelated imports preserve Overnight and implicit clock format',
    () async {
      await repository.setOvernightTimes(23 * 60 + 30, 7 * 60 + 15);
      final exported = jsonDecode(repository.exportRulesJson()) as Map;
      expect(exported['overnightStartMinutes'], 23 * 60 + 30);
      expect(exported['overnightEndMinutes'], 7 * 60 + 15);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('pref_use_24_hour_format'), isFalse);

      final rulesOnlyBackup = BackupCodec.encode({
        'version': 2,
        'managedApps': [
          ManagedApp(
            id: 'a0',
            packageName: 'com.example.chat',
            displayName: 'Chat',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ).toJson(),
        ],
        'schedules': <Map<String, dynamic>>[],
        'ruleTemplates': <Map<String, dynamic>>[],
        'settings': {
          'unmanagedAppsUntouched': false,
          'vipEmergencyBypass': false,
          'defaultScheduleMode': 'block',
          'use24HourFormat': true,
          'overnightStartMinutes': 21 * 60,
          'overnightEndMinutes': 6 * 60,
        },
      });

      await repository.importSelectiveBackup(
        rulesOnlyBackup,
        const BackupImportSelection(
          rulePackages: {'com.example.chat'},
          importSettings: false,
        ),
      );

      expect(repository.overnightStartMinutes, 23 * 60 + 30);
      expect(repository.overnightEndMinutes, 7 * 60 + 15);
      expect(prefs.getInt(prefOvernightStartMinutesKey), 23 * 60 + 30);
      expect(prefs.getInt(prefOvernightEndMinutesKey), 7 * 60 + 15);
      // Absent clock-format key must stay absent when Settings were not imported.
      expect(prefs.containsKey('pref_use_24_hour_format'), isFalse);
    },
  );

  test(
    'AUD-DATA-008 & AUD-DATA-009: Failed SharedPreferences writes roll back cleanly without syncing',
    () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final failingStore = _FailingPrefsStore(originalStore);
      SharedPreferencesStorePlatform.instance = failingStore;
      addTearDown(() {
        SharedPreferencesStorePlatform.instance = originalStore;
      });

      final created = await repository.createAppCategory(
        label: 'Focus',
        iconId: appCategoryIcons.keys.first,
      );
      await repository.moveAppsToCategory({'com.example.chat'}, created.id);

      // Fail second preference write during deleteAppCategory -> first write rolls back.
      failingStore.failSetKeys.add('pref_app_categories');
      await expectLater(
        repository.deleteAppCategory(created.id),
        throwsStateError,
      );
      failingStore.failSetKeys.clear();

      expect(
        repository.editableAppCategories.any((c) => c.id == created.id),
        isTrue,
      );
      final prefs = await SharedPreferences.getInstance();
      final persistedCategories = prefs.getString('pref_managed_app_categories');
      expect(persistedCategories, isNotNull);
      expect(persistedCategories, contains(created.id));

      // AUD-DATA-009: Failing pref_schedule_rules write fails before syncSchedules.
      platform.syncCallCount = 0;
      failingStore.failSetKeys.add('pref_schedule_rules');
      await expectLater(
        repository.addApp(
          ManagedApp(
            id: 'app_fail',
            packageName: 'com.example.chat',
            displayName: 'Chat',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ),
        throwsStateError,
      );
      failingStore.failSetKeys.clear();
      expect(platform.syncCallCount, 0);
      expect(prefs.getString('pref_managed_apps') ?? '', isNot(contains('app_fail')));
    },
  );
}
