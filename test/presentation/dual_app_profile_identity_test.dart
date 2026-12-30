import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/backup_codec.dart';
import 'package:notification_handler/data/services/backup_inspection.dart';
import 'package:notification_handler/data/services/installed_apps_cache.dart';
import 'package:notification_handler/domain/models/bulk_apply.dart';
import 'package:notification_handler/domain/models/digest_window.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/rule_template.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/activity_screen.dart';
import 'package:notification_handler/presentation/screens/bulk_apply_screen.dart';
import 'package:notification_handler/presentation/screens/dashboard_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/selective_backup_dialogs.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DualIdentityPlatform extends Fake
    implements NotificationPlatformInterface {
  List<DiscoveredAppInfo> installedApps = const [
    DiscoveredAppInfo(packageName: 'com.example.chat', displayName: 'Chat'),
  ];
  Map<String, dynamic>? lastRestoreArgs;

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async =>
      installedApps;

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async => installedApps;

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
  }) async {}

  @override
  Future<Map<String, dynamic>> applyBackupSnapshot({
    required Map<String, dynamic> snapshot,
    required Set<String> activityPackages,
    required Set<String> categories,
    required bool activityReplace,
    required Set<String> insightsPackages,
    required bool insightsReplace,
  }) async {
    lastRestoreArgs = {
      'snapshot': snapshot,
      'activityPackages': activityPackages,
      'categories': categories,
      'activityReplace': activityReplace,
    };
    return {'events': 1, 'buckets': 0};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('com.notificationhandler/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late _DualIdentityPlatform platform;
  late ScheduleRepository repository;
  late List<Map<String, dynamic>> deleteHistoryCalls;
  late List<Map<String, dynamic>> openNotificationCalls;
  late List<Map<String, Object>> detectedClones;
  late bool openNotificationResult;
  late List<Map<String, dynamic>> activityEvents;
  late List<Map<String, dynamic>> digestWindows;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    InstalledAppsCache.instance.resetForTest();
    deleteHistoryCalls = [];
    openNotificationCalls = [];
    openNotificationResult = true;
    detectedClones = [
      {
        'packageName': 'com.example.chat',
        'userId': 10,
        'displayName': 'Chat (Dual)',
        'detectedAt': DateTime(2026).toIso8601String(),
      },
    ];
    activityEvents = [];
    digestWindows = [];

    messenger.setMockMethodCallHandler(bridge, (call) async {
      switch (call.method) {
        case 'deleteHistoryForApp':
          deleteHistoryCalls.add(
            Map<String, dynamic>.from(call.arguments as Map),
          );
          return null;
        case 'getDetectedDualApps':
          return jsonEncode(detectedClones);
        case 'getActivityLog':
          return jsonEncode(activityEvents);
        case 'getDigest':
          return jsonEncode(digestWindows);
        case 'openNotification':
          openNotificationCalls.add(
            Map<String, dynamic>.from(call.arguments as Map),
          );
          return openNotificationResult;
        case 'getAppIcons':
          return <String, dynamic>{};
      }
      return null;
    });

    platform = _DualIdentityPlatform();
    PlatformFactory.mockPlatformService = platform;
    repository = ScheduleRepository(platformService: platform);
    await repository.initialize();
  });

  tearDown(() {
    AppToast.hide();
    repository.dispose();
    PlatformFactory.mockPlatformService = null;
    messenger.setMockMethodCallHandler(bridge, null);
  });

  testWidgets('AUD-DATA-001: History deletion passes exact profile userId', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await repository.startHistoryOnly(
      packageName: 'com.example.chat',
      displayName: 'Chat',
      userId: 0,
    );
    await repository.startHistoryOnly(
      packageName: 'com.example.chat',
      displayName: 'Chat (Dual)',
      userId: 10,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) => AppToastHost(child: child!),
        home: DashboardScreen(repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('history-app-com.example.chat#10')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('history-action-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('history-delete-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(
      find.byKey(const ValueKey('history-app-com.example.chat')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('history-action-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('history-delete-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(deleteHistoryCalls, [
      {'packageName': 'com.example.chat', 'userId': 10},
      {'packageName': 'com.example.chat', 'userId': 0},
    ]);
  });

  testWidgets(
    'AUD-DATA-002: BulkApply targets Dual profile independently and shows detected clones',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final template = RuleTemplate(
        id: 'tpl_dual_test',
        name: 'Evening Focus',
        mode: ScheduleMode.blockDuring,
        startTime: const TimeOfDayValue(hour: 18, minute: 0),
        endTime: const TimeOfDayValue(hour: 22, minute: 0),
        daysOfWeek: const {1, 2, 3, 4, 5},
        createdAt: DateTime(2026),
      );
      await repository.saveRuleTemplate(template);
      await repository.startHistoryOnly(
        packageName: 'com.example.chat',
        displayName: 'Chat',
        userId: 0,
      );

      // Direct repository verification for clone targeting & undo.
      final previewClone = repository.previewBulkApply(
        [template],
        ['com.example.chat#10'],
      );
      expect(previewClone.toAdd, 1);
      expect(previewClone.skipped, 0);

      final cloneResult = await repository.applyTemplatesToApps(
        templates: [template],
        targets: const [
          BulkApplyTarget(
            packageName: 'com.example.chat',
            userId: 10,
            displayName: 'Chat (Dual)',
          ),
        ],
      );
      expect(cloneResult.apps.single.app.userId, 10);
      expect(cloneResult.apps.single.app.appKey, 'com.example.chat#10');
      expect(
        repository.historyApps.any((a) => a.userId == 0 && a.isHistoryOnly),
        isTrue,
      );
      expect(
        repository.getRulesForApp(
          repository.historyApps.singleWhere((a) => a.userId == 0).id,
        ),
        isEmpty,
      );

      await repository.removeBulkAppliedRules(
        cloneResult.apps.single.addedRules.map((r) => r.id),
        addedAppIds: {cloneResult.apps.single.app.id},
      );
      expect(
        repository.managedApps.where((a) => a.userId == 10),
        isEmpty,
      );

      // UI verification: unmanaged detected clone renders with its own profile key.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: BulkApplyScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey('bulk-rule-${template.id}')));
      await tester.tap(find.byKey(const ValueKey('bulk-next')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('bulk-app-com.example.chat')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bulk-app-com.example.chat#10')),
        findsOneWidget,
      );
      expect(find.textContaining('Profile 10'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('bulk-app-com.example.chat#10')),
      );
      await tester.tap(find.byKey(const ValueKey('bulk-next')));
      await tester.pumpAndSettle();
      expect(find.text('Chat (Dual) (Profile 10)'), findsOneWidget);
    },
  );

  testWidgets(
    'AUD-DATA-003: Legacy Activity ranges disable Replace and profile ranges remap safely',
    (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final legacyRaw = BackupCodec.encode({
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

      final legacyBackup = await repository.inspectBackupForImport(legacyRaw);
      expect(backupActivitySupportsReplace(legacyBackup.payload), isFalse);

      await expectLater(
        repository.importSelectiveBackup(
          legacyRaw,
          const BackupImportSelection(
            activityPackages: {'com.example.chat'},
            activityCategories: {'allowed'},
            activityMode: BackupDataMode.replace,
          ),
        ),
        throwsFormatException,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showBackupImportDialog(context, legacyBackup),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Allowed'));
      await tester.tap(find.text('Allowed'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('older backup cannot safely replace Activity'),
        findsOneWidget,
      );
      final replaceTile = tester.widget<RadioListTile<BackupDataMode>>(
        find.byKey(const ValueKey('backup-mode-activity-replace')),
      );
      expect(replaceTile.enabled, isFalse);

      // Modern backup with userId on ranges preserves and remaps profile ranges.
      final modernRaw = BackupCodec.encode({
        'version': 2,
        'managedApps': [
          ManagedApp(
            id: 'a0',
            packageName: 'com.example.chat',
            displayName: 'Chat',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ).toJson(),
          ManagedApp(
            id: 'a10',
            packageName: 'com.example.chat',
            displayName: 'Chat (Dual)',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
            userId: 10,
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
            {
              'packageName': 'com.example.chat',
              'userId': 10,
              'category': 'allowed',
              'startMs': now - 5000,
              'endMs': now - 1000,
            },
          ],
          'events': [
            {
              'id': 'ev0',
              'packageName': 'com.example.chat',
              'userId': 0,
              'appName': 'Chat',
              'timestampMs': now - 2000,
              'action': 'allowed',
              'historyOnly': false,
            },
            {
              'id': 'ev10',
              'packageName': 'com.example.chat',
              'userId': 10,
              'appName': 'Chat (Dual)',
              'timestampMs': now - 2000,
              'action': 'allowed',
              'historyOnly': false,
            },
          ],
          'windows': <Map<String, dynamic>>[],
        },
      });
      final modernBackup = await repository.inspectBackupForImport(modernRaw);
      expect(backupActivitySupportsReplace(modernBackup.payload), isTrue);
      await repository.importSelectiveBackup(
        modernRaw,
        const BackupImportSelection(
          activityPackages: {'com.example.chat#10'},
          activityCategories: {'allowed'},
          activityMode: BackupDataMode.replace,
        ),
      );
      expect(platform.lastRestoreArgs?['activityPackages'], {
        'com.example.chat#10',
      });
      expect(platform.lastRestoreArgs?['activityReplace'], isTrue);
    },
  );

  testWidgets(
    'AUD-ANDROID-002: Activity open passes userId and shows Dual unavailable toast',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now().millisecondsSinceEpoch;
      activityEvents = [
        {
          'id': '1',
          'packageName': 'com.example.chat',
          'userId': 10,
          'appName': 'Chat (Dual)',
          'title': 'Alex',
          'message': 'Ping',
          'timestampMs': now,
          'isBlocked': false,
          'isHistoryOnly': false,
          'notificationKey': 'dual-key',
          'activityRevision': 1,
          'hiddenSummaryVersions': <Map<String, dynamic>>[],
        },
      ];
      openNotificationResult = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (_, child) => AppToastHost(child: child!),
          home: ActivityScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Alex'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('activity-detail-open-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(openNotificationCalls.single, {
        'notificationKey': 'dual-key',
        'packageName': 'com.example.chat',
        'userId': 10,
      });
      expect(
        find.text(
          'Could not open this Dual app directly because the original notification is no longer active.',
        ),
        findsOneWidget,
      );

      final parsedWindow = DigestWindow.fromJson({
        'id': 1,
        'packageName': 'com.example.chat',
        'userId': 10,
        'appName': 'Chat (Dual)',
        'startMs': now - 5000,
        'endMs': now - 1000,
        'reviewed': false,
        'isPriority': false,
        'events': const <Map<String, dynamic>>[],
      });
      expect(parsedWindow.userId, 10);
    },
  );
}
