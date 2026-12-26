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
import 'package:notification_handler/presentation/screens/add_apps_screen.dart';
import 'package:notification_handler/presentation/screens/app_details_screen.dart';
import 'package:notification_handler/presentation/screens/schedule_editor_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Platform extends Fake implements NotificationPlatformInterface {
  @override
  Future<bool> isPlatformSupported() async => true;
  @override
  Future<bool> isNotificationAccessGranted() async => true;
  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async => const [
    DiscoveredAppInfo(packageName: 'com.chat', displayName: 'Chat'),
  ];
  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() =>
      getInstalledAppsLite();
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
  late ScheduleRepository repository;
  late List<Map<String, Object>> detected;
  late List<Object?> detectionArguments;
  late bool failDetection;

  Map<String, Object> clone(int userId) => {
    'packageName': 'com.chat',
    'userId': userId,
    'displayName': 'Chat (Dual)',
    'detectedAt': DateTime(2026).toIso8601String(),
  };

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    InstalledAppsCache.instance.resetForTest();
    final platform = _Platform();
    PlatformFactory.mockPlatformService = platform;
    repository = ScheduleRepository(platformService: platform);
    await repository.initialize();
    detected = [clone(999)];
    detectionArguments = [];
    failDetection = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'getDetectedDualApps') {
            detectionArguments.add(call.arguments);
            if (failDetection) throw PlatformException(code: 'UNAVAILABLE');
            return jsonEncode(detected);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, null);
    PlatformFactory.mockPlatformService = null;
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
  }

  Future<void> seedOriginalRule() async {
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

  testWidgets('a dismissed clone is independently configured from Add Apps', (
    tester,
  ) async {
    await seedOriginalRule();
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    expect(detectionArguments, contains(equals({'includeDismissed': true})));
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('Chat (Dual)'), findsOneWidget);
    expect(find.text('Manage'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dual-app-create')));
    await settle(tester);
    expect(find.byType(ScheduleEditorScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('schedule-save-fab')));
    await settle(tester);
    final cloneApp = repository.managedApps.singleWhere((a) => a.userId == 999);
    expect(repository.getRulesForApp('original').single.id, 'original-rule');
    expect(repository.getRulesForApp(cloneApp.id), hasLength(1));
    expect(
      tester.widget<AppDetailsScreen>(find.byType(AppDetailsScreen)).app.id,
      cloneApp.id,
    );
  });

  testWidgets('History selection and promotion are profile specific', (
    tester,
  ) async {
    await seedOriginalRule();
    await tester.pumpWidget(
      MaterialApp(
        home: AddAppsScreen(repository: repository, historyManagement: true),
      ),
    );
    await settle(tester);
    expect(find.text('Using rules'), findsOneWidget);
    expect(find.byKey(const ValueKey('history-toggle-com.chat')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('history-toggle-com.chat#999')));
    await settle(tester);
    final history = repository.historyApps.single;
    expect(history.userId, 999);
    expect(repository.managedApps.single.id, 'original');
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dual-app-apply')));
    await settle(tester);
    expect(repository.historyApps, isEmpty);
    expect(repository.getRulesForApp(history.id), hasLength(1));
    expect(
      repository.getRulesForApp(history.id).single.id,
      isNot('original-rule'),
    );
    expect(repository.getRulesForApp('original').single.id, 'original-rule');
  });

  testWidgets(
    'copy creates independent rules and cancel leaves clone unchanged',
    (tester) async {
      await seedOriginalRule();
      await tester.pumpWidget(
        MaterialApp(home: AddAppsScreen(repository: repository)),
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('dual-app-cancel')));
      await settle(tester);
      expect(repository.allManagedApps.where((a) => a.userId == 999), isEmpty);
      await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('dual-app-apply')));
      await settle(tester);
      final cloneApp = repository.managedApps.singleWhere(
        (a) => a.userId == 999,
      );
      final copied = repository.getRulesForApp(cloneApp.id).single;
      expect(copied.id, isNot('original-rule'));
      expect(copied.mode, ScheduleMode.allDayBlock);
      expect(repository.getRulesForApp('original').single.id, 'original-rule');
    },
  );

  testWidgets('without original rules Add opens the editor directly', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsNothing);
    expect(find.byType(ScheduleEditorScreen), findsOneWidget);
  });

  testWidgets('a History-only original opens the editor directly', (
    tester,
  ) async {
    await repository.startHistoryOnly(
      packageName: 'com.chat',
      displayName: 'Chat',
    );
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
    await settle(tester);
    expect(find.byKey(const ValueKey('dual-app-sheet')), findsNothing);
    expect(find.byType(ScheduleEditorScreen), findsOneWidget);
  });

  testWidgets('changed original rules are not copied from a stale preview', (
    tester,
  ) async {
    await seedOriginalRule();
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
    await settle(tester);
    await repository.saveRule(
      repository.schedules.single.copyWith(name: 'Changed'),
    );
    await tester.tap(find.byKey(const ValueKey('dual-app-apply')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(repository.allManagedApps.where((a) => a.userId == 999), isEmpty);
    expect(
      find.text('Could not update this app. Please try again.'),
      findsOneWidget,
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
    await settle(tester);
    expect(find.text('Changed'), findsOneWidget);
  });

  testWidgets('a preview opened before Reset All cannot copy rules', (
    tester,
  ) async {
    await seedOriginalRule();
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.chat#999')));
    await settle(tester);
    await repository.resetAllData();
    await seedOriginalRule();
    await tester.tap(find.byKey(const ValueKey('dual-app-apply')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(repository.allManagedApps.where((a) => a.userId == 999), isEmpty);
    expect(
      find.text('Could not update this app. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets('clone discovery refreshes while the picker remains open', (
    tester,
  ) async {
    detected.clear();
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    expect(find.text('Chat (Dual)'), findsNothing);
    detected.addAll([clone(999), clone(998)]);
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
    expect(find.text('Chat (Dual)'), findsNWidgets(2));
    expect(find.textContaining('Profile 999'), findsOneWidget);
    expect(find.textContaining('Profile 998'), findsOneWidget);
  });

  testWidgets('a configured clone remains available when a scan omits it', (
    tester,
  ) async {
    await seedOriginalRule();
    final original = repository.managedApps.single;
    final configured = original.copyWith(
      id: 'clone',
      userId: 999,
      displayName: 'Chat (Dual)',
    );
    await repository.saveRule(
      repository.schedules.single.copyWith(id: 'clone-rule', appId: 'clone'),
      newApp: configured,
    );
    detected.clear();
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    expect(find.text('Chat (Dual)'), findsOneWidget);
    expect(find.text('Manage'), findsNWidgets(2));
    expect(repository.getRulesForApp('clone').single.id, 'clone-rule');
  });

  testWidgets('clone discovery failures preserve results and offer retry', (
    tester,
  ) async {
    failDetection = true;
    await tester.pumpWidget(
      MaterialApp(home: AddAppsScreen(repository: repository)),
    );
    await settle(tester);
    expect(find.byKey(const ValueKey('clone-load-error')), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('Chat (Dual)'), findsNothing);

    failDetection = false;
    await tester.tap(find.byKey(const ValueKey('clone-load-retry')));
    await settle(tester);
    expect(find.byKey(const ValueKey('clone-load-error')), findsNothing);
    expect(find.text('Chat (Dual)'), findsOneWidget);

    failDetection = true;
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
    expect(find.byKey(const ValueKey('clone-load-error')), findsOneWidget);
    expect(find.text('Chat (Dual)'), findsOneWidget);
    failDetection = false;
    await tester.tap(find.byKey(const ValueKey('clone-load-retry')));
    await settle(tester);
    expect(find.byKey(const ValueKey('clone-load-error')), findsNothing);
    expect(find.text('Chat (Dual)'), findsOneWidget);
  });
}
