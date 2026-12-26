import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/installed_apps_cache.dart';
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
  testWidgets('clone discovery and resume never interrupt another page', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({whatsNewSeenVersionKey: '1.6.3'});
    InstalledAppsCache.instance.resetForTest();
    final platform = _Platform();
    PlatformFactory.mockPlatformService = platform;
    final repository = ScheduleRepository(platformService: platform);
    await repository.initialize();
    const bridge = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var claims = 0;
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
          return jsonEncode([
            {
              'packageName': 'com.chat',
              'userId': 999,
              'displayName': 'Chat (Dual)',
              'detectedAt': DateTime(2026).toIso8601String(),
            },
          ]);
        case 'claimDualAppPrompt':
          claims++;
          return true;
        default:
          return null;
      }
    });
    const updates = MethodChannel('com.notificationhandler/app_updates');
    const states = MethodChannel('com.notificationhandler/app_update_states');
    messenger.setMockMethodCallHandler(updates, (_) async => null);
    messenger.setMockMethodCallHandler(states, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(bridge, null);
      messenger.setMockMethodCallHandler(updates, null);
      messenger.setMockMethodCallHandler(states, null);
      PlatformFactory.mockPlatformService = null;
    });
    final now = DateTime(2026);
    final original = ManagedApp(
      id: 'original',
      packageName: 'com.chat',
      displayName: 'Chat',
      createdAt: now,
      updatedAt: now,
    );
    await repository.saveRule(
      ScheduleRule(
        id: 'rule',
        appId: original.id,
        mode: ScheduleMode.allDayBlock,
        startTime: const TimeOfDayValue(hour: 0, minute: 0),
        endTime: const TimeOfDayValue(hour: 23, minute: 59),
        daysOfWeek: {1, 2, 3, 4, 5, 6, 7},
        createdAt: now,
        updatedAt: now,
      ),
      newApp: original,
    );
    final key = GlobalKey<MainNavigationShellState>();
    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigationShell(key: key, repository: repository),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
    Navigator.of(key.currentContext!).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Another page')),
      ),
    );
    await tester.pumpAndSettle();
    await messenger.handlePlatformMessage(
      bridge.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onDualAppsChanged'),
      ),
      (_) {},
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Another page'), findsOneWidget);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsNothing);
    expect(claims, 0);
  });
}
