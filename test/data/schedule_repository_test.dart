import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/backup_codec.dart';
import 'package:notification_handler/data/services/backup_inspection.dart';
import 'package:notification_handler/domain/models/bulk_apply.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/rule_template.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/quick_mute_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockPlatformService implements NotificationPlatformInterface {
  bool syncCalled = false;
  bool failBackupRestore = false;
  bool failSync = false;
  List<ManagedApp> lastSyncedApps = [];
  List<ScheduleRule> lastSyncedRules = [];

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<void> openNotificationAccessSettings() async {}

  @override
  Future<void> openAppDetailsSettings() async {}

  List<DiscoveredAppInfo> installedApps = [];
  Completer<List<DiscoveredAppInfo>>? installedAppsGate;
  Completer<void>? installedAppsRequested;

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async {
    installedAppsRequested?.complete();
    return await installedAppsGate?.future ?? installedApps;
  }

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async => [];

  @override
  Future<Map<String, Uint8List>> getAppIcons(List<String> packageNames) async =>
      {};

  @override
  Future<Map<String, bool>> getInstalledStatus(
    List<String> packageNames,
  ) async => {};

  @override
  Future<PackageChanges?> getChangedPackages(int sequenceNumber) async => null;

  bool lastUnmanagedAppsUntouched = true;
  bool lastVipEmergencyBypass = true;

  @override
  Future<void> syncSchedules({
    required List<ManagedApp> managedApps,
    required List<ScheduleRule> schedules,
    required List<TemporaryOverride> overrides,
    bool unmanagedAppsUntouched = true,
    bool vipEmergencyBypass = true,
  }) async {
    if (failSync) throw StateError('native sync failed');
    syncCalled = true;
    lastSyncedApps = managedApps;
    lastSyncedRules = schedules;
    lastUnmanagedAppsUntouched = unmanagedAppsUntouched;
    lastVipEmergencyBypass = vipEmergencyBypass;
  }

  String? lastExportedFileName;
  String? lastExportedContent;
  String? mockPickedFileContent;

  @override
  Future<String?> exportBackupFile({
    required String fileName,
    required String content,
  }) async {
    lastExportedFileName = fileName;
    lastExportedContent = content;
    return fileName;
  }

  @override
  Future<String?> pickBackupFile() async => mockPickedFileContent;

  @override
  Future<Map<String, dynamic>> readBackupSnapshot({
    required Set<String> categories,
    required bool includeInsights,
  }) async => {
    if (categories.isNotEmpty)
      'activity': {
        'categories': categories.toList(),
        'ranges': [],
        'events': [],
        'windows': [],
      },
    if (includeInsights) 'insights': {'buckets': [], 'coverage': []},
  };

  @override
  Future<Map<String, dynamic>> applyBackupSnapshot({
    required Map<String, dynamic> snapshot,
    required Set<String> activityPackages,
    required Set<String> categories,
    required bool activityReplace,
    required Set<String> insightsPackages,
    required bool insightsReplace,
  }) async {
    if (failBackupRestore) throw StateError('restore failed');
    return {'events': 0, 'buckets': 0};
  }
}

class NativeMutePlatform extends MockPlatformService
    implements QuickMutePlatform {
  bool initialized = true;
  bool failMutation = false;
  Object? mutationError;
  List<TemporaryOverride> canonicalGlobals = [];
  List<TemporaryOverride> lastPerAppOverrides = [];
  final listeners = <void Function()>{};
  Completer<GlobalOverrideState>? nextRead;

  GlobalOverrideState get snapshot => GlobalOverrideState(
    initialized: initialized,
    overrides: List.of(canonicalGlobals),
  );

  @override
  Future<GlobalOverrideState> readGlobalOverrides() async {
    final pending = nextRead;
    nextRead = null;
    return pending != null ? await pending.future : snapshot;
  }

  void externalChange(TemporaryOverride? value, {bool notify = true}) {
    initialized = true;
    canonicalGlobals = [?value];
    if (notify) {
      for (final listener in List.of(listeners)) {
        listener();
      }
    }
  }

  @override
  Future<GlobalOverrideState> changeGlobalOverride({
    required String action,
    Duration? duration,
    TemporaryOverride? replacement,
  }) async {
    if (mutationError case final error?) throw error;
    if (failMutation) throw StateError('native commit failed');
    final now = DateTime.now();
    final byKey = {for (final item in canonicalGlobals) item.appId: item};
    final candidate =
        byKey['global_mute'] ?? byKey['global_allow'] ?? byKey['global'];
    final active =
        candidate != null &&
            candidate.mode == OverrideMode.block &&
            candidate.isActive
        ? candidate
        : null;
    switch (action) {
      case 'end':
        externalChange(null);
      case 'replace':
        externalChange(replacement);
      case 'start':
      case 'extend':
        final current = action == 'extend' ? active : null;
        externalChange(
          TemporaryOverride(
            id: current?.id ?? 'native_${now.microsecondsSinceEpoch}',
            appId: 'global_mute',
            mode: OverrideMode.block,
            startDateTime: current?.startDateTime ?? now,
            endDateTime: (current?.endDateTime ?? now).add(duration!),
            createdAt: current?.createdAt ?? now,
          ),
        );
      default:
        throw StateError('unexpected action');
    }
    return snapshot;
  }

  @override
  Future<void> syncSchedules({
    required List<ManagedApp> managedApps,
    required List<ScheduleRule> schedules,
    required List<TemporaryOverride> overrides,
    bool unmanagedAppsUntouched = true,
    bool vipEmergencyBypass = true,
  }) async {
    const keys = {'global', 'global_mute', 'global_allow'};
    lastPerAppOverrides = overrides
        .where((o) => !keys.contains(o.appId))
        .toList();
    if (!initialized) {
      canonicalGlobals = overrides
          .where((o) => keys.contains(o.appId))
          .toList();
      initialized = true;
    }
    await super.syncSchedules(
      managedApps: managedApps,
      schedules: schedules,
      overrides: overrides,
      unmanagedAppsUntouched: unmanagedAppsUntouched,
      vipEmergencyBypass: vipEmergencyBypass,
    );
  }

  @override
  void addGlobalOverridesListener(void Function() listener) =>
      listeners.add(listener);
  @override
  void removeGlobalOverridesListener(void Function() listener) =>
      listeners.remove(listener);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockPlatformService mockPlatform;
  late ScheduleRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    mockPlatform = MockPlatformService();
    repository = ScheduleRepository(platformService: mockPlatform);
    await repository.initialize();
  });

  test('app category moves persist and Reset All restores automatic categories', () async {
    const app = DiscoveredAppInfo(
      packageName: 'com.example.chat',
      displayName: 'Chat',
    );
    expect(repository.categoryForApp(app), 'messaging');
    await repository.moveAppsToCategory({app.packageName}, 'travel');
    expect(repository.categoryForApp(app), 'travel');
    final restarted = ScheduleRepository(platformService: mockPlatform);
    addTearDown(restarted.dispose);
    await restarted.initialize();
    expect(restarted.categoryForApp(app), 'travel');
    await restarted.moveAppsToCategory({app.packageName}, 'finance');
    expect(restarted.categoryForApp(app), 'finance');
    await restarted.resetAllData();
    expect(restarted.categoryForApp(app), 'messaging');
    final afterReset = ScheduleRepository(platformService: mockPlatform);
    addTearDown(afterReset.dispose);
    await afterReset.initialize();
    expect(afterReset.categoryForApp(app), 'messaging');
    await expectLater(
      afterReset.moveAppsToCategory({app.packageName}, 'all'),
      throwsArgumentError,
    );
  });

  test('removes obsolete phone-sound flags from saved rules', () async {
    final now = DateTime.now();
    final legacyRule = ScheduleRule(
      id: 'legacy-rule',
      appId: 'legacy-app',
      name: 'Legacy rule',
      mode: ScheduleMode.blockDuring,
      startTime: const TimeOfDayValue(hour: 9, minute: 0),
      endTime: const TimeOfDayValue(hour: 17, minute: 0),
      daysOfWeek: const {1},
      createdAt: now,
      updatedAt: now,
    ).toJson()..['silencePhone'] = true;
    final legacyTemplate = RuleTemplate.defaultWorkFocus.toJson()
      ..['silencePhone'] = true;
    SharedPreferences.setMockInitialValues({
      'pref_managed_apps': jsonEncode([
        ManagedApp(
          id: 'legacy-app',
          packageName: 'com.legacy',
          displayName: 'Legacy',
          createdAt: now,
          updatedAt: now,
        ).toJson(),
      ]),
      'pref_schedule_rules': jsonEncode([legacyRule]),
      'pref_rule_templates': jsonEncode([legacyTemplate]),
    });

    final migrated = ScheduleRepository(platformService: mockPlatform);
    addTearDown(migrated.dispose);
    await migrated.initialize();
    final prefs = await SharedPreferences.getInstance();
    final savedRule =
        (jsonDecode(prefs.getString('pref_schedule_rules')!) as List).single
            as Map;
    final savedTemplate =
        (jsonDecode(prefs.getString('pref_rule_templates')!) as List).single
            as Map;

    expect(savedRule.containsKey('silencePhone'), isFalse);
    expect(savedTemplate.containsKey('silencePhone'), isFalse);
    expect(migrated.schedules.single.id, 'legacy-rule');
    expect(
      migrated.ruleTemplates.single.name,
      RuleTemplate.defaultWorkFocus.name,
    );
  });

  group('Native Quick Mute authority', () {
    TemporaryOverride mute({
      String key = 'global_mute',
      String id = 'mute',
      DateTime? end,
    }) {
      final now = DateTime.now();
      return TemporaryOverride(
        id: id,
        appId: key,
        mode: OverrideMode.block,
        startDateTime: now.subtract(const Duration(minutes: 1)),
        endDateTime: end ?? now.add(const Duration(minutes: 30)),
        createdAt: now,
      );
    }

    Future<ScheduleRepository> open(NativeMutePlatform platform) async {
      final result = ScheduleRepository(platformService: platform);
      addTearDown(result.dispose);
      await result.initialize();
      return result;
    }

    test('canonical empty state defeats a stale Flutter mute at startup and restart', () async {
      SharedPreferences.setMockInitialValues({
        'pref_temporary_overrides': jsonEncode([mute(id: 'stale').toJson()]),
      });
      final platform = NativeMutePlatform();
      final first = await open(platform);
      expect(first.activeGlobalMute, isNull);
      await first.setVipEmergencyBypass(false);
      final restarted = await open(platform);
      expect(restarted.activeGlobalMute, isNull);
      expect(platform.canonicalGlobals, isEmpty);
    });

    test(
      'native-less legacy installation seeds once then widget changes win',
      () async {
        SharedPreferences.setMockInitialValues({
          'pref_temporary_overrides': jsonEncode([mute(id: 'legacy').toJson()]),
        });
        final platform = NativeMutePlatform()..initialized = false;
        final repo = await open(platform);
        expect(repo.activeGlobalMute?.id, 'legacy');
        platform.externalChange(mute(id: 'widget'));
        await Future<void>.delayed(Duration.zero);
        expect(repo.activeGlobalMute?.id, 'widget');
        await repo.setUse24HourFormat(true);
        await repo.setVipEmergencyBypass(false);
        expect(platform.canonicalGlobals.single.id, 'widget');
      },
    );

    test(
      'a hydration started before a newer Dashboard action cannot overwrite it',
      () async {
        final platform = NativeMutePlatform()
          ..externalChange(mute(id: 'old'), notify: false);
        final repo = await open(platform);
        final stale = platform.snapshot;
        final gate = Completer<GlobalOverrideState>();
        platform.nextRead = gate;
        final hydration = repo.refreshGlobalOverrides();
        await repo.setTemporaryMute(
          appId: 'global_mute',
          duration: const Duration(minutes: 15),
        );
        final current = repo.activeGlobalMute!.id;
        expect(current, isNot('old'));
        gate.complete(stale);
        await hydration;
        expect(repo.activeGlobalMute!.id, current);
        expect(platform.canonicalGlobals.single.id, current);
      },
    );

    test('extend uses native legacy end even when local display is stale; end preserves per-app overrides', () async {
      final platform = NativeMutePlatform();
      final repo = await open(platform);
      final appOverride = mute(key: 'chat_app', id: 'per-app');
      await repo.setOverride(appOverride);
      final latestEnd = DateTime.now().add(const Duration(minutes: 45));
      platform.externalChange(
        mute(key: 'global', id: 'widget-legacy', end: latestEnd),
        notify: false,
      );
      await repo.extendTemporaryMute(
        appId: 'global_mute',
        extra: const Duration(minutes: 15),
      );
      expect(
        repo.activeGlobalMute!.endDateTime,
        latestEnd.add(const Duration(minutes: 15)),
      );
      expect(repo.activeGlobalMute!.appId, 'global_mute');
      await repo.clearOverride('global_mute');
      expect(platform.canonicalGlobals, isEmpty);
      expect(repo.overrides.single.id, 'per-app');
      expect(platform.lastPerAppOverrides.single.id, 'per-app');
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString('pref_temporary_overrides')!) as List,
        hasLength(1),
      );
    });

    test('commit failure does not display a successful mute and retry uses native state', () async {
      final platform = NativeMutePlatform();
      final repo = await open(platform);
      platform.failMutation = true;
      await expectLater(
        repo.setTemporaryMute(
          appId: 'global_mute',
          duration: const Duration(minutes: 15),
        ),
        throwsStateError,
      );
      expect(repo.activeGlobalMute, isNull);
      expect(platform.canonicalGlobals, isEmpty);
      platform.failMutation = false;
      await repo.setTemporaryMute(
        appId: 'global_mute',
        duration: const Duration(minutes: 15),
      );
      expect(repo.activeGlobalMute, isNotNull);
    });

    test('replace-all backup import explicitly clears native mute', () async {
      final platform = NativeMutePlatform()
        ..externalChange(mute(), notify: false);
      final repo = await open(platform);
      expect(
        await repo.importRulesJson(
          '{"managedApps":[],"schedules":[]}',
          replaceAll: true,
        ),
        isTrue,
      );
      expect(platform.canonicalGlobals, isEmpty);
      expect(repo.activeGlobalMute, isNull);
    });

    test('reset invalidates in-flight hydration and later sync cannot restore the mute', () async {
      final platform = NativeMutePlatform()
        ..externalChange(mute(), notify: false);
      final repo = await open(platform);
      final old = platform.snapshot;
      final gate = Completer<GlobalOverrideState>();
      platform.nextRead = gate;
      final hydration = repo.refreshGlobalOverrides();
      platform.externalChange(null, notify: false);
      await repo.resetAllData();
      gate.complete(old);
      await hydration;
      await repo.setVipEmergencyBypass(true);
      expect(repo.activeGlobalMute, isNull);
      expect(platform.canonicalGlobals, isEmpty);
      final restarted = await open(platform);
      expect(restarted.activeGlobalMute, isNull);
    });
  });

  test('Add app persists and notifies native layer', () async {
    final app = ManagedApp(
      id: 'app_1',
      packageName: 'com.example.app',
      displayName: 'Example App',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await repository.addApp(app);

    expect(repository.managedApps.length, 1);
    expect(repository.managedApps.first.packageName, 'com.example.app');
    expect(mockPlatform.syncCalled, true);
    expect(mockPlatform.lastSyncedApps.length, 1);
  });

  test(
    'startup initialization does not wait for dormant-app discovery',
    () async {
      final dormantApp = ManagedApp(
        id: 'app_dormant',
        packageName: 'com.example.dormant',
        displayName: 'Dormant app',
        isDormantVault: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      SharedPreferences.setMockInitialValues({
        'pref_managed_apps': jsonEncode([dormantApp.toJson()]),
      });

      final startupPlatform = MockPlatformService()
        ..installedAppsGate = Completer<List<DiscoveredAppInfo>>()
        ..installedAppsRequested = Completer<void>();
      final startupRepository = ScheduleRepository(
        platformService: startupPlatform,
      );

      await startupRepository.initialize(deferStartupMaintenance: true);

      expect(startupRepository.isInitialized, isTrue);
      await startupPlatform.installedAppsRequested!.future;
      expect(
        startupRepository.dormantVaultApps.single.packageName,
        'com.example.dormant',
      );

      startupPlatform.installedAppsGate!.complete([]);
      await Future<void>.delayed(Duration.zero);
      expect(startupPlatform.syncCalled, isTrue);
    },
  );

  test('Save and delete schedule rules', () async {
    final rule = ScheduleRule(
      id: 'rule_1',
      appId: 'app_1',
      mode: ScheduleMode.allowDuring,
      startTime: const TimeOfDayValue(hour: 9, minute: 0),
      endTime: const TimeOfDayValue(hour: 17, minute: 0),
      daysOfWeek: {1, 2, 3, 4, 5},
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await repository.saveRule(rule);
    expect(repository.schedules.length, 1);

    await repository.deleteRule(rule.id);
    expect(repository.schedules.length, 0);
  });

  test('Temporary overrides take precedence in evaluateApp', () async {
    final app = ManagedApp(
      id: 'app_1',
      packageName: 'com.example.app',
      displayName: 'Example App',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await repository.addApp(app);

    // Rule: Allow 18:00 - 22:00
    final rule = ScheduleRule(
      id: 'rule_1',
      appId: app.id,
      mode: ScheduleMode.allowDuring,
      startTime: const TimeOfDayValue(hour: 18, minute: 0),
      endTime: const TimeOfDayValue(hour: 22, minute: 0),
      daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await repository.saveRule(rule);

    // At 14:00 (normally blocked)
    final dt = DateTime(2026, 10, 5, 14, 0);
    expect(repository.evaluateApp(app, dt).isBlocked, true);

    // Add allow override
    await repository.setOverride(
      TemporaryOverride(
        id: 'ov_1',
        appId: app.id,
        mode: OverrideMode.allow,
        startDateTime: DateTime(2026, 10, 5, 13, 0),
        endDateTime: DateTime(2026, 10, 5, 15, 0),
        createdAt: DateTime(2026, 10, 5, 13, 0),
      ),
    );

    expect(repository.evaluateApp(app, dt).isAllowed, true);
  });

  test('Triage preferences toggles and persistence', () async {
    expect(repository.unmanagedAppsUntouched, true);
    expect(repository.vipEmergencyBypass, true);
    expect(repository.defaultScheduleMode, 'allow');

    await repository.setUnmanagedAppsUntouched(false);
    expect(repository.unmanagedAppsUntouched, false);

    await repository.setVipEmergencyBypass(false);
    expect(repository.vipEmergencyBypass, false);

    await repository.setDefaultScheduleMode('block');
    expect(repository.defaultScheduleMode, 'block');
  });

  test('Reset all rules clears apps, schedules, and overrides and syncs native layer', () async {
    final app = ManagedApp(
      id: 'app_1',
      packageName: 'com.example.app',
      displayName: 'Example App',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await repository.addApp(app);
    await repository.saveRule(
      ScheduleRule(
        id: 'rule_1',
        appId: app.id,
        mode: ScheduleMode.allowDuring,
        startTime: const TimeOfDayValue(hour: 9, minute: 0),
        endTime: const TimeOfDayValue(hour: 17, minute: 0),
        daysOfWeek: {1, 2, 3, 4, 5},
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    expect(repository.managedApps.length, 1);
    expect(repository.schedules.length, 1);

    await repository.resetAllRules();

    expect(repository.managedApps.length, 0);
    expect(repository.schedules.length, 0);
    expect(repository.overrides.length, 0);
    expect(mockPlatform.syncCalled, true);
    expect(mockPlatform.lastSyncedApps.isEmpty, true);
  });

  test(
    'Reset all data clears preferences and stays empty after restart',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('pref_onboarding_completed', true);
      await prefs.setString('pref_future_data', 'stored data');
      await prefs.setString('pref_theme_mode', 'dark');
      await repository.addApp(
        ManagedApp(
          id: 'app_1',
          packageName: 'com.example.app',
          displayName: 'Example App',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      await repository.setUnmanagedAppsUntouched(false);
      await repository.setVipEmergencyBypass(false);
      await repository.setDefaultScheduleMode('block');
      await repository.setUse24HourFormat(true);

      await repository.resetAllData();

      expect(repository.allManagedApps, isEmpty);
      expect(repository.ruleTemplates, isEmpty);
      expect(prefs.getBool('pref_onboarding_completed'), isTrue);
      expect(prefs.containsKey('pref_future_data'), isFalse);
      expect(prefs.containsKey('pref_theme_mode'), isFalse);
      final restarted = ScheduleRepository(platformService: mockPlatform);
      await restarted.initialize();
      expect(restarted.allManagedApps, isEmpty);
      expect(restarted.schedules, isEmpty);
      expect(restarted.overrides, isEmpty);
      expect(restarted.savedTemplates, isEmpty);
      expect(restarted.unmanagedAppsUntouched, isTrue);
      expect(restarted.vipEmergencyBypass, isTrue);
      expect(restarted.defaultScheduleMode, 'allow');
      expect(restarted.use24HourFormat, isFalse);
    },
  );

  test(
    'Global overrides (global_mute and global_allow) apply to all managed apps',
    () async {
      final app = ManagedApp(
        id: 'app_1',
        packageName: 'com.example.app',
        displayName: 'Example App',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await repository.addApp(app);

      await repository.setTemporaryMute(
        appId: 'global_mute',
        duration: const Duration(minutes: 15),
      );
      expect(repository.evaluateApp(app).isBlocked, true);

      await repository.setTemporaryAllow(
        appId: 'global_allow',
        duration: const Duration(minutes: 15),
      );
      expect(repository.evaluateApp(app).isAllowed, true);
      expect(repository.overrides.length, 1);

      await repository.clearOverride('global_allow');
      expect(repository.overrides.isEmpty, true);
    },
  );

  test('Exported .notiflow backup file is accepted and restored by pickRulesFromFile', () async {
    final app = ManagedApp(
      id: 'app_export_1',
      packageName: 'com.slack',
      displayName: 'Slack',
      createdAt: DateTime(2026, 10, 5, 10, 0),
      updatedAt: DateTime(2026, 10, 5, 10, 0),
    );
    await repository.addApp(app);
    await repository.saveRule(
      ScheduleRule(
        id: 'rule_export_1',
        appId: app.id,
        name: 'Work Focus',
        mode: ScheduleMode.blockDuring,
        startTime: const TimeOfDayValue(hour: 9, minute: 0),
        endTime: const TimeOfDayValue(hour: 17, minute: 0),
        daysOfWeek: {1, 2, 3, 4, 5},
        createdAt: DateTime(2026, 10, 5, 10, 0),
        updatedAt: DateTime(2026, 10, 5, 10, 0),
      ),
    );
    await repository.setDefaultScheduleMode('block');

    final exportedFileName = await repository.exportRulesToFile();
    expect(exportedFileName, isNotNull);
    expect(exportedFileName!.endsWith('.notiflow'), true);
    expect(mockPlatform.lastExportedContent, isNotNull);
    expect(mockPlatform.lastExportedContent, startsWith(BackupCodec.marker));

    // Clear repository and restore from the exported .notiflow file content
    await repository.resetAllRules();
    await repository.setDefaultScheduleMode('allow');
    expect(repository.managedApps, isEmpty);
    expect(repository.schedules, isEmpty);

    mockPlatform.mockPickedFileContent = mockPlatform.lastExportedContent;
    final imported = await repository.pickRulesFromFile();
    expect(imported, true);
    expect(repository.managedApps.length, 1);
    expect(repository.managedApps.first.packageName, 'com.slack');
    expect(repository.schedules.length, 1);
    expect(repository.schedules.first.name, 'Work Focus');
    expect(repository.defaultScheduleMode, 'block');
  });

  test('pickRulesFromFile rejects plain JSON without changing existing rules', () async {
    mockPlatform.mockPickedFileContent = repository.exportRulesJson();
    expect(await repository.pickRulesFromFile(), isFalse);
    expect(repository.managedApps, isEmpty);
    expect(repository.schedules, isEmpty);
  });

  test('Triage preferences sync to native platform service', () async {
    await repository.setUnmanagedAppsUntouched(false);
    expect(mockPlatform.lastUnmanagedAppsUntouched, false);

    await repository.setVipEmergencyBypass(false);
    expect(mockPlatform.lastVipEmergencyBypass, false);
  });

  test('importRulesJson rejects malformed JSON with out-of-range hours or daysOfWeek', () async {
    const badHourJson = '''
    {
      "managedApps": [],
      "schedules": [
        {
          "id": "bad_rule",
          "appId": "app_1",
          "mode": "blockDuring",
          "startTime": {"hour": 99, "minute": 0},
          "endTime": {"hour": 17, "minute": 0},
          "daysOfWeek": [1, 2, 3],
          "createdAt": "2026-10-05T10:00:00.000",
          "updatedAt": "2026-10-05T10:00:00.000"
        }
      ]
    }
    ''';
    expect(await repository.importRulesJson(badHourJson), false);

    const badDaysJson = '''
    {
      "managedApps": [],
      "schedules": [
        {
          "id": "bad_rule_2",
          "appId": "app_1",
          "mode": "blockDuring",
          "startTime": {"hour": 9, "minute": 0},
          "endTime": {"hour": 17, "minute": 0},
          "daysOfWeek": [0, 8],
          "createdAt": "2026-10-05T10:00:00.000",
          "updatedAt": "2026-10-05T10:00:00.000"
        }
      ]
    }
    ''';
    expect(await repository.importRulesJson(badDaysJson), false);
  });

  group('importRulesWithReport', () {
    String backup() {
      ManagedApp app(String id) => ManagedApp(
        id: id,
        packageName: 'com.$id',
        displayName: id.toUpperCase(),
        enabled: true,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      Map<String, dynamic> rule(String id, String appId) => {
        'id': id,
        'appId': appId,
        'mode': 'blockDuring',
        'startTime': {'hour': 9, 'minute': 0},
        'endTime': {'hour': 17, 'minute': 0},
        'daysOfWeek': [1, 2, 3],
        'createdAt': '2026-10-05T10:00:00.000',
        'updatedAt': '2026-10-05T10:00:00.000',
      };
      return jsonEncode({
        'managedApps': [app('a').toJson(), app('b').toJson()],
        'schedules': [rule('r1', 'a'), rule('r2', 'a'), rule('r3', 'b')],
        'ruleTemplates': [RuleTemplate.defaultWorkFocus.toJson()],
      });
    }

    setUp(() {
      mockPlatform.installedApps = [
        DiscoveredAppInfo(packageName: 'com.a', displayName: 'A'),
      ];
    });

    test(
      'lists installed apps as imported and vaulted apps as waiting',
      () async {
        final report = await repository.importRulesWithReport(backup());
        expect(report!.imported.map((a) => a.app.id), ['a']);
        expect(report.imported.single.ruleCount, 2);
        expect(report.waiting.map((a) => a.app.id), ['b']);
        expect(report.waiting.single.ruleCount, 1);
        expect(report.skipped, isEmpty);
        expect(report.savedRules, [RuleTemplate.defaultWorkFocus.name]);
      },
    );

    test('lists excluded apps as skipped', () async {
      final report = await repository.importRulesWithReport(
        backup(),
        vaultUninstalled: false,
        excludeUninstalled: true,
      );
      expect(report!.imported.map((a) => a.app.id), ['a']);
      expect(report.waiting, isEmpty);
      expect(report.skipped.map((a) => a.app.id), ['b']);
      expect(repository.managedApps.map((a) => a.id), ['a']);
    });

    test('returns null for an invalid backup', () async {
      expect(await repository.importRulesWithReport('not json'), isNull);
    });

    test(
      'ignores obsolete phone-sound settings in legacy rule imports',
      () async {
        final report = await repository.importRulesWithReport(
          jsonEncode({
            'managedApps': [],
            'schedules': [],
            'ruleTemplates': [],
            'phoneSoundEnabled': 'obsolete',
          }),
        );
        expect(report, isNotNull);
      },
    );
  });

  test('Legacy "Work Focus Hours" default is renamed; a custom default name is kept', () async {
    final legacy = RuleTemplate.defaultWorkFocus.copyWith(
      name: 'Work Focus Hours',
    );
    SharedPreferences.setMockInitialValues({
      'pref_rule_templates': jsonEncode([legacy.toJson()]),
    });
    final migrated = ScheduleRepository(platformService: mockPlatform);
    await migrated.initialize();
    expect(migrated.ruleTemplates.single.name, 'Focus Hours');

    final custom = RuleTemplate.defaultWorkFocus.copyWith(name: 'Office');
    SharedPreferences.setMockInitialValues({
      'pref_rule_templates': jsonEncode([custom.toJson()]),
    });
    final kept = ScheduleRepository(platformService: mockPlatform);
    await kept.initialize();
    expect(kept.ruleTemplates.single.name, 'Office');
  });

  test('updateRuleTemplate edits a saved rule but never the default', () async {
    final now = DateTime.now();
    final template = RuleTemplate(
      id: 'template_custom',
      name: 'Night',
      mode: ScheduleMode.blockDuring,
      startTime: const TimeOfDayValue(hour: 22, minute: 0),
      endTime: const TimeOfDayValue(hour: 6, minute: 0),
      daysOfWeek: const {1, 2, 3},
      createdAt: now,
    );
    await repository.saveRuleTemplate(template);

    final edited = template.copyWith(
      name: '  Late Night  ',
      mode: ScheduleMode.allowDuring,
      startTime: const TimeOfDayValue(hour: 23, minute: 30),
      daysOfWeek: const {6, 7},
      allowVipContacts: false,
    );
    expect(await repository.updateRuleTemplate(edited), isTrue);
    final saved = repository.ruleTemplates.firstWhere(
      (t) => t.id == template.id,
    );
    expect(saved.name, 'Late Night');
    expect(saved.mode, ScheduleMode.allowDuring);
    expect(saved.startTime.hour, 23);
    expect(saved.startTime.minute, 30);
    expect(saved.daysOfWeek, {6, 7});
    expect(saved.allowVipContacts, isFalse);

    expect(
      await repository.updateRuleTemplate(edited.copyWith(name: '  ')),
      isFalse,
    );
    expect(
      await repository.updateRuleTemplate(
        RuleTemplate.defaultWorkFocus.copyWith(daysOfWeek: const {7}),
      ),
      isFalse,
    );
    expect(repository.ruleTemplates.first.daysOfWeek, {1, 2, 3, 4, 5});

    final asDefault = edited.copyWith(
      mode: RuleTemplate.defaultWorkFocus.mode,
      startTime: RuleTemplate.defaultWorkFocus.startTime,
      endTime: RuleTemplate.defaultWorkFocus.endTime,
      daysOfWeek: RuleTemplate.defaultWorkFocus.daysOfWeek,
    );
    expect(
      repository.findDuplicateTemplate(asDefault)?.id,
      RuleTemplate.defaultWorkFocus.id,
    );
    expect(repository.findDuplicateTemplate(saved), isNull);
  });

  test('legacy call settings survive backup import and export', () async {
    final now = DateTime(2026);
    final app = ManagedApp(
      id: 'legacy-app',
      packageName: 'com.example.legacy',
      displayName: 'Legacy',
      createdAt: now,
      updatedAt: now,
    );
    final rule = ScheduleRule(
      id: 'legacy-rule',
      appId: app.id,
      mode: ScheduleMode.blockDuring,
      startTime: const TimeOfDayValue(hour: 8, minute: 0),
      endTime: const TimeOfDayValue(hour: 18, minute: 0),
      daysOfWeek: {1, 2, 3, 4, 5},
      allowVipContacts: false,
      createdAt: now,
      updatedAt: now,
    );
    final template = RuleTemplate(
      id: 'legacy-template',
      name: 'Legacy rule',
      mode: ScheduleMode.blockDuring,
      startTime: const TimeOfDayValue(hour: 8, minute: 0),
      endTime: const TimeOfDayValue(hour: 18, minute: 0),
      daysOfWeek: {1, 2, 3, 4, 5},
      allowVipContacts: false,
      createdAt: now,
    );
    final backup = jsonEncode({
      'managedApps': [app.toJson()],
      'schedules': [rule.toJson()],
      'ruleTemplates': [template.toJson()],
      'vipEmergencyBypass': false,
    });
    expect(await repository.importRulesJson(backup), isTrue);
    final exported =
        jsonDecode(repository.exportRulesJson()) as Map<String, dynamic>;
    expect(exported['vipEmergencyBypass'], isFalse);
    expect((exported['schedules'] as List).single['allowVipContacts'], isFalse);
    expect(
      (exported['ruleTemplates'] as List).singleWhere(
        (item) => item['id'] == template.id,
      )['allowVipContacts'],
      isFalse,
    );
  });

  test('selective categories restore merges without overwriting and persists across restart', () async {
    final local = await repository.createAppCategory(
      name: 'Study',
      iconId: 'apps',
    );
    final payload = <String, dynamic>{
      'app': 'Notiflow',
      'format': 'notiflow-backup-v2',
      'appCategories': {
        'items': [
          {'id': 'remote-study', 'label': 'Study', 'iconId': 'social'},
          {'id': 'custom-new', 'label': 'Shopping', 'iconId': 'apps'},
        ],
        'assignments': {'com.example': 'remote-study'},
      },
    };
    await repository.importSelectiveBackup(
      BackupCodec.encode(payload),
      const BackupImportSelection(),
    );
    expect(
      repository.allAppCategories.where((item) => item.label == 'Shopping'),
      isEmpty,
    );
    await repository.importSelectiveBackup(
      BackupCodec.encode(payload),
      const BackupImportSelection(importAppCategories: true),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(jsonDecode(prefs.getString('pref_app_categories')!), {
      'com.example': local.id,
    });
    final stored =
        jsonDecode(prefs.getString('pref_managed_app_categories')!) as List;
    expect(
      stored.where((item) => item['label'] == 'Study').single['iconId'],
      'apps',
    );
    expect(stored.where((item) => item['label'] == 'Shopping'), hasLength(1));
    await repository.exportSelectiveBackupToFile(
      const BackupExportSelection(includeAppCategories: true),
    );
    final exported = await inspectBackup(mockPlatform.lastExportedContent!);
    expect(exported.unavailableSections, isEmpty);
    expect(exported.payload, contains('appCategories'));
    await repository.initialize();
    expect(
      repository.allAppCategories.where((item) => item.label == 'Shopping'),
      hasLength(1),
    );
    await repository.resetAllData();
    await repository.initialize();
    expect(
      repository.allAppCategories.where((item) => item.label == 'Shopping'),
      isEmpty,
    );
    expect(prefs.getString('pref_app_categories'), isNull);
    expect(prefs.getString('pref_managed_app_categories'), isNull);
  });

  test('selective Dual import maps destination profiles and skips unmatched copies', () async {
    const channel = MethodChannel('com.notificationhandler/bridge');
    var detected = <Map<String, dynamic>>[
      {
        'packageName': 'com.example',
        'userId': 10,
        'displayName': 'Example (Dual)',
      },
    ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'getDetectedDualApps'
              ? jsonEncode(detected)
              : null,
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final now = DateTime.utc(2026);
    final primary = ManagedApp(
      id: 'primary',
      packageName: 'com.example',
      displayName: 'Example',
      createdAt: now,
      updatedAt: now,
    );
    final dual = primary.copyWith(
      id: 'dual',
      userId: 999,
      displayName: 'Example (Dual)',
    );
    final payload = <String, dynamic>{
      'app': 'Notiflow',
      'format': 'notiflow-backup-v2',
      'managedApps': [primary.toJson(), dual.toJson()],
      'schedules': [],
      'activity': {
        'events': [{'id': 'primary-event', 'packageName': 'com.example', 'userId': 0,
          'timestampMs': 1000, 'action': 'allowed', 'historyOnly': true}],
        'windows': [], 'ranges': [],
      },
    };
    final content = BackupCodec.encode(payload);
    final mapped = await repository.inspectBackupForImport(content);
    expect(mapped.apps.map((app) => app.userId), [0, 10]);
    await repository.importSelectiveBackup(
      content,
      const BackupImportSelection(
        rulePackages: {'com.example', 'com.example#10'},
      ),
    );
    expect(repository.managedApps.map((app) => app.userId), [0, 10]);
    detected = [];
    final unmatched = await repository.inspectBackupForImport(content);
    expect(unmatched.apps.map((app) => app.userId), [0]);
    expect(unmatched.unavailableSections, isNotEmpty);
    expect(unmatched.payload, contains('activity'));
    final activity = payload['activity'] as Map<String, dynamic>;
    (activity['events'] as List).add({
      'id': 'dual-event', 'packageName': 'com.example', 'userId': 999,
      'timestampMs': 1000, 'action': 'allowed', 'historyOnly': true,
    });
    final unavailableActivity = await repository.inspectBackupForImport(BackupCodec.encode(payload));
    expect(unavailableActivity.unavailableSections, contains('activity'));
    expect(unavailableActivity.apps.map((app) => app.userId), [0]);
  });

  test(
    'selective categories roll back when native data restore fails',
    () async {
      final before = repository.allAppCategories
          .map((item) => item.toJson())
          .toList();
      final payload = <String, dynamic>{
        'app': 'Notiflow',
        'format': 'notiflow-backup-v2',
        'appCategories': {
          'items': [
            {'id': 'study', 'label': 'Study', 'iconId': 'apps'},
          ],
          'assignments': {'com.example': 'study'},
        },
        'insights': {
          'buckets': [
            {
              'packageName': 'com.example',
              'hourMs': 1000,
              'allowed': 1,
              'silenced': 0,
            },
          ],
          'coverage': [],
        },
      };
      mockPlatform.failBackupRestore = true;
      await expectLater(
        repository.importSelectiveBackup(
          BackupCodec.encode(payload),
          const BackupImportSelection(
            importAppCategories: true,
            insightsPackages: {'com.example'},
          ),
        ),
        throwsStateError,
      );
      expect(
        repository.allAppCategories.map((item) => item.toJson()).toList(),
        before,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('pref_app_categories')!), isEmpty);
      expect(
        jsonDecode(prefs.getString('pref_managed_app_categories')!),
        before.skip(1).toList(),
      );
    },
  );

  test(
    'selective restore keeps valid rules when optional sections are malformed',
    () async {
      final payload = <String, dynamic>{
        'app': 'Notiflow',
        'format': 'notiflow-backup-v2',
        'managedApps': [],
        'schedules': [],
        'settings': 'broken',
        'futureFeature': {'value': true},
      };
      final inspected = await repository.inspectBackupForImport(
        BackupCodec.encode(payload),
      );
      expect(
        inspected.unavailableSections.keys,
        containsAll(['settings', 'futureFeature']),
      );
      await repository.importSelectiveBackup(
        BackupCodec.encode(payload),
        const BackupImportSelection(),
      );
      expect(repository.unmanagedAppsUntouched, isTrue);
    },
  );
  test(
    'selective export includes only explicitly selected optional sections',
    () async {
      final path = await repository.exportSelectiveBackupToFile(
        const BackupExportSelection(),
      );
      expect(path, isNotNull);
      final rulesOnly = await BackupCodec.decode(
        mockPlatform.lastExportedContent!,
      );
      expect(rulesOnly['format'], 'notiflow-backup-v2');
      expect(
        rulesOnly.keys,
        containsAll(['managedApps', 'schedules', 'ruleTemplates']),
      );
      expect(rulesOnly.containsKey('settings'), isFalse);
      expect(rulesOnly.containsKey('activity'), isFalse);
      expect(rulesOnly.containsKey('insights'), isFalse);

      await repository.exportSelectiveBackupToFile(
        const BackupExportSelection(
          includeSettings: true,
          includeInsights: true,
          activityCategories: {'history'},
        ),
      );
      final selected = await BackupCodec.decode(
        mockPlatform.lastExportedContent!,
      );
      expect(selected['settings'], isA<Map>());
      expect((selected['activity'] as Map)['categories'], ['history']);
      expect(selected['insights'], isA<Map>());
    },
  );

  test('selective replace changes selected app rules and imports settings only when selected', () async {
    final now = DateTime.utc(2026);
    ManagedApp app(String id, String package) => ManagedApp(
      id: id,
      packageName: package,
      displayName: package,
      createdAt: now,
      updatedAt: now,
    );
    ScheduleRule rule(String id, String appId, int start) => ScheduleRule(
      id: id,
      appId: appId,
      startTime: TimeOfDayValue(hour: start, minute: 0),
      endTime: TimeOfDayValue(hour: start + 1, minute: 0),
      daysOfWeek: const {1},
      createdAt: now,
      updatedAt: now,
    );
    final local = app('local-a', 'com.a');
    final other = app('local-b', 'com.b');
    await repository.addApp(local);
    await repository.addApp(other);
    await repository.saveRule(rule('local-rule-a', local.id, 9));
    await repository.saveRule(rule('local-rule-b', other.id, 9));
    final imported = app('backup-a', 'com.a');
    final payload = {
      'app': 'Notiflow',
      'format': 'notiflow-backup-v2',
      'managedApps': [imported.toJson()],
      'schedules': [rule('backup-rule-a', imported.id, 11).toJson()],
      'ruleTemplates': <Map<String, dynamic>>[],
      'settings': {
        'unmanagedAppsUntouched': false,
        'vipEmergencyBypass': false,
        'defaultScheduleMode': 'block',
        'use24HourFormat': true,
      },
    };

    await repository.importSelectiveBackup(
      BackupCodec.encode(payload),
      const BackupImportSelection(
        rulePackages: {'com.a'},
        ruleMode: BackupDataMode.replace,
      ),
    );
    expect(repository.schedules.map((rule) => rule.id), [
      'local-rule-b',
      'backup-rule-a',
    ]);
    expect(repository.unmanagedAppsUntouched, isTrue);
    expect(repository.use24HourFormat, isFalse);

    final backupWithoutSchedules = {
      'app': 'Notiflow',
      'format': 'notiflow-backup-v1',
      'managedApps': [imported.toJson()],
    };
    await repository.importSelectiveBackup(
      BackupCodec.encode(backupWithoutSchedules),
      const BackupImportSelection(
        rulePackages: {'com.a'},
        ruleMode: BackupDataMode.replace,
      ),
    );
    expect(repository.schedules.map((rule) => rule.id), [
      'local-rule-b',
      'backup-rule-a',
    ]);

    final secondPayload = Map<String, dynamic>.from(payload)
      ..['managedApps'] = <Map<String, dynamic>>[]
      ..['schedules'] = <Map<String, dynamic>>[]
      ..['settings'] = {
        'unmanagedAppsUntouched': false,
        'vipEmergencyBypass': false,
        'defaultScheduleMode': 'block',
        'use24HourFormat': true,
      };
    await repository.importSelectiveBackup(
      BackupCodec.encode(secondPayload),
      const BackupImportSelection(rulePackages: {}, importSettings: true),
    );
    expect(repository.unmanagedAppsUntouched, isFalse);
    expect(repository.vipEmergencyBypass, isFalse);
    expect(repository.defaultScheduleMode, 'block');
    expect(repository.use24HourFormat, isTrue);
  });

  test('does not restore Activity when no categories were selected', () async {
    mockPlatform.failBackupRestore = true;
    final payload = {
      'app': 'Notiflow',
      'format': 'notiflow-backup-v2',
      'managedApps': [],
      'schedules': [],
      'ruleTemplates': [],
      'activity': {
        'categories': ['history'],
        'ranges': [],
        'events': [],
        'windows': [],
      },
    };
    final result = await repository.importSelectiveBackup(
      BackupCodec.encode(payload),
      const BackupImportSelection(activityPackages: {'com.example'}),
    );
    expect(result.optionalResult, isEmpty);
  });

  test(
    'failed native optional restore leaves selected rules unchanged',
    () async {
      final now = DateTime.utc(2026);
      final app = ManagedApp(
        id: 'existing',
        packageName: 'com.example',
        displayName: 'Example',
        createdAt: now,
        updatedAt: now,
      );
      await repository.addApp(app);
      final before = repository.allManagedApps;
      final payload = {
        'app': 'Notiflow',
        'format': 'notiflow-backup-v2',
        'managedApps': <Map<String, dynamic>>[],
        'schedules': <Map<String, dynamic>>[],
        'ruleTemplates': <Map<String, dynamic>>[],
        'activity': {
          'categories': ['history'],
          'ranges': [],
          'events': [],
          'windows': [],
        },
      };
      mockPlatform.failBackupRestore = true;
      await expectLater(
        repository.importSelectiveBackup(
          BackupCodec.encode(payload),
          const BackupImportSelection(
            activityPackages: {'com.example'},
            activityCategories: {'history'},
          ),
        ),
        throwsStateError,
      );
      expect(repository.allManagedApps, before);
    },
  );

  group('History-only recording', () {
    const pkg = 'com.example.history';

    Future<ManagedApp> start() async {
      await repository.startHistoryOnly(
        packageName: pkg,
        displayName: 'History App',
      );
      return repository.historyApps.single;
    }

    ScheduleRule ruleFor(String appId) => ScheduleRule(
      id: 'history-rule',
      appId: appId,
      mode: ScheduleMode.allDayBlock,
      startTime: const TimeOfDayValue(hour: 0, minute: 0),
      endTime: const TimeOfDayValue(hour: 23, minute: 59),
      daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('persists and syncs capture without adding an app to Rules', () async {
      final app = await start();
      await repository.startHistoryOnly(
        packageName: pkg,
        displayName: 'History App',
      );
      expect(repository.managedApps, isEmpty);
      expect(repository.allManagedApps.single.id, app.id);
      expect(repository.schedules, isEmpty);
      expect(mockPlatform.lastSyncedApps.single.isHistoryOnly, isTrue);

      final restarted = ScheduleRepository(platformService: mockPlatform);
      await restarted.initialize();
      expect(restarted.historyApps.single.id, app.id);
      final backup = restarted.exportRulesJson();
      expect(await restarted.importRulesJson(backup), isTrue);
      expect(restarted.historyApps.single.id, app.id);
      expect(restarted.managedApps, isEmpty);

      await restarted.stopHistoryOnly(app.id);
      expect(restarted.allManagedApps, isEmpty);
      expect(mockPlatform.lastSyncedApps, isEmpty);
    });

    test('history recording keeps original and clone separate', () async {
      await repository.startHistoryOnly(
        packageName: pkg,
        displayName: 'History App (Dual)',
        userId: 999,
      );
      await repository.startHistoryOnly(
        packageName: pkg,
        displayName: 'History App',
      );
      expect(repository.historyApps.map((app) => app.userId).toSet(), {0, 999});
      final clone = repository.historyApps.singleWhere((app) => app.userId == 999);
      await repository.stopHistoryOnly(clone.id);
      expect(repository.historyApps.single.userId, 0);

      final restarted = ScheduleRepository(platformService: mockPlatform);
      await restarted.initialize();
      expect(restarted.historyApps.single.userId, 0);
    });

    test(
      'saving rules promotes the existing app and protects its schedules',
      () async {
        final app = await start();
        await repository.saveRule(ruleFor(app.id));
        expect(repository.historyApps, isEmpty);
        expect(repository.managedApps.single.id, app.id);
        expect(mockPlatform.lastSyncedApps.single.isHistoryOnly, isFalse);
        await expectLater(repository.stopHistoryOnly(app.id), throwsStateError);
        await expectLater(
          repository.startHistoryOnly(
            packageName: pkg,
            displayName: 'History App',
          ),
          throwsStateError,
        );
        expect(repository.schedules.single.appId, app.id);
      },
    );

    test('new app and its rule are saved together and reset normally', () async {
      final app = ManagedApp(
        id: 'new-app',
        packageName: 'com.new',
        displayName: 'New App',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await repository.saveRule(ruleFor(app.id), newApp: app);
      final restarted = ScheduleRepository(platformService: mockPlatform);
      await restarted.initialize();
      expect(restarted.managedApps.single.id, app.id);
      expect(restarted.schedules.single.appId, app.id);
      await restarted.resetAllData();
      expect(restarted.allManagedApps, isEmpty);
      expect(restarted.schedules, isEmpty);
    });

    test('new app rule rejects a conflicting existing package', () async {
      final existing = await start();
      final duplicate = existing.copyWith(id: 'another-id', isHistoryOnly: false);
      await expectLater(
        repository.saveRule(ruleFor(duplicate.id), newApp: duplicate),
        throwsStateError,
      );
      expect(repository.historyApps.single.id, existing.id);
      expect(repository.schedules, isEmpty);
    });

    test(
      'bulk apply and undo preserve the previous capture mode and identity',
      () async {
        final app = await start();
        final result = await repository.applyTemplatesToApps(
          templates: [RuleTemplate.defaultWorkFocus],
          targets: [
            const BulkApplyTarget(packageName: pkg, displayName: 'History App'),
          ],
        );
        expect(result.apps.single.wasHistoryOnly, isTrue);
        expect(result.apps.single.appAdded, isFalse);
        expect(repository.managedApps.single.id, app.id);
        await repository.removeBulkAppliedRules(
          result.apps.single.addedRules.map((r) => r.id),
          historyAppIds: {app.id},
        );
        expect(repository.historyApps.single.id, app.id);
        expect(repository.managedApps, isEmpty);
        expect(repository.schedules, isEmpty);
      },
    );

    test(
      'merging scheduled backup promotes History using the existing app ID',
      () async {
        final app = await start();
        final incoming = app.copyWith(id: 'different-id', isHistoryOnly: false);
        expect(
          await repository.importRulesJson(
            jsonEncode({
              'managedApps': [incoming.toJson()],
              'schedules': [ruleFor(incoming.id).toJson()],
            }),
            replaceAll: false,
          ),
          isTrue,
        );
        expect(repository.allManagedApps.single.id, app.id);
        expect(repository.schedules.single.appId, app.id);
        expect(repository.historyApps, isEmpty);
      },
    );

    test(
      'inconsistent backup retains rules and does not activate a missing app',
      () async {
        final app = await start();
        mockPlatform.installedApps = const [
          DiscoveredAppInfo(packageName: 'com.other', displayName: 'Other'),
        ];
        expect(
          await repository.importRulesJson(
            jsonEncode({
              'managedApps': [app.toJson()],
              'schedules': [ruleFor(app.id).toJson()],
            }),
          ),
          isTrue,
        );
        expect(repository.allManagedApps.single.isHistoryOnly, isFalse);
        expect(repository.allManagedApps.single.isDormantVault, isTrue);
        expect(repository.schedules.single.appId, app.id);
        expect(mockPlatform.lastSyncedApps, isEmpty);
      },
    );
  });

  group('bulk apply', () {
    final night = RuleTemplate(
      id: 'tpl_night',
      name: 'Night',
      mode: ScheduleMode.blockDuring,
      startTime: const TimeOfDayValue(hour: 22, minute: 0),
      endTime: const TimeOfDayValue(hour: 7, minute: 0),
      daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
      allowVipContacts: false,
      createdAt: DateTime(2026),
    );
    final focus = RuleTemplate.defaultWorkFocus;
    const slack = BulkApplyTarget(
      packageName: 'com.slack',
      displayName: 'Slack',
    );
    const mail = BulkApplyTarget(packageName: 'com.mail', displayName: 'Mail');

    setUp(() async {
      await repository.addApp(
        ManagedApp(
          id: 'app_slack',
          packageName: 'com.slack',
          displayName: 'Slack',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      await repository.saveRule(
        ScheduleRule(
          id: 'existing',
          appId: 'app_slack',
          mode: focus.mode,
          startTime: focus.startTime,
          endTime: focus.endTime,
          daysOfWeek: focus.daysOfWeek,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
        autoSaveTemplate: false,
      );
    });

    test('preview and apply skip duplicates and add unmanaged apps', () async {
      final preview = repository.previewBulkApply(
        [focus, night],
        ['com.slack', 'com.mail'],
      );
      expect(preview.toAdd, 3);
      expect(preview.skipped, 1);

      final result = await repository.applyTemplatesToApps(
        templates: [focus, night],
        targets: [slack, mail],
      );
      expect(result.addedCount, 3);
      expect(result.skippedCount, 1);

      final slackResult = result.apps.firstWhere(
        (a) => a.app.id == 'app_slack',
      );
      expect(slackResult.appAdded, isFalse);
      expect(slackResult.skipped.single.id, focus.id);
      expect(slackResult.addedRules.single.name, 'Night');
      expect(slackResult.addedRules.single.allowVipContacts, isFalse);

      final mailApp = repository.managedApps.firstWhere(
        (a) => a.packageName == 'com.mail',
      );
      expect(repository.getRulesForApp(mailApp.id).length, 2);
      expect(repository.getRulesForApp('app_slack').length, 2);

      final again = await repository.applyTemplatesToApps(
        templates: [focus, night],
        targets: [slack, mail],
      );
      expect(again.addedCount, 0);
      expect(again.skippedCount, 4);
    });

    test(
      'undo removes only batch rules and only apps the batch added',
      () async {
        final result = await repository.applyTemplatesToApps(
          templates: [night],
          targets: [slack, mail],
        );
        final added = {
          for (final a in result.apps)
            if (a.appAdded) a.app.id,
        };
        final ids = [
          for (final a in result.apps) ...a.addedRules.map((r) => r.id),
        ];

        await repository.removeBulkAppliedRules(ids, addedAppIds: added);

        expect(repository.schedules.map((r) => r.id), ['existing']);
        expect(repository.managedApps.map((a) => a.packageName), ['com.slack']);
      },
    );

    test('pre-existing app stays when its last rule is undone', () async {
      await repository.deleteRule('existing');
      await repository.addApp(
        ManagedApp(
          id: 'app_slack',
          packageName: 'com.slack',
          displayName: 'Slack',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      final result = await repository.applyTemplatesToApps(
        templates: [night],
        targets: [slack],
      );
      expect(result.apps.single.appAdded, isFalse);
      await repository.removeBulkAppliedRules(
        result.apps.single.addedRules.map((r) => r.id),
      );
      expect(repository.managedApps.single.id, 'app_slack');
      expect(repository.schedules, isEmpty);
    });
  });

  group('Phase 1 regressions (NF-019, NF-020)', () {
    test('recreating a clone rule preserves its profile and original rules', () async {
      SharedPreferences.setMockInitialValues({});
      final platform = MockPlatformService();
      final repo = ScheduleRepository(platformService: platform);
      await repo.initialize();
      final original = ManagedApp(
        id: 'original',
        packageName: 'com.chat',
        displayName: 'Chat',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final clone = original.copyWith(id: 'clone', userId: 999);
      ScheduleRule rule(String id, String appId) => ScheduleRule(
        id: id,
        appId: appId,
        mode: ScheduleMode.allDayBlock,
        startTime: const TimeOfDayValue(hour: 0, minute: 0),
        endTime: const TimeOfDayValue(hour: 23, minute: 59),
        daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await repo.saveRule(rule('original-rule', original.id), newApp: original);
      await repo.saveRule(rule('clone-rule', clone.id), newApp: clone);
      await repo.deleteRule('clone-rule');
      await repo.saveRule(rule('replacement', clone.id), ensureApp: clone);

      expect(repo.getRulesForApp(original.id).single.id, 'original-rule');
      expect(repo.getRulesForApp(clone.id).single.id, 'replacement');
      expect(repo.managedApps.firstWhere((app) => app.id == clone.id).userId, 999);
      expect(platform.lastSyncedApps.map((app) => app.userId), containsAll([0, 999]));
      final restarted = ScheduleRepository(platformService: platform);
      await restarted.initialize();
      expect(restarted.getRulesForApp(clone.id).single.id, 'replacement');
    });

    test('rule recovery remaps only to the same profile and rejects reused IDs', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = ScheduleRepository(platformService: MockPlatformService());
      await repo.initialize();
      final original = ManagedApp(
        id: 'original',
        packageName: 'com.chat',
        displayName: 'Chat',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final clone = original.copyWith(id: 'current-clone', userId: 999);
      ScheduleRule rule(String id, String appId) => ScheduleRule(
        id: id,
        appId: appId,
        mode: ScheduleMode.allDayBlock,
        startTime: const TimeOfDayValue(hour: 0, minute: 0),
        endTime: const TimeOfDayValue(hour: 23, minute: 59),
        daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await repo.saveRule(rule('original-rule', original.id), newApp: original);
      await repo.saveRule(rule('clone-rule', clone.id), newApp: clone);
      await repo.saveRule(
        rule('remapped', 'old-clone'),
        ensureApp: clone.copyWith(id: 'old-clone', packageName: 'COM.CHAT'),
      );
      expect(repo.getRulesForApp(clone.id).map((r) => r.id), contains('remapped'));
      await expectLater(
        repo.saveRule(rule('bad', original.id), ensureApp: clone),
        throwsStateError,
      );
      await expectLater(
        repo.saveRule(
          rule('duplicate', 'another-clone'),
          newApp: clone.copyWith(id: 'another-clone'),
        ),
        throwsStateError,
      );
      expect(repo.getRulesForApp(original.id).map((r) => r.id), ['original-rule']);
    });

    test('delete last rule then save new rule with ensureApp restores app without orphans', () async {
      SharedPreferences.setMockInitialValues({});
      final platform = MockPlatformService();
      final repo = ScheduleRepository(platformService: platform);
      await repo.initialize();

      final app = ManagedApp(
        id: 'app_twitch',
        packageName: 'tv.twitch.android.app',
        displayName: 'Twitch',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final firstRule = ScheduleRule(
        id: 'rule_1',
        appId: app.id,
        name: 'Evening',
        mode: ScheduleMode.blockDuring,
        startTime: const TimeOfDayValue(hour: 18, minute: 0),
        endTime: const TimeOfDayValue(hour: 23, minute: 0),
        daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await repo.saveRule(firstRule, newApp: app);
      expect(repo.managedApps.map((a) => a.id), ['app_twitch']);

      // Deleting last rule removes ManagedApp (NF-006).
      await repo.deleteRule('rule_1');
      expect(repo.managedApps, isEmpty);

      // Adding a new rule from the still-open AppDetailsScreen restores the app.
      final replacement = firstRule.copyWith(id: 'rule_2', name: 'All Night');
      await repo.saveRule(replacement, ensureApp: app);

      expect(repo.managedApps.map((a) => a.packageName), ['tv.twitch.android.app']);
      expect(repo.schedules.map((r) => r.id), ['rule_2']);
      expect(platform.lastSyncedApps.map((a) => a.packageName), ['tv.twitch.android.app']);
      expect(platform.lastSyncedRules.map((r) => r.id), ['rule_2']);
    });

    test('initialize cleans up orphaned schedules with no matching ManagedApp', () async {
      final orphan = ScheduleRule(
        id: 'orphan_rule',
        appId: 'missing_app_id',
        name: 'Orphan',
        mode: ScheduleMode.blockDuring,
        startTime: const TimeOfDayValue(hour: 9, minute: 0),
        endTime: const TimeOfDayValue(hour: 17, minute: 0),
        daysOfWeek: {1, 2, 3, 4, 5},
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      SharedPreferences.setMockInitialValues({
        'pref_managed_apps': jsonEncode([]),
        'pref_schedule_rules': jsonEncode([orphan.toJson()]),
      });
      final repo = ScheduleRepository(platformService: MockPlatformService());
      await repo.initialize();

      expect(repo.schedules, isEmpty);
    });

    test('saveRule throws NativeSyncException on sync failure and retry is idempotent', () async {
      SharedPreferences.setMockInitialValues({});
      final platform = MockPlatformService();
      final repo = ScheduleRepository(platformService: platform);
      await repo.initialize();
      platform.failSync = true;

      final app = ManagedApp(
        id: 'app_wa',
        packageName: 'com.whatsapp',
        displayName: 'WhatsApp',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final rule = ScheduleRule(
        id: 'stable_rule_id',
        appId: app.id,
        name: 'Work',
        mode: ScheduleMode.blockDuring,
        startTime: const TimeOfDayValue(hour: 9, minute: 0),
        endTime: const TimeOfDayValue(hour: 17, minute: 0),
        daysOfWeek: {1, 2, 3, 4, 5},
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await expectLater(
        () => repo.saveRule(rule, newApp: app),
        throwsA(isA<NativeSyncException>()),
      );

      // Retry with the same stable ID and newApp after sync recovers: no duplicate rule.
      platform.failSync = false;
      await repo.saveRule(rule, newApp: app);
      expect(repo.schedules.length, 1);
      expect(repo.schedules.single.id, 'stable_rule_id');
    });

    test('24-hour time format defaults to device locale and respects explicit override + Reset All', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = ScheduleRepository(
        platformService: MockPlatformService(),
        system24HourFormatProvider: () => true,
      );
      await repo.initialize();
      expect(repo.use24HourFormat, isTrue);

      await repo.setUse24HourFormat(false);
      expect(repo.use24HourFormat, isFalse);

      // Persists explicit override across reload.
      final reloaded = ScheduleRepository(
        platformService: MockPlatformService(),
        system24HourFormatProvider: () => true,
      );
      await reloaded.initialize();
      expect(reloaded.use24HourFormat, isFalse);

      // Reset All restores system locale default.
      await reloaded.resetAllData();
      expect(reloaded.use24HourFormat, isTrue);
    });
  });
}
