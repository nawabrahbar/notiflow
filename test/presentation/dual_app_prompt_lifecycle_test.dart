import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/installed_apps_cache.dart';
import 'package:notification_handler/domain/models/dual_app_detection.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/main_navigation_shell.dart';
import 'package:notification_handler/presentation/widgets/whats_new_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Platform extends Fake implements NotificationPlatformInterface {
  @override
  Future<bool> isPlatformSupported() async => true;
  @override
  Future<bool> isNotificationAccessGranted() async => true;
  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async => [];
  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async => [];
  @override
  Future<Map<String, Uint8List>> getAppIcons(List<String> packageNames) async =>
      {};
  @override
  Future<Map<String, bool>> getInstalledStatus(
    List<String> packageNames,
  ) async => {for (final package in packageNames) package: true};
  @override
  Future<PackageChanges?> getChangedPackages(int sequenceNumber) async => null;
  @override
  Future<void> syncSchedules({
    required List<ManagedApp> managedApps,
    required List<ScheduleRule> schedules,
    required List<TemporaryOverride> overrides,
    bool unmanagedAppsUntouched = true,
    bool vipEmergencyBypass = true,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('com.notificationhandler/bridge');
  const updates = MethodChannel('com.notificationhandler/app_updates');
  const states = MethodChannel('com.notificationhandler/app_update_states');
  late _Platform platform;
  late ScheduleRepository repository;
  late List<Map<String, Object>> detected;
  late Set<String> dismissed;
  late Map<String, int> promptCounts;
  Completer<String?>? pendingDetection;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({whatsNewSeenVersionKey: '1.6.3'});
    platform = _Platform();
    PlatformFactory.mockPlatformService = platform;
    InstalledAppsCache.instance.resetForTest();
    repository = ScheduleRepository(platformService: platform);
    await repository.initialize();
    detected = [];
    dismissed = {};
    promptCounts = {};
    pendingDetection = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      switch (call.method) {
        case 'getAppVersion':
          return {'version': '1.6.3', 'buildNumber': '13'};
        case 'requestNotificationPermissionOnStartup':
          return true;
        case 'consumePendingDigestOpen':
        case 'consumePendingInsightsOpen':
          return false;
        case 'getDetectedDualApps':
          if (pendingDetection != null) return pendingDetection!.future;
          return jsonEncode(
            detected
                .where(
                  (item) => !dismissed.contains(
                    '${item['packageName']}#${item['userId']}',
                  ) &&
                      (promptCounts['${item['packageName']}#${item['userId']}'] ?? 0) < 3,
                )
                .toList(),
          );
        case 'claimDualAppPrompt':
          final key = (call.arguments as Map)['appKey'] as String;
          final count = promptCounts[key] ?? 0;
          if (count >= 3 || dismissed.contains(key)) return false;
          promptCounts[key] = count + 1;
          return true;
        case 'releaseDualAppPrompt':
          final key = (call.arguments as Map)['appKey'] as String;
          promptCounts[key] = (promptCounts[key] ?? 1) - 1;
          return false;
        default:
          return null;
      }
    });
    messenger.setMockMethodCallHandler(updates, (_) async => null);
    messenger.setMockMethodCallHandler(states, (_) async => null);
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bridge, null);
    messenger.setMockMethodCallHandler(updates, null);
    messenger.setMockMethodCallHandler(states, null);
    PlatformFactory.mockPlatformService = null;
  });

  Future<void> seedOriginal() async {
    final now = DateTime(2026);
    final app = ManagedApp(
      id: 'original',
      packageName: 'com.chat',
      displayName: 'Chat',
      createdAt: now,
      updatedAt: now,
    );
    await repository.saveRule(
      ScheduleRule(
        id: 'original-rule',
        appId: app.id,
        mode: ScheduleMode.allDayBlock,
        startTime: const TimeOfDayValue(hour: 0, minute: 0),
        endTime: const TimeOfDayValue(hour: 23, minute: 59),
        daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
        createdAt: now,
        updatedAt: now,
      ),
      newApp: app,
    );
  }

  Map<String, Object> clone(int userId) => {
    'packageName': 'com.chat',
    'userId': userId,
    'displayName': 'Chat clone $userId',
    'detectedAt': DateTime(2026).toIso8601String(),
  };

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
  }

  Future<void> resume(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
  }

  testWidgets('a clone is prompted at most three times on later foregrounds', (
    tester,
  ) async {
    await seedOriginal();
    await tester.pumpWidget(
      MaterialApp(home: MainNavigationShell(repository: repository)),
    );
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsNothing);

    detected.add(clone(999));
    await resume(tester);
    expect(find.textContaining('Chat clone 999'), findsWidgets);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsNothing);
    expect(promptCounts['com.chat#999'], 1);

    await resume(tester);
    expect(find.textContaining('Chat clone 999'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
    await settle(tester);
    await resume(tester);
    expect(find.textContaining('Chat clone 999'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
    await settle(tester);
    expect(promptCounts['com.chat#999'], 3);
    await resume(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsNothing);
  });

  testWidgets(
    'concurrent checks and an already configured clone do not overwrite rules',
    (tester) async {
      await seedOriginal();
      await tester.pumpWidget(
        MaterialApp(home: MainNavigationShell(repository: repository)),
      );
      await settle(tester);
      pendingDetection = Completer<String?>();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      pendingDetection!.complete(jsonEncode([clone(999)]));
      await settle(tester);
      expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);

      final original = repository.managedApps.single;
      final configured = original.copyWith(id: 'configured', userId: 999);
      await repository.saveRule(
        repository.schedules.single.copyWith(
          id: 'custom-rule',
          appId: configured.id,
        ),
        newApp: configured,
      );
      await tester.tap(find.byKey(const ValueKey('dual-app-apply')));
      await settle(tester);
      expect(repository.getRulesForApp(configured.id).single.id, 'custom-rule');
      expect(
        repository.managedApps.where((a) => a.userId == 999),
        hasLength(1),
      );
    },
  );

  testWidgets('a newly detected unconfigured clone is shown above another page', (
    tester,
  ) async {
    final key = GlobalKey<MainNavigationShellState>();
    await tester.pumpWidget(
      MaterialApp(home: MainNavigationShell(key: key, repository: repository)),
    );
    await settle(tester);
    Navigator.of(key.currentContext!).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Another page')),
      ),
    );
    await settle(tester);
    detected.add(clone(999));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    await messenger.handlePlatformMessage(
      bridge.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onDualAppsChanged'),
      ),
      (_) {},
    );
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);
    expect(find.textContaining('A cloned app was detected:'), findsOneWidget);
    expect(find.byKey(const ValueKey('dual-app-apply')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
    await settle(tester);
    expect(find.text('Another page'), findsOneWidget);
  });

  testWidgets(
    'other tabs skip configured clones and retry dismissed sheets on resume',
    (tester) async {
      await seedOriginal();
      final original = repository.managedApps.single;
      final configured = original.copyWith(id: 'configured', userId: 999);
      await repository.saveRule(
        repository.schedules.single.copyWith(
          id: 'custom-rule',
          appId: configured.id,
        ),
        newApp: configured,
      );
      detected.addAll([clone(999), clone(998)]);
      final key = GlobalKey<MainNavigationShellState>();
      await tester.pumpWidget(
        MaterialApp(
          home: MainNavigationShell(
            key: key,
            repository: repository,
            initialIndex: MainNavigationShell.settingsTab,
          ),
        ),
      );
      await settle(tester);
      expect(find.textContaining('Chat clone 998'), findsWidgets);
      Navigator.of(tester.element(find.byKey(const ValueKey('dual-app-sheet'))))
          .pop();
      await settle(tester);
      await resume(tester);
      expect(find.textContaining('Chat clone 998'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
      await settle(tester);
      expect(repository.getRulesForApp(configured.id).single.id, 'custom-rule');
    },
  );

  testWidgets('history list distinguishes original and clone keys', (
    tester,
  ) async {
    await repository.startHistoryOnly(
      packageName: 'com.chat',
      displayName: 'Chat',
    );
    await repository.applyRulesToDualApp(
      dualApp: DetectedDualApp.fromJson(clone(999)),
      originalApp: repository.historyApps.single,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigationShell(
          repository: repository,
          initialIndex: MainNavigationShell.rulesTab,
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('History').last);
    await settle(tester);
    expect(find.byKey(const ValueKey('history-app-com.chat')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('history-app-com.chat#999')),
      findsOneWidget,
    );
  });

  testWidgets('Reset All clears in-memory clone prompt suppression', (
    tester,
  ) async {
    await seedOriginal();
    detected.add(clone(999));
    final key = GlobalKey<MainNavigationShellState>();
    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigationShell(key: key, repository: repository),
      ),
    );
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
    await settle(tester);
    expect(promptCounts['com.chat#999'], 1);

    // The Settings reset clears native detection before resetting the repository.
    detected.clear();
    dismissed.clear();
    promptCounts.clear();
    await repository.resetAllData();
    await seedOriginal();
    detected.add(clone(999));
    key.currentState!.switchTab(MainNavigationShell.dashboardTab);
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
    await settle(tester);
  });

  testWidgets('a pre-reset detection result cannot open a stale sheet', (
    tester,
  ) async {
    await seedOriginal();
    await tester.pumpWidget(
      MaterialApp(home: MainNavigationShell(repository: repository)),
    );
    await settle(tester);
    pendingDetection = Completer<String?>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    await repository.resetAllData();
    await seedOriginal();
    pendingDetection!.complete(jsonEncode([clone(999)]));
    pendingDetection = null;
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsNothing);
    detected.add(clone(999));
    await resume(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
    await settle(tester);
  });
}
