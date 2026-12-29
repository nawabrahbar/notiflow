import 'package:flutter/services.dart';

import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAnimatedOpacity;
import 'package:notification_handler/data/services/installed_apps_cache.dart';
import 'package:notification_handler/data/services/backup_inspection.dart';
import 'package:notification_handler/data/services/backup_codec.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/app_rating_controller.dart';
import 'package:notification_handler/domain/models/bulk_apply.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/rule_template.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/android_notification_platform.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/dashboard_screen.dart';
import 'package:notification_handler/presentation/screens/import_rules_screen.dart';
import 'package:notification_handler/presentation/screens/main_navigation_shell.dart';
import 'package:notification_handler/presentation/screens/insights_screen.dart';
import 'package:notification_handler/presentation/screens/onboarding_screen.dart';
import 'package:notification_handler/presentation/screens/activity_screen.dart';
import 'package:notification_handler/presentation/screens/add_apps_screen.dart';
import 'package:notification_handler/presentation/screens/bulk_apply_screen.dart';
import 'package:notification_handler/presentation/screens/permission_screen.dart';
import 'package:notification_handler/presentation/screens/settings_screen.dart';
import 'package:notification_handler/presentation/screens/app_details_screen.dart';
import 'package:notification_handler/presentation/screens/schedule_editor_screen.dart';
import 'package:notification_handler/domain/models/import_report.dart';
import 'package:notification_handler/presentation/theme/app_page_route.dart';
import 'package:notification_handler/presentation/widgets/app_icon_avatar.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:notification_handler/presentation/widgets/import_summary_sheet.dart';
import 'package:notification_handler/presentation/widgets/import_app_row.dart';
import 'package:notification_handler/presentation/widgets/quick_mute_card.dart';
import 'package:notification_handler/presentation/widgets/selective_backup_dialogs.dart';
import 'package:notification_handler/presentation/widgets/stitch_header.dart';
import 'package:notification_handler/presentation/widgets/stitch_switch.dart';
import 'package:notification_handler/presentation/widgets/whats_new_sheet.dart';
import 'package:notification_handler/presentation/widgets/move_apps_sheet.dart';
import 'package:notification_handler/presentation/widgets/frosted_search_bar.dart';
import 'package:notification_handler/presentation/widgets/app_icon_fallback.dart';
import 'package:notification_handler/presentation/widgets/frosted_search_list_fade.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/theme/presentation_motion.dart';
import 'package:notification_handler/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockPlatformService implements NotificationPlatformInterface {
  bool permissionGranted = true;
  List<DiscoveredAppInfo> installedApps = [];

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => permissionGranted;

  @override
  Future<void> openNotificationAccessSettings() async {}

  @override
  Future<void> openAppDetailsSettings() async {}

  Completer<void>? installedAppsGate;

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async {
    await installedAppsGate?.future;
    return installedApps;
  }

  /// Packages reported as not installed by [getInstalledStatus].
  Set<String> uninstalledPackages = {};

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async {
    await installedAppsGate?.future;
    return [
      for (final a in installedApps)
        DiscoveredAppInfo(
          packageName: a.packageName,
          displayName: a.displayName,
          isSystemApp: a.isSystemApp,
          androidCategory: a.androidCategory,
        ),
    ];
  }

  @override
  Future<Map<String, Uint8List>> getAppIcons(List<String> packageNames) async {
    iconRequests++;
    iconBatches.add(List.of(packageNames));
    await iconsGate?.future;
    return {
      for (final a in installedApps)
        if (packageNames.contains(a.packageName) && a.iconBytes != null)
          a.packageName: a.iconBytes!,
    };
  }

  @override
  Future<Map<String, bool>> getInstalledStatus(
    List<String> packageNames,
  ) async => {
    for (final p in packageNames) p: !uninstalledPackages.contains(p),
  };

  /// Simulated package-change counter and the packages changed since 0.
  int changeSequence = 0;
  List<String> changedPackages = [];
  int iconRequests = 0;
  final List<List<String>> iconBatches = [];
  Completer<void>? iconsGate;
  Completer<void>? syncSchedulesGate;
  Map<String, dynamic> backupRestoreResult = {'events': 0, 'buckets': 0};
  bool failBackupRestore = false;

  @override
  Future<PackageChanges?> getChangedPackages(int sequenceNumber) async =>
      PackageChanges(
        sequenceNumber: changeSequence,
        packageNames: sequenceNumber < changeSequence
            ? changedPackages
            : const [],
      );

  @override
  Future<void> syncSchedules({
    required List<ManagedApp> managedApps,
    required List<ScheduleRule> schedules,
    required List<TemporaryOverride> overrides,
    bool unmanagedAppsUntouched = true,
    bool vipEmergencyBypass = true,
  }) async {
    await syncSchedulesGate?.future;
  }

  @override
  Future<String?> exportBackupFile({
    required String fileName,
    required String content,
  }) async => null;

  Completer<String?>? backupPicker;

  @override
  Future<String?> pickBackupFile() =>
      backupPicker?.future ?? Future.value(null);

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
    if (failBackupRestore) throw StateError('Restore failed');
    return backupRestoreResult;
  }
}

class FailingCategoryRepository extends ScheduleRepository {
  FailingCategoryRepository({required super.platformService});

  @override
  Future<void> moveAppsToCategory(Set<String> packages, String category) async {
    throw StateError('Storage unavailable');
  }
}

Future<void> flushFontsAndSettle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await GoogleFonts.pendingFonts();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pumpAndSettle();
}

/// Steps the clock without settling: a live toast's countdown keeps
/// animating, so pumpAndSettle would run it to the end.
Future<void> pumpFor(WidgetTester tester, Duration total) async {
  const step = Duration(milliseconds: 50);
  for (var t = Duration.zero; t < total; t += step) {
    await tester.pump(step);
  }
}

void mockEmptyActivityBridge() {
  const channel = MethodChannel('com.notificationhandler/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'getActivityLog' || call.method == 'getDigest') {
      return '[]';
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void expectHeaderHasNoThemeControls() {
  for (final label in ['Light', 'Dark', 'System']) {
    expect(
      find.descendant(of: find.byType(StitchHeader), matching: find.text(label)),
      findsNothing,
    );
  }
}

Future<void> openSettingsCategory(
  WidgetTester tester,
  String categoryKey,
) async {
  final finder = find.byKey(ValueKey(categoryKey));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await flushFontsAndSettle(tester);
}

void main() {
  test('App icon fallback preserves context-specific matching', () {
    expect(appIconFallback('Chat Mail'), Icons.chat_bubble_rounded);
    expect(appIconFallback('Signal'), Icons.widgets_rounded);
    expect(
      appIconFallback('Signal', context: AppIconContext.activity),
      Icons.chat_bubble_rounded,
    );
    expect(
      appIconFallback('Discord', context: AppIconContext.activity),
      Icons.workspaces_rounded,
    );
    expect(
      appIconFallback('Phone', context: AppIconContext.activity),
      Icons.call_rounded,
    );
    expect(appIconFallback('Twitter'), Icons.tag_rounded);
    expect(
      appIconFallback('Twitter', context: AppIconContext.activity),
      Icons.notifications_paused_rounded,
    );
    expect(
      appIconFallback('Unknown', context: AppIconContext.details),
      Icons.apps_rounded,
    );
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockPlatformService mockPlatform;
  late ScheduleRepository repository;

  for (final updateLayout in [
    (size: const Size(390, 844), mode: ThemeMode.light),
    (size: const Size(390, 844), mode: ThemeMode.dark),
    (size: const Size(1024, 1100), mode: ThemeMode.light),
    (size: const Size(1024, 1100), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Automatic update waits for startup and supports a flexible update: $updateLayout',
      (tester) async {
        tester.view.physicalSize = updateLayout.size;
        tester.view.devicePixelRatio = 1;
        const bridge = MethodChannel('com.notificationhandler/bridge');
        const updates = MethodChannel('com.notificationhandler/app_updates');
        const states = MethodChannel(
          'com.notificationhandler/app_update_states',
        );
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final permission = Completer<bool>();
        var checks = 0;
        var starts = 0;
        var completions = 0;
        var installStatus = 0;
        messenger.setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'getAppVersion') {
            return {'version': '1.6.3', 'buildNumber': '13'};
          }
          if (call.method == 'requestNotificationPermissionOnStartup') {
            return permission.future;
          }
          if (call.method == 'consumePendingDigestOpen') return false;
          return null;
        });
        messenger.setMockMethodCallHandler(states, (_) async => null);
        messenger.setMockMethodCallHandler(updates, (call) async {
          switch (call.method) {
            case 'checkForUpdate':
              checks++;
              return {
                'updateAvailability': 2,
                'immediateAllowed': true,
                'flexibleAllowed': true,
                'availableVersionCode': 14,
                'installStatus': installStatus,
                'packageName': 'com.notificationhandler.notification_handler',
                'clientVersionStalenessDays': 2,
                'updatePriority': 5,
              };
            case 'startFlexibleUpdate':
              starts++;
              return null;
            case 'completeFlexibleUpdate':
              completions++;
              return null;
            default:
              fail('Unexpected update method: ${call.method}');
          }
        });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(bridge, null);
          messenger.setMockMethodCallHandler(updates, null);
          messenger.setMockMethodCallHandler(states, null);
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: updateLayout.mode,
            home: MainNavigationShell(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        expect(checks, 0);
        permission.complete(false);
        await flushFontsAndSettle(tester);
        expect(find.byKey(const ValueKey('whats-new-sheet')), findsOneWidget);
        expect(checks, 0);
        await tester.tap(find.byKey(const ValueKey('whats-new-close')));
        await flushFontsAndSettle(tester);
        expect(checks, 1);
        expect(find.text('Update available'), findsOneWidget);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await flushFontsAndSettle(tester);
        expect(checks, 1);
        await tester.tap(find.text('Update'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(starts, 1);
        expect(find.text('Downloading update'), findsOneWidget);
        expect(find.text('Restart to update'), findsNothing);
        installStatus = 11;
        await messenger.handlePlatformMessage(
          states.name,
          const StandardMethodCodec().encodeSuccessEnvelope(installStatus),
          (_) {},
        );
        await flushFontsAndSettle(tester);
        expect(find.text('Update ready'), findsOneWidget);
        await tester.tap(find.text('Restart to update'));
        await tester.pump();
        expect(completions, 1);
        expect(find.text('Installing update'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final scenario in [
    (size: const Size(360, 800), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(360, 800), mode: ThemeMode.dark, scale: 2.0),
    (size: const Size(800, 1200), mode: ThemeMode.light, scale: 2.0),
    (size: const Size(800, 1200), mode: ThemeMode.dark, scale: 1.0),
    (size: const Size(1024, 1100), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(1024, 1100), mode: ThemeMode.dark, scale: 2.0),
  ]) {
    testWidgets('Category heading and list alignment: $scenario', (tester) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      mockPlatform.installedApps = const [
        DiscoveredAppInfo(packageName: 'example.chat', displayName: 'Chat'),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: scenario.mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scenario.scale),
          ),
          child: child!,
        ),
        home: AddAppsScreen(repository: repository),
      ));
      await flushFontsAndSettle(tester);
      final heading = find.byKey(const ValueKey('discovered-apps-heading'));
      final list = find.byKey(const ValueKey('discovered-apps-list'));
      final headingTop = tester.getTopLeft(heading).dy;
      final listTop = tester.getTopLeft(list).dy;
      final appTop = tester.getTopLeft(find.text('Chat')).dy;
      expect(find.byKey(const ValueKey('move-apps-open')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('app-category-messaging')));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(heading).dy, headingTop);
      expect(tester.getTopLeft(list).dy, listTop);
      expect(tester.getTopLeft(find.text('Chat')).dy, appTop);
      final action = find.byKey(const ValueKey('move-apps-open'));
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      await tester.tapAt(tester.getBottomLeft(action) + const Offset(10, -2));
      await tester.pumpAndSettle();
      expect(find.text('Move apps to Messaging'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets("What's New links relevant current and previous highlights", (
    tester,
  ) async {
    WhatsNewDestination? destination;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                destination = await showWhatsNewSheet(
                  context,
                  version: '1.6.11',
                );
              },
              child: const Text('Open release notes'),
            ),
          ),
        ),
      ),
    );
    for (final scenario in [
      (
        title: 'VIP People',
        destination: WhatsNewDestination.notificationsSettings,
        previous: false,
      ),
      (
        title: 'Custom app categories',
        destination: WhatsNewDestination.appCategories,
        previous: false,
      ),
      (
        title: 'Sensitive content controls',
        destination: WhatsNewDestination.privacySettings,
        previous: false,
      ),
      (
        title: 'More flexible backups',
        destination: WhatsNewDestination.backupSettings,
        previous: false,
      ),
      (
        title: 'Dual Apps & exact-open',
        destination: WhatsNewDestination.rules,
        previous: false,
      ),
      (
        title: 'Privacy information in Settings',
        destination: WhatsNewDestination.privacySettings,
        previous: false,
      ),
      (
        title: 'Clearer weekly comparison',
        destination: WhatsNewDestination.insights,
        previous: false,
      ),
      (
        title: 'Customizable Daily Catch-up Summary',
        destination: WhatsNewDestination.notificationsSettings,
        previous: true,
      ),
      (
        title: 'Sunday Insights Summary',
        destination: WhatsNewDestination.notificationsSettings,
        previous: true,
      ),
      (
        title: 'Clearer summary controls',
        destination: WhatsNewDestination.notificationsSettings,
        previous: true,
      ),
      (
        title: 'Categorized Settings',
        destination: WhatsNewDestination.settings,
        previous: true,
      ),
      (
        title: 'Saved Rules & Rate Notiflow',
        destination: WhatsNewDestination.savedRules,
        previous: true,
      ),
      (
        title: 'Clear active Digest entries',
        destination: WhatsNewDestination.digest,
        previous: true,
      ),
      (
        title: 'Follow Notiflow',
        destination: WhatsNewDestination.settings,
        previous: true,
      ),
    ]) {
      destination = null;
      await tester.tap(find.text('Open release notes'));
      await flushFontsAndSettle(tester);
      if (scenario.previous) {
        final previous = find.byKey(const ValueKey('whats-new-previous'));
        await tester.ensureVisible(previous);
        await tester.tap(previous);
        await flushFontsAndSettle(tester);
      }
      final item = find.ancestor(
        of: find.text(scenario.title),
        matching: find.byType(Row),
      ).first;
      final action = find.descendant(
        of: item,
        matching: find.byType(TextButton),
      );
      expect(action, findsOneWidget, reason: scenario.title);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await flushFontsAndSettle(tester);
      expect(destination, scenario.destination, reason: scenario.title);
    }
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (size: const Size(390, 844), standalone: false, viaSettings: false),
    (size: const Size(390, 844), standalone: false, viaSettings: true),
    (size: const Size(390, 844), standalone: true, viaSettings: true),
    (size: const Size(1024, 1100), standalone: true, viaSettings: true),
  ]) {
    testWidgets("What's New opens a Settings category: $scenario", (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getAppVersion') {
          return {'version': '1.6.11', 'buildNumber': '21'};
        }
        if (call.method == 'consumePendingDigestOpen') return false;
        if (call.method == 'getActivityLog' || call.method == 'getDigest') {
          return '[]';
        }
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: scenario.standalone
              ? SettingsScreen(repository: repository)
              : MainNavigationShell(
                  repository: repository,
                  initialIndex: scenario.viaSettings
                      ? MainNavigationShell.settingsTab
                      : MainNavigationShell.dashboardTab,
                ),
        ),
      );
      await flushFontsAndSettle(tester);
      if (scenario.viaSettings) {
        await openSettingsCategory(tester, 'settings-category-about');
        await tester.tap(find.byKey(const ValueKey('settings-whats-new')));
        await flushFontsAndSettle(tester);
      }
      final item = find.ancestor(
        of: find.text('Custom app categories'),
        matching: find.byType(Row),
      ).first;
      final action = find.descendant(
        of: item,
        matching: find.byType(TextButton),
      );
      await tester.ensureVisible(action);
      await tester.tap(action);
      await flushFontsAndSettle(tester);
      final settings = tester.widget<SettingsScreen>(
        find.byType(SettingsScreen).last,
      );
      expect(settings.initialCategory, SettingsCategory.appCategories);
      expect(settings.openInitialCategory, isTrue);
      expect(find.text('App Categories'), findsWidgets);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    (standalone: false, version: '1.6.11'),
    (standalone: true, version: '1.6.10'),
  ]) {
    testWidgets("What's New opens Weekly Insights: $scenario", (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getAppVersion') {
          return {'version': scenario.version, 'buildNumber': '21'};
        }
        if (call.method == 'consumePendingDigestOpen' ||
            call.method == 'consumePendingInsightsOpen') {
          return false;
        }
        if (call.method == 'getActivityLog' || call.method == 'getDigest') {
          return '[]';
        }
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: scenario.standalone
              ? SettingsScreen(repository: repository)
              : MainNavigationShell(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      if (scenario.standalone) {
        await openSettingsCategory(tester, 'settings-category-about');
        await tester.tap(find.byKey(const ValueKey('settings-whats-new')));
        await flushFontsAndSettle(tester);
      }
      final item = find.ancestor(
        of: find.text('Clearer weekly comparison'),
        matching: find.byType(Row),
      ).first;
      final action = find.descendant(
        of: item,
        matching: find.text('Open Weekly Insights'),
      );
      await tester.ensureVisible(action);
      await tester.tap(action);
      await flushFontsAndSettle(tester);
      expect(find.byType(InsightsScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    (size: const Size(390, 844), scale: 1.0),
    (size: const Size(1024, 1100), scale: 1.0),
    (size: const Size(390, 844), scale: 2.0),
  ]) {
    testWidgets(
      'Insights reports counts and Settings can pause and clear collection ($scenario)',
      (tester) async {
        final size = scenario.size;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final now = DateTime.now();
        var enabled = true;
        var cleared = false;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getInsights':
              return jsonEncode({
                'enabled': enabled,
                'coverage': [
                  {
                    'startMs': now
                        .subtract(const Duration(days: 20))
                        .millisecondsSinceEpoch,
                  },
                ],
                'buckets': cleared
                    ? []
                    : [
                        {
                          'packageName': 'com.chat',
                          'appName': 'Chat',
                          'hourMs': now
                              .subtract(const Duration(hours: 1))
                              .millisecondsSinceEpoch,
                          'allowed': 2,
                          'silenced': 3,
                        },
                      ],
              });
            case 'setInsightsEnabled':
              enabled = (call.arguments as Map)['enabled'] as bool;
              return null;
            case 'clearInsights':
              cleared = true;
              return null;
            default:
              return null;
          }
        });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(channel, null);
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scenario.scale)),
              child: child!,
            ),
            home: const InsightsScreen(),
          ),
        );
        await flushFontsAndSettle(tester);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('insights-metric-recorded')),
            matching: find.text('5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('insights-metric-silenced')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Recorded includes allowed and silenced'),
          findsOneWidget,
        );
        expect(find.text('Silenced'), findsOneWidget);
        expect(find.text('Allowed'), findsOneWidget);
        expect(find.text('Silenced: 3'), findsNothing);
        expect(find.text('Allowed: 2'), findsNothing);
        expect(find.text('Today'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Chat · 5'), 200);
        expect(find.text('Chat · 5'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('5 more recorded'),
          200,
        );
        expect(find.textContaining('5 more recorded'), findsOneWidget);
        expect(find.byKey(const ValueKey('insights-collection')), findsNothing);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scenario.scale)),
              child: child!,
            ),
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        await openSettingsCategory(tester, 'settings-category-notifications');
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('insights-collection')),
          300,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('insights-collection')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('insights-collection')),
            matching: find.byType(StitchSwitch),
          ),
        );
        await flushFontsAndSettle(tester);
        expect(enabled, isFalse);
        expect(find.byKey(const ValueKey('clear-insights')), findsNothing);
        if (find
            .byKey(const ValueKey('settings-subpage-back'))
            .evaluate()
            .isNotEmpty) {
          await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
          await flushFontsAndSettle(tester);
        }
        await openSettingsCategory(tester, 'settings-category-backup-data');
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('clear-insights')),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('clear-insights')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('clear-insights')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(cleared, isFalse);
        await tester.tap(find.byKey(const ValueKey('clear-insights')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear counts'));
        await flushFontsAndSettle(tester);
        expect(cleared, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scenario in [
    (size: const Size(390, 844), mode: ThemeMode.light),
    (size: const Size(390, 844), mode: ThemeMode.dark),
    (size: const Size(1024, 1100), mode: ThemeMode.light),
    (size: const Size(1024, 1100), mode: ThemeMode.dark),
  ]) {
    testWidgets('Clear Insights uses destructive coloring: $scenario', (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getInsights') {
          return jsonEncode({'enabled': true, 'coverage': [], 'buckets': []});
        }
        if (call.method == 'getAppVersion') {
          return {'version': '1.6.7', 'buildNumber': '17'};
        }
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: scenario.mode,
          home: SettingsScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await openSettingsCategory(tester, 'settings-category-backup-data');
      final button = tester.widget<TextButton>(
        find.byKey(const ValueKey('clear-insights')),
      );
      expect(
        button.style!.foregroundColor!.resolve({}),
        scenario.mode == ThemeMode.dark
            ? AppTheme.darkError
            : AppTheme.lightError,
      );
    });
  }

  testWidgets('Onboarding shows only the restore dialog loader', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      if (mockPlatform.syncSchedulesGate?.isCompleted == false) {
        mockPlatform.syncSchedulesGate!.complete();
      }
    });
    final backup = BackupCodec.encode(
      jsonDecode(repository.exportRulesJson()) as Map<String, dynamic>,
    );
    mockPlatform.backupPicker = Completer<String?>();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ImportRulesScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    final card = find.byKey(const ValueKey('onboarding-import-card'));
    expect(tester.getSize(card).height, 300);
    await tester.tap(card);
    await tester.pump();
    mockPlatform.backupPicker!.complete(backup);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Choose what to restore'), findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    mockPlatform.syncSchedulesGate = Completer<void>();
    await tester.ensureVisible(find.text('Restore selected'));
    await tester.tap(find.text('Restore selected'));
    for (
      var i = 0;
      i < 10 && find.text('Importing backup…').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Importing backup…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
    mockPlatform.syncSchedulesGate!.complete();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Import complete'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await flushFontsAndSettle(tester);
  });

  testWidgets('Clear Log deletes only selected apps and keeps other activity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final removed = <String>{};
    final deleteCalls = <Map<Object?, Object?>>[];
    final sampleIcon = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
    );
    mockPlatform.installedApps = [
      DiscoveredAppInfo(
        packageName: 'com.first',
        displayName: 'First App',
        iconBytes: sampleIcon,
      ),
      const DiscoveredAppInfo(
        packageName: 'com.second',
        displayName: 'Second App',
      ),
    ];
    const apps = {
      '1': (package: 'com.first', name: 'First App'),
      '2': (package: 'com.second', name: 'Second App'),
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'deleteActivityEventVersions') {
        final args = Map<Object?, Object?>.from(call.arguments as Map);
        deleteCalls.add(args);
        final ids = (args['events'] as List)
            .map((event) => (event as Map)['id'].toString())
            .toList();
        removed.addAll(ids);
        return {'deletedIds': ids, 'staleIds': <String>[]};
      }
      if (call.method == 'getDigest') return '[]';
      if (call.method == 'getActivityLog') {
        return jsonEncode([
          for (final entry in apps.entries)
            if (!removed.contains(entry.key))
              {
                'id': entry.key,
                'activityRevision': 1,
                'hiddenSummaryVersions': [],
                'packageName': entry.value.package,
                'appName': entry.value.name,
                'timestampMs': 1795000000000,
                'isBlocked': false,
                'isHistoryOnly': true,
                'title': 'Hello',
                'message': 'Hello',
              },
        ]);
      }
      return null;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: ActivityScreen(repository: repository)),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Clear Log'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(BottomSheet)).height,
      lessThanOrEqualTo(850),
    );
    expect(find.textContaining('Insights counts and held notifications remain'), findsOneWidget);
    expect(find.text('com.first'), findsNothing);
    expect(find.text('com.second'), findsNothing);
    expect(find.text('First App'), findsWidgets);
    expect(find.text('Second App'), findsWidgets);

    // Requirement 1: APPS TO CLEAR heading is uppercase and bold.
    expect(find.text('Apps to clear'), findsNothing);
    final appsHeadingFinder = find.text('APPS TO CLEAR');
    expect(appsHeadingFinder, findsOneWidget);
    final headingStyle = tester.widget<Text>(appsHeadingFinder).style;
    expect(headingStyle?.fontWeight, FontWeight.w700);
    expect(headingStyle?.fontSize, AppTheme.lightTheme.textTheme.bodySmall?.fontSize);

    // Requirement 2: App icons render for each row (Image.memory + fallback Icon).
    final firstIconFinder = find.byKey(
      const ValueKey('clear-activity-icon-com.first'),
    );
    final secondIconFinder = find.byKey(
      const ValueKey('clear-activity-icon-com.second'),
    );
    expect(firstIconFinder, findsOneWidget);
    expect(secondIconFinder, findsOneWidget);
    expect(
      find.descendant(
        of: firstIconFinder,
        matching: find.byWidgetPredicate(
          (w) => w is Image && w.image is MemoryImage,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: secondIconFinder, matching: find.byType(Icon)),
      findsOneWidget,
    );

    // App names retain their normal body size and weight.
    final firstAppTextFinder = find.descendant(
      of: find.byKey(const ValueKey('clear-activity-com.first')),
      matching: find.text('First App'),
    );
    expect(firstAppTextFinder, findsOneWidget);
    final appNameStyle = tester.widget<Text>(firstAppTextFinder).style;
    expect(appNameStyle?.fontSize, AppTheme.lightTheme.textTheme.bodyMedium?.fontSize);
    expect(appNameStyle?.fontWeight, FontWeight.w400);

    // Requirement 4: Clear All sits above APPS TO CLEAR (away from Clear selected).
    final clearAllFinder = find.byKey(
      const ValueKey('clear-activity-all-button'),
    );
    expect(clearAllFinder, findsOneWidget);
    expect(find.descendant(of: clearAllFinder, matching: find.text('Clear All')), findsNothing);
    expect(tester.widget<IconButton>(clearAllFinder).tooltip, 'Clear matching activity');
    expect(
      tester.getBottomLeft(clearAllFinder).dy,
      lessThan(tester.getTopLeft(appsHeadingFinder).dy),
    );
    expect(
      tester.getBottomLeft(clearAllFinder).dy,
      lessThan(tester.getTopLeft(find.text('Clear selected (0)')).dy),
    );

    await tester.tap(find.byKey(const ValueKey('clear-activity-com.first')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear selected (1)'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(removed, {'1'});
    expect(deleteCalls, [
      {
        'events': [
          {'id': 1, 'revision': 1, 'hiddenSummaries': []},
        ],
      },
    ]);
    expect(find.text('Cleared activity for 1 app.'), findsOneWidget);
    await flushFontsAndSettle(tester);
    expect(find.text('Second App'), findsWidgets);
    expect(find.text('First App'), findsNothing);

    await tester.tap(find.text('Clear Log'));
    await tester.pumpAndSettle();
    // Select an app before opening Clear All confirmation to verify state preservation on cancel.
    await tester.tap(find.byKey(const ValueKey('clear-activity-com.second')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('clear-activity-com.second')),
          )
          .value,
      isTrue,
    );

    await tester.ensureVisible(clearAllFinder);
    await tester.tap(clearAllFinder);
    await tester.pumpAndSettle();
    expect(find.text('Clear all activity?'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('confirm-clear-all-activity')),
      findsOneWidget,
    );

    // Cancelling confirmation returns to the sheet with selections preserved.
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    expect(deleteCalls, hasLength(1));
    expect(find.text('Clear all activity?'), findsNothing);
    expect(find.text('Clear Activity Log?'), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('clear-activity-com.second')),
          )
          .value,
      isTrue,
    );

    // Confirming Clear All deletes all activity details.
    await tester.ensureVisible(clearAllFinder);
    await tester.tap(clearAllFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-clear-all-activity')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(deleteCalls, [
      {
        'events': [
          {'id': 1, 'revision': 1, 'hiddenSummaries': []},
        ],
      },
      {
        'events': [
          {'id': 2, 'revision': 1, 'hiddenSummaries': []},
        ],
      },
    ]);
    expect(find.text('Activity details cleared.'), findsOneWidget);
    await flushFontsAndSettle(tester);
    expect(find.text('Second App'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (
      scope: 'digest',
      tabKey: 'activity-filter-digest',
      sheetTitle: 'Clear Digest?',
      warningText: 'Matching records are deleted from all Activity tabs, including Digest. Insights counts and held notifications remain.',
      clearAllTitle: 'Clear matching Digest',
      clearAllSubtitle: 'Remove matching records for all 2 apps',
      confirmTitle: 'Clear all Digest?',
      confirmMessageSnippet: 'Insights counts and held notifications remain.',
      expectedPackages: ['com.digest.alpha', 'com.digest.beta'],
      expectedAppNames: ['Digest Alpha', 'App name unavailable'],
      excludedAppNames: [
        'History One',
        'History Two',
        'Silenced One',
        'Silenced Two',
        'Allowed One',
        'Allowed Two',
      ],
      selectedPkg: 'com.digest.alpha',
      remainingPkg: 'com.digest.beta',
      selectedId: 1,
      remainingId: 2,
      clearedSelectedToast: 'Cleared Digest for 1 app.',
      clearedAllToast: 'Digest cleared.',
    ),
    (
      scope: 'history',
      tabKey: 'activity-filter-history',
      sheetTitle: 'Clear History?',
      warningText: 'Matching records are deleted from all Activity tabs, including Digest. Insights counts and held notifications remain.',
      clearAllTitle: 'Clear matching History',
      clearAllSubtitle: 'Remove matching records for all 2 apps',
      confirmTitle: 'Clear all History?',
      confirmMessageSnippet:
          'Insights counts and held notifications remain.',
      expectedPackages: ['com.history.one', 'com.history.two'],
      expectedAppNames: ['History One', 'History Two'],
      excludedAppNames: [
        'Digest Alpha',
        'Silenced One',
        'Silenced Two',
        'Allowed One',
        'Allowed Two',
      ],
      selectedPkg: 'com.history.one',
      remainingPkg: 'com.history.two',
      selectedId: 3,
      remainingId: 4,
      clearedSelectedToast: 'Cleared History for 1 app.',
      clearedAllToast: 'History cleared.',
    ),
    (
      scope: 'silenced',
      tabKey: 'activity-filter-silenced',
      sheetTitle: 'Clear Silenced?',
      warningText: 'Matching records are deleted from all Activity tabs, including Digest. Insights counts and held notifications remain.',
      clearAllTitle: 'Clear matching Silenced',
      clearAllSubtitle: 'Remove matching records for all 2 apps',
      confirmTitle: 'Clear all Silenced?',
      confirmMessageSnippet: 'Insights counts and held notifications remain.',
      expectedPackages: ['com.silenced.one', 'com.silenced.two'],
      expectedAppNames: ['Silenced One', 'Silenced Two'],
      excludedAppNames: [
        'History One',
        'History Two',
        'Allowed One',
        'Allowed Two',
      ],
      selectedPkg: 'com.silenced.one',
      remainingPkg: 'com.silenced.two',
      selectedId: 5,
      remainingId: 6,
      clearedSelectedToast: 'Cleared Silenced for 1 app.',
      clearedAllToast: 'Silenced log cleared.',
    ),
    (
      scope: 'allowed',
      tabKey: 'activity-filter-allowed',
      sheetTitle: 'Clear Allowed?',
      warningText: 'Matching records are deleted from all Activity tabs, including Digest. Insights counts and held notifications remain.',
      clearAllTitle: 'Clear matching Allowed',
      clearAllSubtitle: 'Remove matching records for all 2 apps',
      confirmTitle: 'Clear all Allowed?',
      confirmMessageSnippet:
          'Insights counts and held notifications remain.',
      expectedPackages: ['com.allowed.one', 'com.allowed.two'],
      expectedAppNames: ['Allowed One', 'Allowed Two'],
      excludedAppNames: [
        'Digest Alpha',
        'History One',
        'History Two',
        'Silenced One',
        'Silenced Two',
      ],
      selectedPkg: 'com.allowed.one',
      remainingPkg: 'com.allowed.two',
      selectedId: 7,
      remainingId: 8,
      clearedSelectedToast: 'Cleared Allowed for 1 app.',
      clearedAllToast: 'Allowed log cleared.',
    ),
  ]) {
    testWidgets(
      'Clear Log on ${scenario.scope} tab scopes apps, copy, and platform calls',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1000);
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final deleteCalls = <Map<String, dynamic>>[];
        final removed = <String>{};

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final startMs = nowMs - const Duration(hours: 2).inMilliseconds;
        final endMs = nowMs - const Duration(hours: 1).inMilliseconds;

        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'deleteActivityEventVersions') {
            final args = Map<String, dynamic>.from(call.arguments as Map);
            deleteCalls.add(args);
            final ids = (args['events'] as List)
                .map((event) => (event as Map)['id'].toString())
                .toList();
            removed.addAll(ids);
            return {'deletedIds': ids, 'staleIds': <String>[]};
          }
          if (call.method == 'getDigest') {
            final windows = <Map<String, dynamic>>[
              if (!removed.contains('1'))
                {
                  'id': 101,
                  'packageName': 'com.digest.alpha',
                  'appName': 'Digest Alpha',
                  'ruleName': 'Focus',
                  'startMs': startMs,
                  'endMs': nowMs + const Duration(hours: 1).inMilliseconds,
                  'reviewed': false,
                  'isPriority': true,
                  'events': [
                    {
                      'id': '1',
                      'activityRevision': 1,
                      'hiddenSummaryVersions': [],
                      'digestRevision': 1,
                      'packageName': 'com.digest.alpha',
                      'appName': 'Digest Alpha',
                      'title': 'Msg 1',
                      'message': 'In digest',
                      'timestampMs': startMs + 1000,
                      'isBlocked': true,
                      'windowId': 101,
                    },
                  ],
                },
              if (!removed.contains('2'))
                {
                  'id': 102,
                  'packageName': 'com.digest.beta',
                  'appName': 'com.digest.beta',
                  'ruleName': 'Focus',
                  'startMs': startMs,
                  'endMs': endMs,
                  'reviewed': false,
                  'isPriority': false,
                  'events': [
                    {
                      'id': '2',
                      'activityRevision': 1,
                      'hiddenSummaryVersions': [],
                      'digestRevision': 1,
                      'packageName': 'com.digest.beta',
                      'appName': 'com.digest.beta',
                      'title': 'Msg 2',
                      'message': 'Missing name',
                      'timestampMs': startMs + 2000,
                      'isBlocked': true,
                      'windowId': 102,
                    },
                  ],
                },
            ];
            return jsonEncode(windows);
          }
          if (call.method == 'getActivityLog') {
            final events = <Map<String, dynamic>>[
              if (!removed.contains('3'))
                {
                  'id': '3',
                  'activityRevision': 1,
                  'hiddenSummaryVersions': [],
                  'packageName': 'com.history.one',
                  'appName': 'History One',
                  'timestampMs': nowMs - 1000,
                  'isBlocked': false,
                  'isHistoryOnly': true,
                  'title': 'H1',
                  'message': 'H1',
                },
              if (!removed.contains('4'))
                {
                  'id': '4',
                  'activityRevision': 1,
                  'hiddenSummaryVersions': [],
                  'packageName': 'com.history.two',
                  'appName': 'History Two',
                  'timestampMs': nowMs - 2000,
                  'isBlocked': false,
                  'isHistoryOnly': true,
                  'title': 'H2',
                  'message': 'H2',
                },
              if (!removed.contains('5'))
                {
                  'id': '5',
                  'activityRevision': 1,
                  'hiddenSummaryVersions': [],
                  'packageName': 'com.silenced.one',
                  'appName': 'Silenced One',
                  'timestampMs': nowMs - 3000,
                  'isBlocked': true,
                  'isHistoryOnly': false,
                  'title': 'S1',
                  'message': 'S1',
                },
              if (!removed.contains('6'))
                {
                  'id': '6',
                  'activityRevision': 1,
                  'hiddenSummaryVersions': [],
                  'packageName': 'com.silenced.two',
                  'appName': 'Silenced Two',
                  'timestampMs': nowMs - 4000,
                  'isBlocked': true,
                  'isHistoryOnly': false,
                  'title': 'S2',
                  'message': 'S2',
                },
              if (!removed.contains('7'))
                {
                  'id': '7',
                  'activityRevision': 1,
                  'hiddenSummaryVersions': [],
                  'packageName': 'com.allowed.one',
                  'appName': 'Allowed One',
                  'timestampMs': nowMs - 5000,
                  'isBlocked': false,
                  'isHistoryOnly': false,
                  'title': 'A1',
                  'message': 'A1',
                },
              if (!removed.contains('8'))
                {
                  'id': '8',
                  'activityRevision': 1,
                  'hiddenSummaryVersions': [],
                  'packageName': 'com.allowed.two',
                  'appName': 'Allowed Two',
                  'timestampMs': nowMs - 6000,
                  'isBlocked': false,
                  'isHistoryOnly': false,
                  'title': 'A2',
                  'message': 'A2',
                },
            ];
            return jsonEncode(events);
          }
          return null;
        });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(channel, null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: ActivityScreen(repository: repository)),
          ),
        );
        await flushFontsAndSettle(tester);

        await tester.ensureVisible(find.byKey(ValueKey(scenario.tabKey)));
        await tester.tap(find.byKey(ValueKey(scenario.tabKey)));
        await flushFontsAndSettle(tester);

        await tester.tap(find.text('Clear Log'));
        await tester.pumpAndSettle();

        expect(find.text(scenario.sheetTitle), findsOneWidget);
        expect(find.text(scenario.warningText), findsOneWidget);
        expect(find.text(scenario.clearAllTitle), findsOneWidget);
        expect(find.text(scenario.clearAllSubtitle), findsOneWidget);
        expect(find.text('APPS TO CLEAR'), findsOneWidget);

        final sheetFinder = find.byType(BottomSheet);
        for (final pkg in scenario.expectedPackages) {
          expect(find.byKey(ValueKey('clear-activity-$pkg')), findsOneWidget);
          expect(
            find.byKey(ValueKey('clear-activity-icon-$pkg')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: sheetFinder, matching: find.text(pkg)),
            findsNothing,
          );
        }
        for (final appName in scenario.expectedAppNames) {
          expect(
            find.descendant(of: sheetFinder, matching: find.text(appName)),
            findsOneWidget,
          );
        }
        for (final excluded in scenario.excludedAppNames) {
          expect(
            find.descendant(of: sheetFinder, matching: find.text(excluded)),
            findsNothing,
          );
        }

        await tester.tap(
          find.byKey(ValueKey('clear-activity-${scenario.selectedPkg}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear selected (1)'));
        await tester.pump(const Duration(milliseconds: 300));

        expect(deleteCalls, [
          {
            'events': [
              {'id': scenario.selectedId, 'revision': 1, 'hiddenSummaries': []},
            ],
          },
        ]);
        expect(find.text(scenario.clearedSelectedToast), findsOneWidget);
        await flushFontsAndSettle(tester);

        // Re-open sheet: only the remaining scoped app is listed.
        await tester.tap(find.text('Clear Log'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('clear-activity-${scenario.selectedPkg}')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey('clear-activity-${scenario.remainingPkg}')),
          findsOneWidget,
        );

        final clearAllFinder = find.byKey(
          const ValueKey('clear-activity-all-button'),
        );
        await tester.ensureVisible(clearAllFinder);
        await tester.tap(clearAllFinder);
        await tester.pumpAndSettle();

        expect(find.text(scenario.confirmTitle), findsOneWidget);
        expect(find.textContaining('all 1 app'), findsWidgets);
        expect(
          find.textContaining(scenario.confirmMessageSnippet),
          findsWidgets,
        );

        await tester.tap(
          find.byKey(const ValueKey('confirm-clear-all-activity')),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(deleteCalls, [
          {
            'events': [
              {'id': scenario.selectedId, 'revision': 1, 'hiddenSummaries': []},
            ],
          },
          {
            'events': [
              {'id': scenario.remainingId, 'revision': 1, 'hiddenSummaries': []},
            ],
          },
        ]);
        expect(find.text(scenario.clearedAllToast), findsOneWidget);
        await flushFontsAndSettle(tester);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Clear Log deletes only matching event versions across profiles and Digest',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final removed = <String>{};
      final deleteCalls = <Object?>[];
      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day - 1, 12);
      final events = [
        for (final (id, userId, timestamp, title) in [
          ('41', 0, now, 'Original today'),
          ('42', 10, now, 'Profile today'),
          ('43', 10, yesterday, 'Profile yesterday'),
        ])
          {
            'id': id,
            'activityRevision': 2,
            'hiddenSummaryVersions': [],
            'digestRevision': 1,
            'digestRead': false,
            'packageName': 'com.example.chat',
            'userId': userId,
            'appName': 'Chat App',
            'timestampMs': timestamp.millisecondsSinceEpoch,
            'isBlocked': true,
            'title': title,
            'message': 'Message body',
            'windowId': 7,
          },
      ];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final remaining = events
            .where((event) => !removed.contains(event['id']))
            .toList();
        switch (call.method) {
          case 'getActivityLog':
            return jsonEncode(remaining);
          case 'getDigest':
            return jsonEncode([
              if (remaining.isNotEmpty)
                {
                  'id': 7,
                  'packageName': 'com.example.chat',
                  'appName': 'Chat App',
                  'ruleName': 'Focus',
                  'startMs': yesterday.millisecondsSinceEpoch,
                  'endMs': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
                  'reviewed': false,
                  'events': remaining,
                },
            ]);
          case 'deleteActivityEventVersions':
            deleteCalls.add(call.arguments);
            final versions = (call.arguments as Map)['events'] as List;
            final ids = versions
                .map((event) => (event as Map)['id'].toString())
                .toList();
            removed.addAll(ids);
            return {'deletedIds': ids, 'staleIds': <String>[]};
        }
        return null;
      });
      activityFilters.value = ActivityFilters(
        apps: {const ActivityAppKey(packageName: 'com.example.chat', userId: 10)},
        datePreset: ActivityDatePreset.today,
      );
      addTearDown(() {
        activityFilters.value = ActivityFilters();
        messenger.setMockMethodCallHandler(channel, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: ActivityScreen(repository: repository)),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Clear Log'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('clear-activity-com.example.chat#10')), findsOneWidget);
      expect(find.byKey(const ValueKey('clear-activity-com.example.chat')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('clear-activity-all-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-clear-all-activity')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(deleteCalls, [
        {
          'events': [
            {'id': 42, 'revision': 2, 'hiddenSummaries': []},
          ],
        },
      ]);
      activityFilters.value = ActivityFilters();
      await flushFontsAndSettle(tester);
      expect(find.textContaining('Original today'), findsOneWidget);
      expect(find.textContaining('Profile yesterday'), findsOneWidget);
      expect(find.textContaining('Profile today'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('digest_window_7')));
      await flushFontsAndSettle(tester);
      expect(find.textContaining('Original today'), findsOneWidget);
      expect(find.textContaining('Profile yesterday'), findsOneWidget);
      expect(find.textContaining('Profile today'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Clear Log shows scoped empty toast when active tab is empty even if other tabs have items',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var onlySilenced = false;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getDigest') return '[]';
        if (call.method == 'getActivityLog') {
          return jsonEncode([
            {
              'id': 'ev-1',
              'packageName': 'com.other.tab',
              'appName': 'Other Tab App',
              'timestampMs': nowMs - 1000,
              'isBlocked': onlySilenced,
              'isHistoryOnly': false,
              'title': 'Ping',
              'message': 'Ping',
            },
          ]);
        }
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: ActivityScreen(repository: repository)),
        ),
      );
      await flushFontsAndSettle(tester);

      for (final entry in [
        (tabKey: 'activity-filter-digest', toast: 'Digest is already empty.'),
        (tabKey: 'activity-filter-history', toast: 'History is already empty.'),
        (
          tabKey: 'activity-filter-silenced',
          toast: 'Silenced log is already empty.',
        ),
      ]) {
        await tester.ensureVisible(find.byKey(ValueKey(entry.tabKey)));
        await tester.tap(find.byKey(ValueKey(entry.tabKey)));
        await flushFontsAndSettle(tester);
        await tester.tap(find.text('Clear Log'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text(entry.toast), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
      }

      // Now switch data so only silenced has an event and allowed is empty.
      onlySilenced = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: ActivityScreen(
              key: const ValueKey('silenced-only'),
              repository: repository,
            ),
          ),
        ),
      );
      await flushFontsAndSettle(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey('activity-filter-allowed')),
      );
      await tester.tap(find.byKey(const ValueKey('activity-filter-allowed')));
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Clear Log'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Allowed log is already empty.'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final scenario in [
    (name: 'light', theme: AppTheme.lightTheme, textScale: 1.0, size: const Size(360, 780)),
    (name: 'dark', theme: AppTheme.darkTheme, textScale: 1.0, size: const Size(360, 780)),
    (name: 'light-large-text', theme: AppTheme.lightTheme, textScale: 1.4, size: const Size(360, 780)),
    (name: 'tablet', theme: AppTheme.lightTheme, textScale: 1.0, size: const Size(800, 1200)),
  ]) {
    testWidgets(
      'Clear Activity sheet fits <= 85% height without overflow (${scenario.name})',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getDigest') return '[]';
          if (call.method == 'getActivityLog') {
            return jsonEncode([
              {
                'id': 'ev-1',
                'packageName': 'com.example.alpha',
                'appName': 'Alpha Messenger',
                'timestampMs': 1795000000000,
                'isBlocked': false,
                'title': 'Ping',
                'message': 'Ping',
              },
              {
                'id': 'ev-2',
                'packageName': 'com.example.hidden',
                'appName': 'com.example.hidden',
                'timestampMs': 1795000001000,
                'isBlocked': true,
                'title': 'Alert',
                'message': 'Alert',
              },
            ]);
          }
          return null;
        });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(channel, null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: scenario.theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scenario.textScale)),
              child: child!,
            ),
            home: Scaffold(body: ActivityScreen(repository: repository)),
          ),
        );
        await flushFontsAndSettle(tester);

        await tester.tap(find.text('Clear Log'));
        await tester.pumpAndSettle();

        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          lessThanOrEqualTo(scenario.size.height * 0.85),
        );
        expect(find.text('Clear matching activity'), findsOneWidget);
        expect(find.text('Remove matching records for all 2 apps'), findsOneWidget);
        expect(find.text('APPS TO CLEAR'), findsOneWidget);
        final heading = tester.widget<Text>(find.text('APPS TO CLEAR'));
        expect(heading.style?.fontSize, scenario.theme.textTheme.bodySmall?.fontSize);
        final action = tester.widget<IconButton>(
          find.byKey(const ValueKey('clear-activity-all-button')),
        );
        expect(action.tooltip, 'Clear matching activity');
        expect(find.text('Clear All'), findsNothing);
        expect(find.text('Alpha Messenger'), findsWidgets);
        expect(find.text('App name unavailable'), findsWidgets);
        expect(find.text('com.example.hidden'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(
          find.byKey(const ValueKey('clear-activity-all-button')),
        );
        await tester.tap(
          find.byKey(const ValueKey('clear-activity-all-button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Clear all activity?'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Activity detail hides package ID and uses the activity-card icon size',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final timestamp = DateTime(2026, 9, 12, 23, 40).millisecondsSinceEpoch;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getActivityLog') {
          return jsonEncode([
            {
              'id': 'detail-event',
              'packageName': 'com.example.notiflow',
              'appName': 'Notiflow',
              'subText': 'A sender',
              'timestampMs': timestamp,
              'isBlocked': false,
              'title': 'A notification',
              'message': 'Notification content',
            },
          ]);
        }
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: ActivityScreen(repository: repository)),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('A notification').first);
      await flushFontsAndSettle(tester);

      expect(find.text('com.example.notiflow'), findsNothing);
      expect(find.text('A sender'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('activity-detail-app-icon'))),
        const Size(42, 42),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final scenario in [
    (mode: ThemeMode.light, scale: 1.0),
    (mode: ThemeMode.dark, scale: 1.5),
  ]) {
    testWidgets(
      'Activity detail scrolls long notifications within the height limit '
      '(${scenario.mode}, ${scenario.scale}x)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final message = List.filled(
          100,
          'A long notification message.',
        ).join(' ');
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getActivityLog') {
            return jsonEncode([
              {
                'id': 'long-detail-event',
                'packageName': 'com.example.mail',
                'appName': 'Mail',
                'timestampMs': 1795000000000,
                'isBlocked': false,
                'title': 'Long message',
                'message': message,
              },
            ]);
          }
          return null;
        });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(channel, null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scenario.scale)),
              child: child!,
            ),
            home: Scaffold(body: ActivityScreen(repository: repository)),
          ),
        );
        await flushFontsAndSettle(tester);
        await tester.tap(find.text('Long message').first);
        await flushFontsAndSettle(tester);

        final scroll = find.byKey(const ValueKey('activity-detail-scroll'));
        final messageScroll = find.byKey(
          const ValueKey('activity-detail-message-scroll'),
        );
        expect(scroll, findsOneWidget);
        expect(messageScroll, findsOneWidget);
        expect(find.byType(Scrollbar), findsNWidgets(2));
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          lessThanOrEqualTo(844 * 0.85),
        );
        expect(
          tester.getSize(messageScroll).height,
          lessThanOrEqualTo(844 * 0.45),
        );
        expect(
          find.descendant(of: messageScroll, matching: find.text(message)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        if (scenario.scale == 1.0) {
          final sheetRect = tester.getRect(find.byType(BottomSheet));
          final headerFinder = find.byKey(
            const ValueKey('activity-detail-app-icon'),
          );
          final deleteFinder = find.text('Delete');
          final initialHeaderRect = tester.getRect(headerFinder);
          final initialDeleteRect = tester.getRect(deleteFinder);
          expect(initialHeaderRect.top, greaterThanOrEqualTo(sheetRect.top));
          expect(initialDeleteRect.bottom, lessThanOrEqualTo(sheetRect.bottom));

          await tester.drag(messageScroll, const Offset(0, -200));
          await tester.pumpAndSettle();
          final innerScrollable = tester.state<ScrollableState>(
            find.descendant(
              of: messageScroll,
              matching: find.byType(Scrollable),
            ),
          );
          expect(innerScrollable.position.pixels, greaterThan(0));
          expect(
            tester.getRect(headerFinder).top,
            equals(initialHeaderRect.top),
          );
          expect(
            tester.getRect(deleteFinder).top,
            equals(initialDeleteRect.top),
          );
        }

        await tester.ensureVisible(find.text('Delete'));
        await tester.pumpAndSettle();
        final button = tester.getRect(find.text('Delete'));
        final viewport = tester.getRect(scroll);
        expect(button.top, greaterThanOrEqualTo(viewport.top));
        expect(button.bottom, lessThanOrEqualTo(viewport.bottom));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Uninstalled apps sheet fits and scrolls on a short screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final apps = List.generate(
      8,
      (i) => ManagedApp(
        id: '$i',
        packageName: 'com.example.$i',
        displayName: 'An example app with a long name $i',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    String? choice;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                choice = await showUninstalledBackupChoiceSheet(context, apps);
              },
              child: const Text('Open sheet'),
            ),
          ),
        ),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Open sheet'));
    await flushFontsAndSettle(tester);
    expect(
      tester.getSize(find.byType(BottomSheet)).height,
      lessThanOrEqualTo(459),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Exclude These Apps'));
    await tester.tap(find.text('Exclude These Apps'));
    await flushFontsAndSettle(tester);
    expect(choice, 'exclude');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Insights summary counts animate on every visit', (tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getInsights') {
        return jsonEncode({
          'enabled': true,
          'coverage': [],
          'buckets': [
            {
              'packageName': 'example.chat',
              'appName': 'Chat',
              'hourMs': DateTime.now().millisecondsSinceEpoch,
              'allowed': 25,
              'silenced': 15,
            },
          ],
        });
      }
      return null;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.lightTheme,
        home: const Scaffold(),
      ),
    );

    Finder count(String metric) => find.descendant(
      of: find.byKey(ValueKey('insights-metric-$metric')),
      matching: find.byType(AnimatedBuilder),
    );
    Text countText(String metric) => tester.widget<Text>(
      find.descendant(of: count(metric), matching: find.byType(Text)),
    );
    Future<void> open() async {
      navigator.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => const InsightsScreen()),
      );
      await tester.pump();
      await tester.pump();
    }

    for (var visit = 0; visit < 2; visit++) {
      await open();
      expect(countText('recorded').data, '0');
      expect(countText('recorded').semanticsLabel, '40');
      expect(countText('silenced').semanticsLabel, '15');
      final animation =
          tester.widget<AnimatedBuilder>(count('recorded')).animation
              as AnimationController;
      expect(animation.duration, const Duration(milliseconds: 500));
      final chartAnimation = tester
          .widget<AnimatedBuilder>(
            find.descendant(
              of: find.byKey(const ValueKey('insights-daily-entrance')),
              matching: find.byType(AnimatedBuilder),
            ).first,
          )
          .animation as AnimationController;
      expect(chartAnimation.duration, const Duration(milliseconds: 600));
      expect(chartAnimation.value, 0);
      await tester.pump(const Duration(milliseconds: 250));
      expect(int.parse(countText('recorded').data!), greaterThan(0));
      expect(int.parse(countText('recorded').data!), lessThan(40));
      await tester.pump(const Duration(milliseconds: 250));
      expect(countText('recorded').data, '40');
      expect(countText('silenced').data, '15');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('QUIET HOURS'), 200);
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
      await tester.pump();
      expect(countText('recorded').data, '40');
      expect(countText('silenced').data, '15');
      expect(
        (tester.widget<AnimatedBuilder>(count('recorded')).animation
            as AnimationController).isAnimating,
        isFalse,
      );
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Insights summary counts honor reduced motion', (tester) async {
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getInsights') {
        return jsonEncode({
          'enabled': true,
          'coverage': [],
          'buckets': [
            {
              'packageName': 'example.chat',
              'appName': 'Chat',
              'hourMs': DateTime.now().millisecondsSinceEpoch,
              'allowed': 25,
              'silenced': 15,
            },
          ],
        });
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const InsightsScreen(),
      ),
    );
    await tester.pump();
    for (final (name, value) in [('recorded', '40'), ('silenced', '15')]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('insights-metric-$name')),
          matching: find.text(value),
        ),
        findsOneWidget,
      );
    }
    await tester.pumpAndSettle();
  });

  testWidgets('Animation preference settles Insights counts and charts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    final enabled = ValueNotifier(true);
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final now = DateTime.now();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getInsights') return null;
      return jsonEncode({
        'enabled': true,
        'coverage': [
          {'startMs': now.subtract(const Duration(days: 20)).millisecondsSinceEpoch},
        ],
        'buckets': [
          {
            'packageName': 'example.first',
            'appName': 'First app',
            'hourMs': now.millisecondsSinceEpoch,
            'allowed': 8,
            'silenced': 4,
          },
        ],
      });
    });
    addTearDown(() {
      enabled.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) => PresentationMotion(
          notifier: enabled,
          child: child!,
        ),
        home: const InsightsScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    enabled.value = false;
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('insights-metric-recorded')),
        matching: find.text('12'),
      ),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('insights-day-allowed-6'))).height,
      greaterThan(0),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('insights-app-bar-0')));
    await tester.pump();
    expect(
      tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('insights-app-bar-0')),
      ).value,
      1,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('insights-week-comparison')));
    await tester.pump();
    expect(
      tester.widget<Opacity>(
        find.byKey(const ValueKey('insights-week-difference')),
      ).opacity,
      1,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Insights charts animate once and keep values visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 430);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getInsights') return null;
      return jsonEncode({
        'enabled': true,
        'coverage': [
          {'startMs': today.subtract(const Duration(days: 20)).millisecondsSinceEpoch},
        ],
        'buckets': [
          {
            'packageName': 'example.first',
            'appName': 'First app',
            'hourMs': today.subtract(const Duration(days: 6)).millisecondsSinceEpoch,
            'allowed': 2,
            'silenced': 1,
          },
          {
            'packageName': 'example.first',
            'appName': 'First app',
            'hourMs': today.millisecondsSinceEpoch,
            'allowed': 4,
            'silenced': 2,
          },
          {
            'packageName': 'example.second',
            'appName': 'Second app',
            'hourMs': today.millisecondsSinceEpoch,
            'allowed': 8,
            'silenced': 0,
          },
          {
            'packageName': 'example.first',
            'appName': 'First app',
            'hourMs': today.subtract(const Duration(days: 7)).millisecondsSinceEpoch,
            'allowed': 5,
            'silenced': 0,
          },
        ],
      });
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const InsightsScreen()),
    );
    await tester.pump();
    await tester.pump();
    final chart = find.byKey(const ValueKey('insights-daily-chart'));
    final allowed0 = find.byKey(const ValueKey('insights-day-allowed-0'));
    final silenced0 = find.byKey(const ValueKey('insights-day-silenced-0'));
    final allowed6 = find.byKey(const ValueKey('insights-day-allowed-6'));
    expect(tester.getSize(allowed0).height, 0);
    expect(find.descendant(of: chart, matching: find.text('3')), findsOneWidget);
    expect(find.descendant(of: chart, matching: find.text('Today')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    final allowedHeight = tester.getSize(allowed0).height;
    expect(allowedHeight, greaterThan(0));
    expect(tester.getSize(silenced0).height, closeTo(allowedHeight / 2, 0.01));
    expect(tester.getSize(allowed6).height / 12, lessThan(allowedHeight / 2));
    await tester.pump(const Duration(milliseconds: 300));

    final apps = find.byKey(const ValueKey('insights-apps-entrance'));
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(230);
    await tester.pump();
    await tester.pump();
    expect(apps, findsOneWidget);
    final firstBar = find.byKey(const ValueKey('insights-app-bar-0'));
    final secondBar = find.byKey(const ValueKey('insights-app-bar-1'));
    expect(find.text('First app · 9'), findsOneWidget);
    expect(find.text('Second app · 8'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    final firstValue = tester.widget<LinearProgressIndicator>(firstBar).value!;
    final secondValue = tester.widget<LinearProgressIndicator>(secondBar).value!;
    expect(firstValue, greaterThan(secondValue));
    expect(firstValue, lessThan(1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<LinearProgressIndicator>(firstBar).value, 1);

    final week = find.byKey(const ValueKey('insights-week-comparison'));
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(450);
    await tester.pump();
    await tester.pump();
    final bars = find.descendant(
      of: week,
      matching: find.byType(LinearProgressIndicator),
    );
    final difference = find.byKey(const ValueKey('insights-week-difference'));
    expect(find.text('12 more recorded notifications than last week'), findsOneWidget);
    expect(tester.widget<Opacity>(difference).opacity, 0);
    await tester.pump(const Duration(milliseconds: 300));
    final halfway = tester.widgetList<LinearProgressIndicator>(bars).toList();
    expect(halfway[0].value!, greaterThan(0));
    expect(halfway[1].value!, closeTo(halfway[0].value! * 5 / 17, 0.001));
    expect(tester.widget<Opacity>(difference).opacity, 0);
    await tester.pump(const Duration(milliseconds: 225));
    expect(tester.widget<Opacity>(difference).opacity, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 75));
    expect(tester.widget<Opacity>(difference).opacity, 1);
    await tester.scrollUntilVisible(find.text('QUIET HOURS'), 160);
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pump();
    expect(tester.getSize(allowed0).height, greaterThan(0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Insights charts show final values with reduced motion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final now = DateTime.now();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getInsights') return null;
      return jsonEncode({
        'enabled': true,
        'coverage': [
          {'startMs': now.subtract(const Duration(days: 20)).millisecondsSinceEpoch},
        ],
        'buckets': [
          {
            'packageName': 'example.first',
            'appName': 'First app',
            'hourMs': now.millisecondsSinceEpoch,
            'allowed': 8,
            'silenced': 4,
          },
        ],
      });
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const InsightsScreen(),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byKey(const ValueKey('insights-day-allowed-6'))).height, greaterThan(0));
    await tester.ensureVisible(find.byKey(const ValueKey('insights-app-bar-0')));
    await tester.pump();
    expect(tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('insights-app-bar-0')),
    ).value, 1);
    await tester.ensureVisible(find.byKey(const ValueKey('insights-week-comparison')));
    await tester.pump();
    expect(tester.widget<Opacity>(
      find.byKey(const ValueKey('insights-week-difference')),
    ).opacity, 1);
    expect(tester.getTopLeft(find.text('QUIET HOURS')).dy,
        greaterThan(tester.getTopLeft(find.text('PREVIOUS WEEK')).dy));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard opens the Insights report and returns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getInsights') {
        return jsonEncode({
          'enabled': true,
          'coverage': [
            {'startMs': DateTime.now().millisecondsSinceEpoch},
          ],
          'buckets': [],
        });
      }
      return null;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: DashboardScreen(repository: repository, view: DashboardView.home),
      ),
    );
    await flushFontsAndSettle(tester);
    final dashboardMetric = find.byKey(const ValueKey('dashboard-intercepted'));
    final dashboardLabel = tester.widget<Text>(
      find.descendant(of: dashboardMetric, matching: find.text('INTERCEPTED')),
    );
    final dashboardDecoration = tester
        .widget<Ink>(
          find.descendant(of: dashboardMetric, matching: find.byType(Ink)).first,
        )
        .decoration! as BoxDecoration;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('dashboard-insights')),
      250,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('dashboard-insights')),
    );
    await tester.tap(find.byKey(const ValueKey('dashboard-insights')));
    await flushFontsAndSettle(tester);
    expect(find.byType(InsightsScreen), findsOneWidget);
    expect(find.byType(StitchHeader), findsOneWidget);
    expectHeaderHasNoThemeControls();
    expect(find.byType(BackButton), findsNothing);
    final insightsMetric = find.byKey(const ValueKey('insights-metric-silenced'));
    final insightsLabel = tester.widget<Text>(
      find.descendant(of: insightsMetric, matching: find.text('SILENCED')),
    );
    final insightsDecoration =
        tester.widget<Container>(insightsMetric).decoration! as BoxDecoration;
    expect(insightsLabel.style, dashboardLabel.style);
    expect(insightsDecoration.borderRadius, dashboardDecoration.borderRadius);
    expect(insightsDecoration.border, dashboardDecoration.border);
    await tester.binding.handlePopRoute();
    await flushFontsAndSettle(tester);
    expect(find.byType(InsightsScreen), findsNothing);
  });

  for (final scenario in [
    (size: const Size(390, 844), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(390, 844), mode: ThemeMode.dark, scale: 1.0),
    (size: const Size(1024, 1100), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(1024, 1100), mode: ThemeMode.dark, scale: 1.0),
    (size: const Size(390, 844), mode: ThemeMode.light, scale: 2.0),
  ]) {
    testWidgets('Insights follows app theme and header ($scenario)', (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      themeModeNotifier.value = scenario.mode;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getInsights') {
          return jsonEncode({'enabled': true, 'coverage': [], 'buckets': []});
        }
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        themeModeNotifier.value = ThemeMode.light;
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: themeModeNotifier,
          builder: (context, mode, _) => MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scenario.scale)),
              child: child!,
            ),
            home: const InsightsScreen(),
          ),
        ),
      );
      await flushFontsAndSettle(tester);
      final header = tester.widget<StitchHeader>(find.byType(StitchHeader));
      expect(header.title, 'Weekly Insights');
      expect(find.byType(BackButton), findsNothing);
      expectHeaderHasNoThemeControls();
      expect(find.text('Last one week'), findsNothing);
      expect(find.textContaining('Counts stay on this device'), findsNothing);
      void verifyMetricColors(bool isDark) {
        Color background(String name) {
          final card = tester.widget<Container>(
            find.byKey(ValueKey('insights-metric-$name')),
          );
          return (card.decoration! as BoxDecoration).color!;
        }

        final recorded = background('recorded');
        final silenced = background('silenced');
        expect(
          recorded,
          isDark
              ? AppTheme.darkSurfaceContainerHigh
              : AppTheme.lightSurfaceContainerHighest,
        );
        expect(
          silenced,
          Color.alphaBlend(
            (isDark ? AppTheme.darkPrimary : AppTheme.lightPrimaryContainer)
                .withValues(alpha: isDark ? 0.12 : 0.3),
            isDark ? AppTheme.darkSurfaceContainer : AppTheme.lightSurface,
          ),
        );
        expect(recorded, isNot(silenced));
        for (final name in ['recorded', 'silenced']) {
          final card = find.byKey(ValueKey('insights-metric-$name'));
          final label = tester.widget<Text>(
            find.descendant(of: card, matching: find.text(name.toUpperCase())),
          );
          final foreground = label.style!.color!.computeLuminance();
          final surface = background(name).computeLuminance();
          final contrast = (foreground > surface)
              ? (foreground + 0.05) / (surface + 0.05)
              : (surface + 0.05) / (foreground + 0.05);
          expect(contrast, greaterThanOrEqualTo(4.5));
        }
      }

      verifyMetricColors(scenario.mode == ThemeMode.dark);
      for (final name in ['recorded', 'silenced']) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('insights-metric-$name')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('DAILY ACTIVITY'), findsOneWidget);
      expect(
        find.text('No recorded activity in this period yet.'),
        findsOneWidget,
      );
      final chart = find.byKey(const ValueKey('insights-daily-chart'));
      expect(chart, findsOneWidget);
      expect(
        find.descendant(of: chart, matching: find.text('Today')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: chart, matching: find.byType(Semantics)),
        findsNWidgets(7),
      );
      expect(find.text('Silenced'), findsOneWidget);
      expect(find.text('Allowed'), findsOneWidget);
      expect(find.text('Silenced: 0'), findsNothing);
      expect(find.text('Allowed: 0'), findsNothing);
      final context = tester.element(find.byType(InsightsScreen));
      expect(
        Theme.of(context).brightness,
        scenario.mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      );
      themeModeNotifier.value = scenario.mode == ThemeMode.dark
          ? ThemeMode.light
          : ThemeMode.dark;
      await flushFontsAndSettle(tester);
      expect(
        Theme.of(tester.element(find.byType(InsightsScreen))).brightness,
        scenario.mode == ThemeMode.dark ? Brightness.light : Brightness.dark,
      );
      verifyMetricColors(scenario.mode != ThemeMode.dark);
      for (final section in [
        (title: 'DAILY ACTIVITY', icon: Icons.bar_chart_rounded),
        (title: 'BUSIEST APPS', icon: Icons.apps_rounded),
        (title: 'PREVIOUS WEEK', icon: Icons.history_rounded),
        (title: 'QUIET HOURS', icon: Icons.bedtime_rounded),
      ]) {
        await tester.scrollUntilVisible(find.text(section.title), 200);
        final heading = find
            .ancestor(of: find.text(section.title), matching: find.byType(Row))
            .first;
        expect(
          find.descendant(of: heading, matching: find.byIcon(section.icon)),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    (size: const Size(360, 800), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(390, 844), mode: ThemeMode.dark, scale: 2.0),
    (size: const Size(1024, 1100), mode: ThemeMode.light, scale: 1.0),
  ]) {
    testWidgets("What's New 1.6.11 retains earlier highlights: $scenario", (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: scenario.mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scenario.scale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWhatsNewSheet(context, version: '1.6.11'),
                child: const Text('Open release notes'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open release notes'));
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.11'), findsOneWidget);
      for (final title in [
        'VIP People',
        'Custom app categories',
        'Sensitive content controls',
        'More flexible backups',
        'Refreshed navigation',
        'Dual Apps & exact-open',
        'Permanent block mode',
        'Overnight Quick Mute',
        'Privacy information in Settings',
        'Encrypted local database',
        'Separate Rules and History apps',
        'Clearer weekly comparison',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(
        tester.getTopLeft(find.text('Dual Apps & exact-open')).dy,
        lessThan(tester.getTopLeft(find.text('Permanent block mode')).dy),
      );
      expect(find.text('Dual Apps rule copying'), findsNothing);
      expect(
        find.textContaining('copy existing rules when adding a clone'),
        findsOneWidget,
      );
      expect(
        find.textContaining('original notification when available'),
        findsOneWidget,
      );
      final done = find.byKey(const ValueKey('whats-new-done'));
      await tester.ensureVisible(done);
      await tester.tap(done);
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    (name: 'more', current: 5, previous: 2, complete: true,
        mode: ThemeMode.light, size: const Size(390, 844), scale: 1.0,
        difference: '3 more recorded notifications than last week'),
    (name: 'fewer', current: 2, previous: 5, complete: true,
        mode: ThemeMode.dark, size: const Size(390, 844), scale: 2.0,
        difference: '3 fewer recorded notifications than last week'),
    (name: 'equal', current: 3, previous: 3, complete: true,
        mode: ThemeMode.light, size: const Size(1024, 1100), scale: 1.0,
        difference: 'Same as last week'),
    (name: 'zero', current: 0, previous: 0, complete: true,
        mode: ThemeMode.dark, size: const Size(1024, 1100), scale: 1.0,
        difference: 'Same as last week'),
    (name: 'incomplete', current: 5, previous: 2, complete: false,
        mode: ThemeMode.light, size: const Size(390, 844), scale: 1.0,
        difference: ''),
  ]) {
    testWidgets('Insights visual week comparison: ${scenario.name}', (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'getInsights') return null;
        return jsonEncode({
          'enabled': true,
          'coverage': [
            {
              'startMs': now
                  .subtract(Duration(days: scenario.complete ? 20 : 1))
                  .millisecondsSinceEpoch,
            },
          ],
          'buckets': [
            if (scenario.current > 0) {
              'packageName': 'com.example.test',
              'appName': 'Test app',
              'hourMs': today.millisecondsSinceEpoch,
              'allowed': scenario.current,
              'silenced': 0,
            },
            if (scenario.previous > 0) {
              'packageName': 'com.example.test',
              'appName': 'Test app',
              'hourMs': DateTime(today.year, today.month, today.day - 7)
                  .millisecondsSinceEpoch,
              'allowed': scenario.previous,
              'silenced': 0,
            },
          ],
        });
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: scenario.mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scenario.scale)),
            child: child!,
          ),
          home: const InsightsScreen(),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.scrollUntilVisible(find.text('PREVIOUS WEEK'), 200);
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('insights-week-comparison'));
      expect(
        find.descendant(
          of: card,
          matching: find.text(
            'Today is still in progress. This week’s total can change.',
          ),
        ),
        findsNothing,
      );
      final bars = find.descendant(
        of: card,
        matching: find.byType(LinearProgressIndicator),
      );
      if (!scenario.complete) {
        expect(bars, findsNothing);
        expect(find.byKey(const ValueKey('insights-week-difference')), findsNothing);
        expect(
          find.descendant(
            of: card,
            matching: find.text(
              'Not enough continuous collection history for a comparison yet.',
            ),
          ),
          findsOneWidget,
        );
      } else {
        if (scenario.current == 0 && scenario.previous == 0) {
          expect(
            tester.widget<Opacity>(
              find.byKey(const ValueKey('insights-week-difference')),
            ).opacity,
            1,
          );
        }
        expect(
          find.descendant(of: card, matching: find.text('This week')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Previous 7 days')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text(scenario.difference)),
          findsOneWidget,
        );
        expect(bars, findsNWidgets(2));
        final max = scenario.current > scenario.previous
            ? scenario.current
            : scenario.previous;
        final values = tester.widgetList<LinearProgressIndicator>(bars)
            .map((bar) => bar.value)
            .toList();
        expect(values, [
          max == 0 ? 0 : scenario.current / max,
          max == 0 ? 0 : scenario.previous / max,
        ]);
      }
      expect(tester.takeException(), isNull);
    });
  }

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    mockPlatform = MockPlatformService();
    PlatformFactory.mockPlatformService = mockPlatform;
    AddAppsScreen.clearInstalledAppsCache();
    repository = ScheduleRepository(platformService: mockPlatform);
    await repository.initialize();
  });

  tearDown(() {
    PlatformFactory.mockPlatformService = null;
  });

  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(body: child),
    );
  }

  for (final scenario in [
    (width: 390.0, dark: false),
    (width: 390.0, dark: true),
    (width: 800.0, dark: false),
    (width: 800.0, dark: true),
    (width: 1024.0, dark: false),
    (width: 1024.0, dark: true),
  ]) {
    testWidgets('Dashboard metric colors remain readable at $scenario', (
      tester,
    ) async {
      tester.view.physicalSize = Size(scenario.width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: scenario.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: DashboardScreen(
            repository: repository,
            view: DashboardView.home,
          ),
        ),
      );
      await flushFontsAndSettle(tester);

      Color background(String key) {
        final card = find.byKey(ValueKey('dashboard-$key'));
        final ink = tester.widget<Ink>(
          find.descendant(of: card, matching: find.byType(Ink)).first,
        );
        return (ink.decoration! as BoxDecoration).color!;
      }

      final intercepted = background('intercepted');
      final permitted = background('permitted');
      expect(intercepted, isNot(permitted));
      final foreground = scenario.dark
          ? AppTheme.darkOnSurface
          : AppTheme.lightOnSurface;
      final label = scenario.dark
          ? (scenario.width < 600
                ? const Color(0xFF9AA79B)
                : AppTheme.darkOnSurfaceVariant)
          : AppTheme.lightOnSurfaceVariant;
      for (final color in [intercepted, permitted]) {
        final light = [color.computeLuminance(), foreground.computeLuminance()]
          ..sort();
        final labelLight = [color.computeLuminance(), label.computeLuminance()]
          ..sort();
        expect(
          (light.last + 0.05) / (light.first + 0.05),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          (labelLight.last + 0.05) / (labelLight.first + 0.05),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  }

  for (final scenario in [
    (width: 390.0, textScale: 1.0, count: 315),
    (width: 320.0, textScale: 1.5, count: 1234),
  ]) {
    testWidgets('Dashboard metric cards fit large counts at $scenario', (
      tester,
    ) async {
      tester.view.physicalSize = Size(scenario.width, 1000);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getActivityLog') {
          return jsonEncode(
            List.generate(
              scenario.count,
              (index) => {'id': '$index', 'isBlocked': false},
            ),
          );
        }
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scenario.textScale)),
            child: child!,
          ),
          home: DashboardScreen(
            repository: repository,
            view: DashboardView.home,
          ),
        ),
      );
      await flushFontsAndSettle(tester);

      final card = find.byKey(const ValueKey('dashboard-permitted'));
      final count = find.descendant(
        of: card,
        matching: find.text('${scenario.count}'),
      );
      final otherCard = find.byKey(const ValueKey('dashboard-intercepted'));
      expect(count, findsOneWidget);
      expect(tester.widget<Text>(count).style?.fontSize, 26);
      expect(tester.getRect(count).right, lessThan(tester.getRect(card).right));
      expect(tester.getSize(card).height, tester.getSize(otherCard).height);
      if (scenario.textScale == 1) {
        final unit = find.descendant(of: card, matching: find.text('items'));
        final countBox = tester.renderObject<RenderBox>(count);
        final unitBox = tester.renderObject<RenderBox>(unit);
        final countBaseline =
            tester.getTopLeft(count).dy +
            countBox.getDryBaseline(
              BoxConstraints.tight(countBox.size),
              TextBaseline.alphabetic,
            )!;
        final unitBaseline =
            tester.getTopLeft(unit).dy +
            unitBox.getDryBaseline(
              BoxConstraints.tight(unitBox.size),
              TextBaseline.alphabetic,
            )!;
        expect(countBaseline, closeTo(unitBaseline, 0.1));
      }
      expect(find.text('MUTED'), findsNothing);
      expect(find.text('ALERTS'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(390, 844), const Size(1024, 1100)]) {
    testWidgets('Dashboard activity cards open matching filters at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final now = DateTime.now().millisecondsSinceEpoch;
      final events = <Map<String, dynamic>>[
        {
          'id': 'muted-1',
          'packageName': 'example.muted',
          'appName': 'Muted App',
          'timestampMs': now,
          'isBlocked': true,
          'title': 'Silenced message',
        },
        {
          'id': 'muted-2',
          'packageName': 'example.muted2',
          'appName': 'Other App',
          'timestampMs': now - 1000,
          'isBlocked': true,
          'title': 'Other silenced message',
        },
        {
          'id': 'allowed-1',
          'packageName': 'example.allowed',
          'appName': 'Allowed App',
          'timestampMs': now - 2000,
          'isBlocked': false,
          'title': 'Allowed message',
        },
        {
          'id': 'history-1',
          'packageName': 'example.history',
          'appName': 'History App',
          'timestampMs': now - 3000,
          'isBlocked': false,
          'isHistoryOnly': true,
          'title': 'History message',
        },
      ];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getActivityLog') return jsonEncode(events);
        if (call.method == 'consumePendingDigestOpen') return false;
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      final close = find.byKey(const ValueKey('whats-new-close'));
      if (close.evaluate().isNotEmpty) {
        await tester.tap(close);
        await flushFontsAndSettle(tester);
      }

      final intercepted = find.byKey(const ValueKey('dashboard-intercepted'));
      final permitted = find.byKey(const ValueKey('dashboard-permitted'));
      expect(
        find.descendant(of: intercepted, matching: find.text('2')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: permitted, matching: find.text('1')),
        findsOneWidget,
      );
      events.add({
        'id': 'allowed-2',
        'packageName': 'example.allowed2',
        'appName': 'Second Allowed App',
        'timestampMs': now - 4000,
        'isBlocked': false,
        'title': 'Second allowed message',
      });
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onActivityUpdated'),
        ),
        (_) {},
      );
      await flushFontsAndSettle(tester);
      expect(
        find.descendant(of: permitted, matching: find.text('2')),
        findsOneWidget,
      );
      await tester.tap(intercepted);
      await flushFontsAndSettle(tester);
      expect(
        tester
            .getRect(find.byKey(const ValueKey('activity-filter-silenced')))
            .right,
        lessThanOrEqualTo(size.width),
      );
      expect(find.textContaining('Silenced message'), findsOneWidget);
      expect(find.textContaining('Allowed message'), findsNothing);
      expect(find.textContaining('History message'), findsNothing);

      events.removeAt(1);
      await tester.tap(find.text('Dashboard').last);
      await flushFontsAndSettle(tester);
      expect(
        find.descendant(of: intercepted, matching: find.text('1')),
        findsOneWidget,
      );
      await tester.tap(permitted);
      await flushFontsAndSettle(tester);
      expect(
        tester
            .getRect(find.byKey(const ValueKey('activity-filter-allowed')))
            .right,
        lessThanOrEqualTo(size.width),
      );
      expect(find.textContaining('Allowed message'), findsOneWidget);
      expect(find.textContaining('Silenced message'), findsNothing);
      expect(find.textContaining('History message'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Privacy cards open Activity from standalone settings', (
    tester,
  ) async {
    mockEmptyActivityBridge();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: SettingsScreen(repository: repository, showBackButton: true),
      ),
    );
    await flushFontsAndSettle(tester);
    await openSettingsCategory(tester, 'settings-category-privacy');
    final openActivity = find.byKey(const ValueKey('settings-open-activity'));
    await tester.ensureVisible(openActivity);
    await tester.tap(openActivity);
    await flushFontsAndSettle(tester);
    expect(find.byType(MainNavigationShell), findsOneWidget);
    expect(find.text('Clear Log'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard animates loaded and updated counts', (tester) async {
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final initial = Completer<String>();
    var events = List.generate(
      20,
      (index) => {'id': '$index', 'isBlocked': true},
    );
    var firstRead = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getActivityLog') {
        if (firstRead) {
          firstRead = false;
          return initial.future;
        }
        return jsonEncode(events);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: DashboardScreen(repository: repository, view: DashboardView.home),
      ),
    );
    Finder count() => find.descendant(
      of: find.byKey(const ValueKey('dashboard-count-Intercepted')),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(count()).data, '–');
    initial.complete(jsonEncode(events));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Text>(count()).data, '0');
    expect(tester.widget<Text>(count()).semanticsLabel, '20');
    await tester.pump(const Duration(milliseconds: 250));
    final halfway = int.parse(tester.widget<Text>(count()).data!);
    expect(halfway, greaterThan(0));
    expect(halfway, lessThan(20));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<Text>(count()).data, '20');

    events = List.generate(40, (index) => {'id': '$index', 'isBlocked': true});
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onActivityUpdated'),
      ),
      (_) {},
    );
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Text>(count()).data, '20');
    expect(tester.widget<Text>(count()).semanticsLabel, '40');
    await tester.pump(const Duration(milliseconds: 250));
    final changed = int.parse(tester.widget<Text>(count()).data!);
    expect(changed, greaterThan(20));
    expect(changed, lessThan(40));
    events = List.generate(
      10,
      (index) => {'id': '$index', 'isBlocked': true},
    );
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onActivityUpdated'),
      ),
      (_) {},
    );
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Text>(count()).data, '$changed');
    expect(tester.widget<Text>(count()).semanticsLabel, '10');
    await tester.pump(const Duration(milliseconds: 250));
    expect(int.parse(tester.widget<Text>(count()).data!), lessThan(changed));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<Text>(count()).data, '10');
    await flushFontsAndSettle(tester);
  });

  testWidgets('Dashboard greeting and counts respect reduced motion', (
    tester,
  ) async {
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getActivityLog') {
        return jsonEncode(
          List.generate(20, (index) => {'id': '$index', 'isBlocked': true}),
        );
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Widget dashboard({required bool active, required bool reduced}) =>
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: DashboardScreen(
            repository: repository,
            view: DashboardView.home,
            isActive: active,
          ),
        );

    await tester.pumpWidget(dashboard(active: true, reduced: false));
    await tester.pump();
    final greeting = find.byKey(const ValueKey('dashboard-greeting-icon'));
    Animation<double> animation() =>
        tester
                .widget<AnimatedBuilder>(
                  find.descendant(
                    of: greeting,
                    matching: find.byType(AnimatedBuilder),
                  ),
                )
                .animation
            as Animation<double>;
    expect(animation().value, lessThan(1));
    await tester.pumpWidget(dashboard(active: false, reduced: false));
    expect(animation().value, 1);
    final count = find.descendant(
      of: find.byKey(const ValueKey('dashboard-count-Intercepted')),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(count).data, '20');
    await tester.pumpWidget(dashboard(active: true, reduced: false));
    expect(animation().value, 0);
    expect(tester.widget<Text>(count).data, '20');
    await tester.pumpWidget(dashboard(active: true, reduced: true));
    await tester.pump();
    expect(animation().value, 1);
    expect(tester.widget<Text>(count).data, '20');
    await flushFontsAndSettle(tester);
  });

  testWidgets('Animation preference settles Dashboard greeting and counts', (
    tester,
  ) async {
    final enabled = ValueNotifier(true);
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getActivityLog') {
        return jsonEncode(
          List.generate(20, (index) => {'id': '$index', 'isBlocked': true}),
        );
      }
      return null;
    });
    addTearDown(() {
      enabled.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) => PresentationMotion(
          notifier: enabled,
          child: child!,
        ),
        home: DashboardScreen(repository: repository, view: DashboardView.home),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final greeting = find.byKey(const ValueKey('dashboard-greeting-icon'));
    final animation = tester.widget<AnimatedBuilder>(
      find.descendant(of: greeting, matching: find.byType(AnimatedBuilder)),
    ).animation as Animation<double>;
    expect(animation.value, lessThan(1));
    enabled.value = false;
    await tester.pump();
    expect(animation.value, 1);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('dashboard-count-Intercepted')),
        matching: find.text('20'),
      ),
      findsOneWidget,
    );
    await flushFontsAndSettle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard animations fit enlarged text on a tablet', (
    tester,
  ) async {
    mockEmptyActivityBridge();
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: DashboardScreen(repository: repository, view: DashboardView.home),
      ),
    );
    await flushFontsAndSettle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard reports unavailable activity counts', (tester) async {
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getActivityLog') {
        throw PlatformException(code: 'unavailable');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: DashboardScreen(repository: repository, view: DashboardView.home),
      ),
    );
    await flushFontsAndSettle(tester);
    expect(find.text('Recorded activity unavailable'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('dashboard-intercepted')),
        matching: find.text('–'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'OnboardingScreen displays Step 1 value pillars and advances to Step 2',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapWithTheme(OnboardingScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);

      // Verify Step 1 title and pillars
      expect(find.text('Take back control of your attention'), findsOneWidget);
      expect(find.text('Precision Scheduling'), findsOneWidget);
      expect(find.text('100% On-Device Privacy'), findsOneWidget);
      expect(find.text('Unmanaged Apps Untouched'), findsOneWidget);

      // Tap Get Started
      final getStartedButton = find.text('Get Started');
      expect(getStartedButton, findsOneWidget);
      await tester.tap(getStartedButton);
      await flushFontsAndSettle(tester);

      // Verify Step 2 Notification Access requirement
      expect(find.text('Notification Access is required'), findsOneWidget);
      expect(find.text('Open Android Settings'), findsAtLeastNWidgets(1));
    },
  );

  for (final scenario in [
    (
      name: 'light phone',
      size: const Size(390, 844),
      mode: ThemeMode.light,
      tablet: false,
    ),
    (
      name: 'dark phone',
      size: const Size(390, 844),
      mode: ThemeMode.dark,
      tablet: false,
    ),
    (
      name: 'light tablet',
      size: const Size(800, 1100),
      mode: ThemeMode.light,
      tablet: true,
    ),
    (
      name: 'dark tablet',
      size: const Size(800, 1100),
      mode: ThemeMode.dark,
      tablet: true,
    ),
  ]) {
    testWidgets('Onboarding import page supports ${scenario.name}', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: scenario.mode,
          home: ImportRulesScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);

      expect(find.text('Notiflow'), findsOneWidget);
      expect(find.text('Import Rules'), findsOneWidget);
      expect(find.textContaining('STEP 3 OF 3'), findsOneWidget);
      expect(find.text('Import .notiflow Backup File'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);

      final cardRect = tester.getRect(
        find.byKey(const ValueKey('onboarding-import-card')),
      );
      expect(cardRect.center.dx, closeTo(scenario.size.width / 2, 1));
      expect(cardRect.width, closeTo(scenario.tablet ? 624 : 314, 1));
      expect(cardRect.left, greaterThan(0));
      expect(cardRect.top, greaterThan(0));
      expect(cardRect.right, lessThan(scenario.size.width));
      expect(cardRect.bottom, lessThan(scenario.size.height));
      final importTitle = tester.widget<Text>(
        find.text('Import .notiflow Backup File'),
      );
      expect(importTitle.style?.fontSize, scenario.tablet ? 20 : 15.5);

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(
        scaffold.backgroundColor,
        scenario.mode == ThemeMode.dark
            ? AppTheme.darkBackground
            : AppTheme.lightBackground,
      );

      if (scenario.tablet) {
        expect(find.text('Select .notiflow File'), findsOneWidget);
        expect(find.text('Or Paste Encoded Backup'), findsOneWidget);
        expect(find.textContaining('configure filters'), findsOneWidget);
      } else {
        expect(find.text('Select .notiflow File'), findsNothing);
        expect(find.text('Or Paste Encoded Backup'), findsNothing);
      }

      expect(find.text('Apply Preset & Finish'), findsNothing);
    });
  }

  testWidgets('Paste backup dialog stays usable above the keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetViewInsets();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ImportRulesScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Or Paste Encoded Backup'));
    await flushFontsAndSettle(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '{"example": true}');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Paste Encoded Backup'), findsNothing);
  });

  testWidgets(
    'PermissionScreen displays paused status, reconnection steps, and battery guide',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      mockPlatform.permissionGranted = false;

      await tester.pumpWidget(
        wrapWithTheme(
          PermissionScreen(repository: repository, isInitialSetup: false),
        ),
      );
      await flushFontsAndSettle(tester);

      expect(find.textContaining('ACTION REQUIRED'), findsOneWidget);
      expect(find.text('Notification Access is paused'), findsOneWidget);
      expect(find.text('Quick Reconnection'), findsOneWidget);
      expect(find.text('Using Samsung, Xiaomi, or OnePlus?'), findsOneWidget);
      expect(
        find.widgetWithText(ElevatedButton, 'Open Android Settings'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'DashboardScreen displays Focus Shield Online banner when restored',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          DashboardScreen(
            repository: repository,
            view: DashboardView.home,
            initialShowRestorationBanner: true,
          ),
        ),
      );
      await flushFontsAndSettle(tester);

      expect(find.text('Focus Shield Online'), findsOneWidget);
      expect(find.text('ACCESS RESTORED'), findsOneWidget);
      expect(find.text('Audit Health'), findsOneWidget);
    },
  );

  testWidgets(
    'SettingsScreen renders Focus Shield Active and summary subtitle on first frame when cached',
    (WidgetTester tester) async {
      mockPlatform.permissionGranted = true;
      await repository.refreshNotificationAccess(force: true);
      repository.updateCachedDigestSettings(
        const DigestNotificationSettings(
          enabled: true,
          permissionGranted: true,
          morningMinutes: 420,
          eveningMinutes: 1140,
          weeklyInsightsEnabled: true,
        ),
      );

      await tester.pumpWidget(
        wrapWithTheme(SettingsScreen(repository: repository)),
      );

      // Assert before any async pumpAndSettle so neither banner nor subtitle flashes.
      expect(find.text('Focus Shield Active'), findsOneWidget);
      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.text('Focus Shield Paused'), findsNothing);
      expect(find.text('NEEDS ACCESS'), findsNothing);
      expect(
        find.text('Summaries at 7:00 AM & 7:00 PM · Weekly Insights · Triage'),
        findsOneWidget,
      );
      expect(
        find.text('Unmanaged apps, Catch-up Digest, Weekly Insights, time format'),
        findsNothing,
      );
      await flushFontsAndSettle(tester);
    },
  );

  for (final scenario in [
    (
      name: 'light phone',
      size: const Size(390, 1600),
      mode: ThemeMode.light,
      tablet: false,
    ),
    (
      name: 'dark phone',
      size: const Size(390, 1600),
      mode: ThemeMode.dark,
      tablet: false,
    ),
    (
      name: 'light tablet',
      size: const Size(800, 1600),
      mode: ThemeMode.light,
      tablet: true,
    ),
    (
      name: 'dark tablet',
      size: const Size(800, 1600),
      mode: ThemeMode.dark,
      tablet: true,
    ),
  ]) {
    testWidgets(
      'DashboardScreen overrides section matches design on ${scenario.name}',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getDigest') return '[]';
              return null;
            });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: DashboardScreen(
              repository: repository,
              view: DashboardView.home,
            ),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.textContaining('Botanical Calm'), findsNothing);
        expect(find.text('MANAGED APPS'), findsNothing);
        expect(find.text('All caught up'), findsOneWidget);
        expect(
          find.textContaining(
            RegExp(r'^Good (morning|afternoon|evening|night)$'),
          ),
          findsOneWidget,
        );
        if (scenario.tablet) {
          expect(find.text('Intercepted'), findsOneWidget);
          expect(find.text('Permitted'), findsOneWidget);
        } else {
          expect(find.text('INTERCEPTED'), findsOneWidget);
          expect(find.text('PERMITTED'), findsOneWidget);
          expect(
            find.textContaining(RegExp(r'^(item|items)$')),
            findsNWidgets(2),
          );
        }

        expect(find.text('QUICK MUTE · ALL APPS'), findsOneWidget);
        expect(find.text('QUICK SESSION OVERRIDES'), findsNothing);
        expect(find.text('OVERRIDES'), findsNothing);
        expect(find.text('Mute All (15m)'), findsNothing);

        await tester.tap(find.byKey(const Key('quick_mute_all_30')));
        await flushFontsAndSettle(tester);
        expect(
          repository.getActiveOverride('global_mute')?.durationMinutes,
          30,
        );
        expect(find.text('All apps muted'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'QuickMuteAllCard mutes all apps, shows live status, extends and ends',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        wrapWithTheme(Scaffold(body: QuickMuteAllCard(repository: repository))),
      );
      await flushFontsAndSettle(tester);

      expect(find.text('QUICK MUTE · ALL APPS'), findsOneWidget);
      expect(find.text('All apps muted'), findsNothing);

      await tester.tap(find.byKey(const Key('quick_mute_all_30')));
      await flushFontsAndSettle(tester);
      expect(repository.getActiveOverride('global_mute')?.durationMinutes, 30);
      expect(find.text('All apps muted'), findsOneWidget);
      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.byKey(const Key('quick_mute_all_progress')), findsOneWidget);
      expect(find.byKey(const Key('quick_mute_all_15')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('quick_mute_all_remaining')))
            .data,
        startsWith('30 min left · until '),
      );

      final extendFinder = find.byKey(const Key('quick_mute_all_extend'));
      final endFinder = find.byKey(const Key('quick_mute_all_end'));
      expect(
        find.descendant(
          of: extendFinder,
          matching: find.byIcon(Icons.more_time_rounded),
        ),
        findsOneWidget,
      );
      final stopIconFinder = find.descendant(
        of: endFinder,
        matching: find.byIcon(Icons.stop_circle_outlined),
      );
      expect(stopIconFinder, findsOneWidget);
      expect(tester.widget<Icon>(stopIconFinder).color, AppTheme.darkError);
      expect(
        tester.getTopLeft(extendFinder).dy,
        greaterThan(
          tester
              .getBottomLeft(find.byKey(const Key('quick_mute_all_progress')))
              .dy,
        ),
      );
      expect(
        tester.getTopLeft(endFinder).dy,
        greaterThan(
          tester
              .getBottomLeft(find.byKey(const Key('quick_mute_all_progress')))
              .dy,
        ),
      );

      await tester.tap(extendFinder);
      await flushFontsAndSettle(tester);
      expect(repository.getActiveOverride('global_mute')?.durationMinutes, 45);

      await tester.tap(endFinder);
      await flushFontsAndSettle(tester);
      expect(repository.getActiveOverride('global_mute'), isNull);
      expect(find.byKey(const Key('quick_mute_all_15')), findsOneWidget);

      expect(
        find.byKey(const Key('quick_mute_all_repeat_callers')),
        findsNothing,
      );
      expect(find.text('Silences notifications for a while.'), findsOneWidget);
    },
  );

  for (final scenario in [
    (
      name: 'light',
      theme: AppTheme.lightTheme,
      expectedError: AppTheme.lightError,
      scale: 1.0,
    ),
    (
      name: 'dark',
      theme: AppTheme.darkTheme,
      expectedError: AppTheme.darkError,
      scale: 1.0,
    ),
    (
      name: 'dark-large-text',
      theme: AppTheme.darkTheme,
      expectedError: AppTheme.darkError,
      scale: 1.4,
    ),
  ]) {
    testWidgets(
      'QuickMuteAllCard active card fits 360px phone without overflow (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: scenario.theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scenario.scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(20),
                child: QuickMuteAllCard(repository: repository),
              ),
            ),
          ),
        );
        await flushFontsAndSettle(tester);

        await tester.tap(find.byKey(const Key('quick_mute_all_15')));
        await flushFontsAndSettle(tester);

        expect(find.text('All apps muted'), findsOneWidget);
        expect(find.text('ACTIVE'), findsOneWidget);
        expect(
          find.byKey(const Key('quick_mute_all_progress')),
          findsOneWidget,
        );
        final stopIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('quick_mute_all_end')),
            matching: find.byIcon(Icons.stop_circle_outlined),
          ),
        );
        expect(stopIcon.color, scenario.expectedError);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'SettingsScreen displays Engine status, Zero Telemetry card, and Triage preferences',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapWithTheme(
          SettingsScreen(repository: repository, showBackButton: true),
        ),
      );
      await flushFontsAndSettle(tester);

      expect(find.text('Settings'), findsOneWidget);
      expectHeaderHasNoThemeControls();
      expect(find.textContaining('Focus Shield'), findsOneWidget);
      for (final categoryKey in const [
        'settings-category-saved-rules',
        'settings-category-notifications',
        'settings-category-backup-data',
        'settings-category-privacy',
        'settings-category-about',
      ]) {
        expect(find.byKey(ValueKey(categoryKey)), findsOneWidget);
      }

      await openSettingsCategory(tester, 'settings-category-privacy');
      expect(find.textContaining('Zero Telemetry'), findsOneWidget);
      expect(find.textContaining('ON-DEVICE INTEGRITY'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
      await flushFontsAndSettle(tester);

      await openSettingsCategory(tester, 'settings-category-notifications');
      expect(find.text('TRIAGE & AUTOMATION PREFERENCES'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
      await flushFontsAndSettle(tester);

      await openSettingsCategory(tester, 'settings-category-backup-data');
      expect(find.text('Reset All'), findsAtLeastNWidgets(1));
      await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
      await flushFontsAndSettle(tester);

      expect(find.text('Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Reset All supports cancellation, failure, and retry in Settings',
    (tester) async {
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var resets = 0;
      var fail = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'resetAllData':
            resets++;
            if (fail) throw PlatformException(code: 'RESET_ERROR');
            return null;
          case 'getInsights':
            return jsonEncode({'enabled': true, 'buckets': [], 'coverage': []});
          case 'getDigestSettings':
            return {'enabled': true, 'permissionGranted': true};
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        themeModeNotifier.value = ThemeMode.system;
      });
      await repository.addApp(
        ManagedApp(
          id: 'reset-app',
          packageName: 'com.example.reset',
          displayName: 'Example',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      await tester.pumpWidget(
        wrapWithTheme(
          SettingsScreen(repository: repository, showBackButton: true),
        ),
      );
      await flushFontsAndSettle(tester);
      await openSettingsCategory(tester, 'settings-category-backup-data');
      expect(
        find.byKey(const ValueKey('settings-subpage-back')),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(const Key('settings-reset')));
      await tester.tap(find.byKey(const Key('settings-reset')));
      await tester.pumpAndSettle();
      expect(find.text('Reset All?'), findsOneWidget);
      expect(
        find.textContaining(
          '\u2022 APPS\n\u2022 SCHEDULES\n\u2022 SAVED RULES\n'
          '\u2022 CUSTOM APP CATEGORIES AND MANUAL ASSIGNMENTS\n'
          '\u2022 OVERRIDES\n\u2022 ACTIVITY\n\u2022 DIGEST\n\u2022 INSIGHTS',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('exported backups are not affected'),
        findsOneWidget,
      );
      expect(find.textContaining('Built-in app categories and settings return to their defaults'),
          findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(resets, 0);
      expect(repository.managedApps, hasLength(1));
      expect(
        find.byKey(const ValueKey('settings-subpage-back')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('settings-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset All').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(resets, 1);
      expect(repository.managedApps, hasLength(1));
      expect(
        find.textContaining('Some data may already be cleared'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-subpage-back')),
        findsOneWidget,
      );

      fail = false;
      await tester.tap(find.byKey(const Key('settings-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset All').last);
      await tester.pump();
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(resets, 2);
      expect(repository.managedApps, isEmpty);
      expect(repository.savedTemplates, isEmpty);
      expect(find.byKey(const ValueKey('settings-subpage-back')), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('App data cleared and settings reset.'), findsOneWidget);
    },
  );

  testWidgets(
    'DashboardScreen rules view lists managed apps and handles multi-select delete',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final testApp = ManagedApp(
        id: 'app_test_chat',
        packageName: 'com.test.chat',
        displayName: 'Test Chat',
        enabled: true,
        createdAt: now,
        updatedAt: now,
      );
      await repository.addApp(testApp);

      await tester.pumpWidget(
        wrapWithTheme(DashboardScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);

      // Rules view shows only the managed apps catalog, not the dashboard cards
      expect(find.textContaining('Good '), findsNothing);
      expect(find.text('INTERCEPTED'), findsNothing);
      expect(find.text('Test Chat'), findsOneWidget);

      // Long press on app card to trigger selection mode
      await tester.longPress(find.text('Test Chat'));
      await flushFontsAndSettle(tester);

      expect(find.text('1 Selected'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('rules-reachable-count-select-all')),
          matching: find.text('Deselect all'),
        ),
        findsOneWidget,
      );
      final deleteButton = find.byKey(const ValueKey('rules-delete-selected'));
      expect(deleteButton, findsOneWidget);
      expect(find.text('Delete selected'), findsOneWidget);
      expect(find.byKey(const ValueKey('rules-add-app-fab')), findsNothing);
      expect(find.byKey(const ValueKey('rules-apply-fab')), findsNothing);

      await tester.tap(deleteButton);
      await flushFontsAndSettle(tester);

      // Dialog confirmation
      expect(find.text('Delete 1 Rule?'), findsOneWidget);
      // Tap Delete inside dialog
      await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
      await flushFontsAndSettle(tester);

      // Verify app was deleted
      expect(
        repository.managedApps.any((a) => a.id == 'app_test_chat'),
        isFalse,
      );
    },
  );

  for (final scenario in [
    (size: const Size(390, 844), dark: false, scale: 1.0),
    (size: const Size(390, 844), dark: true, scale: 2.0),
    (size: const Size(800, 1200), dark: false, scale: 1.3),
    (size: const Size(1024, 1100), dark: true, scale: 1.3),
  ]) {
    testWidgets('Rules selection delete FAB at $scenario', (tester) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      for (final name in ['First app', 'Second app']) {
        await repository.addApp(ManagedApp(
          id: name,
          packageName: 'example.$name',
          displayName: name,
          createdAt: now,
          updatedAt: now,
        ));
      }
      await repository.addApp(ManagedApp(
        id: 'paused',
        packageName: 'example.paused',
        displayName: 'Paused app',
        enabled: false,
        createdAt: now,
        updatedAt: now,
      ));
      await tester.pumpWidget(
        MaterialApp(
          theme: scenario.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scenario.scale),
            ),
            child: child!,
          ),
          home: DashboardScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      final add = find.byKey(const ValueKey('rules-add-app-fab'));
      final apply = find.byKey(const ValueKey('rules-apply-fab'));
      final delete = find.byKey(const ValueKey('rules-delete-selected'));
      expect(add, findsOneWidget);
      expect(apply, findsOneWidget);
      final headers = [
        'rules-resting-count',
        'rules-reachable-count',
        'rules-unavailable-count',
      ];
      final labels = ['RESTING NOW', 'CAN REACH YOU', 'PAUSED & UNAVAILABLE'];
      final headerHeights = {
        for (final header in headers)
          header: tester.getSize(find.byKey(ValueKey('$header-header'))).height,
      };
      final headingOffsets = {
        for (var i = 0; i < headers.length; i++)
          labels[i]: tester.getTopLeft(find.text(labels[i])).dy -
              tester.getTopLeft(find.byKey(ValueKey('${headers[i]}-header'))).dy,
      };
      void expectStableHeadings() {
        for (var i = 0; i < headers.length; i++) {
          final header = find.byKey(ValueKey('${headers[i]}-header'));
          final label = labels[i];
          expect(
            tester.getSize(header).height,
            closeTo(headerHeights[headers[i]]!, 0.01),
            reason: '${headers[i]} should not grow in selection mode',
          );
          expect(
            tester.getTopLeft(find.text(label)).dy - tester.getTopLeft(header).dy,
            closeTo(headingOffsets[label]!, 0.01),
            reason: '$label should retain its position within the heading',
          );
        }
      }
      await tester.longPress(find.text('First app'));
      await flushFontsAndSettle(tester);
      expectStableHeadings();
      expect(add, findsNothing);
      expect(apply, findsNothing);
      expect(delete, findsOneWidget);
      expect(find.text('1 Selected'), findsNothing);
      final button = tester.widget<FloatingActionButton>(delete);
      final colors = Theme.of(tester.element(delete)).colorScheme;
      expect(button.backgroundColor, colors.error);
      expect(button.foregroundColor, colors.onError);
      expect(button.tooltip, 'Delete selected');
      expect(tester.getTopRight(delete).dx, closeTo(scenario.size.width - 16, 1));
      expect(tester.getBottomLeft(delete).dy, lessThan(scenario.size.height));
      expect(tester.getSize(delete).height, greaterThanOrEqualTo(48));
      final emptySection = find.byKey(
        const ValueKey('rules-resting-count-select-all'),
      );
      expect(tester.widget<TextButton>(emptySection).onPressed, isNull);
      final selectSection = find.byKey(
        const ValueKey('rules-reachable-count-select-all'),
      );
      await tester.ensureVisible(selectSection);
      expect(
        tester.getTopRight(selectSection).dx,
        closeTo(scenario.size.width - (scenario.size.width < 600 ? 16 : 24), 1),
      );
      final pausedAction = find.byKey(
        const ValueKey('rules-unavailable-count-select-all'),
      );
      await tester.ensureVisible(pausedAction);
      expect(
        tester.getTopRight(pausedAction).dx,
        closeTo(scenario.size.width - (scenario.size.width < 600 ? 16 : 24), 1),
      );
      await tester.tap(delete);
      await flushFontsAndSettle(tester);
      expect(find.text('Delete 1 Rule?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await flushFontsAndSettle(tester);
      expect(repository.managedApps, hasLength(3));
      expect(delete, findsOneWidget);
      await tester.ensureVisible(selectSection);
      await tester.tap(selectSection);
      await flushFontsAndSettle(tester);
      await tester.tap(delete);
      await flushFontsAndSettle(tester);
      expect(find.text('Delete 2 Rules?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await flushFontsAndSettle(tester);
      expectStableHeadings();
      await tester.tap(selectSection);
      await flushFontsAndSettle(tester);
      expect(delete, findsNothing);
      expect(add, findsOneWidget);
      expect(apply, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(390, 844), const Size(800, 1200)]) {
    testWidgets('Rules delete FAB avoids navigation at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      await repository.addApp(ManagedApp(
        id: 'selection-app',
        packageName: 'example.selection',
        displayName: 'Selection app',
        createdAt: now,
        updatedAt: now,
      ));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(
            repository: repository,
            initialIndex: MainNavigationShell.rulesTab,
          ),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.longPress(find.text('Selection app'));
      await flushFontsAndSettle(tester);
      final delete = find.byKey(const ValueKey('rules-delete-selected'));
      expect(tester.getTopRight(delete).dx, closeTo(size.width - 16, 1));
      if (size.width < 600) {
        expect(
          tester.getBottomLeft(delete).dy,
          lessThanOrEqualTo(tester.getTopLeft(find.byType(AppToastBottomBar)).dy),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Rules section selection is independent across groups', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    final now = DateTime.now();
    for (final group in ['resting', 'reachable', 'paused']) {
      for (var i = 0; i < 2; i++) {
        final id = '$group$i';
        await repository.addApp(ManagedApp(
          id: id,
          packageName: 'example.$id',
          displayName: '$group $i',
          enabled: group != 'paused',
          createdAt: now,
          updatedAt: now,
        ));
        if (group == 'resting') {
          await repository.saveRule(
            ScheduleRule(
              id: 'rule-$id',
              appId: id,
              mode: ScheduleMode.allDayBlock,
              startTime: const TimeOfDayValue(hour: 0, minute: 0),
              endTime: const TimeOfDayValue(hour: 23, minute: 59),
              daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
              createdAt: now,
              updatedAt: now,
            ),
            autoSaveTemplate: false,
          );
        }
      }
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: DashboardScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    Finder action(String section) => find.byKey(
      ValueKey('rules-$section-count-select-all'),
    );
    Future<void> expectSelectedCount(int count) async {
      await tester.tap(find.byKey(const ValueKey('rules-delete-selected')));
      await flushFontsAndSettle(tester);
      expect(find.text('Delete $count ${count == 1 ? 'Rule' : 'Rules'}?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await flushFontsAndSettle(tester);
    }
    expect(action('resting'), findsNothing);
    await tester.longPress(find.text('resting 0'));
    await flushFontsAndSettle(tester);
    await expectSelectedCount(1);
    expect(tester.getSemantics(action('resting')).label,
        contains('Select all resting now apps'));
    await tester.tap(action('resting'));
    await flushFontsAndSettle(tester);
    await expectSelectedCount(2);
    expect(find.descendant(
      of: action('resting'),
      matching: find.text('Deselect all'),
    ), findsOneWidget);
    await tester.tap(action('reachable'));
    await flushFontsAndSettle(tester);
    await expectSelectedCount(4);
    await tester.tap(action('unavailable'));
    await flushFontsAndSettle(tester);
    await expectSelectedCount(6);
    await tester.tap(action('resting'));
    await flushFontsAndSettle(tester);
    await expectSelectedCount(4);
    expect(find.descendant(
      of: action('resting'),
      matching: find.text('Select all'),
    ), findsOneWidget);
    expect(find.descendant(
      of: action('reachable'),
      matching: find.text('Deselect all'),
    ), findsOneWidget);
    await tester.tap(action('reachable'));
    await flushFontsAndSettle(tester);
    await expectSelectedCount(2);
    await tester.tap(action('unavailable'));
    await flushFontsAndSettle(tester);
    expect(action('resting'), findsNothing);
    expect(find.byKey(const ValueKey('rules-delete-selected')), findsNothing);
    expect(find.byKey(const ValueKey('rules-add-app-fab')), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final size in [const Size(390, 844), const Size(800, 1100)]) {
      testWidgets(
        'Header transition softens only scrolled content ($mode, $size)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          final controller = ScrollController();
          addTearDown(() {
            controller.dispose();
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });
          var tappedItem = -1;
          var headerTaps = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: Scaffold(
                appBar: StitchHeader(
                  title: 'Settings',
                  showThemeToggle: false,
                  actions: [
                    IconButton(
                      key: const ValueKey('header-action'),
                      onPressed: () => headerTaps++,
                      icon: const Icon(Icons.settings),
                    ),
                  ],
                ),
                body: HeaderScrollTransition(
                  child: ListView.builder(
                    controller: controller,
                    itemExtent: 64,
                    itemCount: 40,
                    itemBuilder: (_, i) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => tappedItem = i,
                      child: Text('Item $i'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await flushFontsAndSettle(tester);
          final fade = find.byKey(const ValueKey('header-scroll-fade'));
          double opacity() =>
              tester.renderObject<RenderAnimatedOpacity>(fade).opacity.value;
          final headerRect = tester.getRect(find.byType(StitchHeader));
          final listRect = tester.getRect(find.byType(ListView));
          final firstRect = tester.getRect(find.text('Item 0'));
          expect(opacity(), 0);

          controller.jumpTo(140);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 75));
          expect(opacity(), inExclusiveRange(0, 1));
          await tester.pumpAndSettle();
          expect(opacity(), 1);
          expect(tester.getRect(fade).height, 24);
          expect(tester.getRect(fade).top, listRect.top);
          expect(tester.getRect(find.byType(StitchHeader)), headerRect);
          // The softened strip must not intercept taps on the list underneath.
          await tester.tapAt(Offset(listRect.left + 20, listRect.top + 18));
          expect(tappedItem, 2);
          await tester.tap(find.byKey(const ValueKey('header-action')));
          expect(headerTaps, 1);

          controller.jumpTo(0);
          await tester.pumpAndSettle();
          expect(opacity(), 0);
          expect(tester.getRect(find.text('Item 0')), firstRect);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('History app sheet follows the app theme ($mode, $size)', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await repository.startHistoryOnly(
          packageName: 'com.fresh',
          displayName: 'Fresh App',
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: mode,
            home: DashboardScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('history-app-com.fresh')));
        await flushFontsAndSettle(tester);

        final sheet = find.byKey(const ValueKey('app-action-sheet'));
        final decoration =
            tester.widget<Container>(sheet).decoration! as BoxDecoration;
        final isDark = mode == ThemeMode.dark;
        expect(
          decoration.color,
          isDark
              ? AppTheme.darkSurfaceContainerLow
              : AppTheme.lightSurfaceContainerLow,
        );
        final title = tester.widget<Text>(
          find.descendant(of: sheet, matching: find.text('Fresh App')),
        );
        expect(title.style!.fontFamily, contains('Newsreader'));
        expect(
          title.style!.color,
          isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface,
        );
        final label = tester.widget<Text>(find.text('Add rules'));
        expect(label.style!.fontFamily, contains('PlusJakartaSans'));
        expect(label.style!.color, title.style!.color);
        expect(tester.getSize(sheet).width, lessThanOrEqualTo(560));
        expect(
          tester.getRect(find.text('Delete recorded history')).bottom,
          lessThanOrEqualTo(size.height),
        );

        await tester.tap(find.byKey(const ValueKey('history-action-add-rules')));
        await tester.pump();
        await flushFontsAndSettle(tester);
        expect(find.byType(ScheduleEditorScreen), findsOneWidget);
        expect(repository.managedApps, isEmpty);
        expect(repository.historyApps.single.packageName, 'com.fresh');
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final size in [const Size(390, 844), const Size(1024, 1100)]) {
    testWidgets('Settings uses installed app version metadata ($size)', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final metadata = Completer<Map<String, String>>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getAppVersion') return metadata.future;
            return null;
          });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        wrapWithTheme(SettingsScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);
      final isTablet = size.width >= 900;
      await openSettingsCategory(tester, 'settings-category-about');
      await tester.ensureVisible(
        isTablet
            ? find.text('Notiflow Loading version...')
            : find.byKey(const ValueKey('settings-version-footer')),
      );
      metadata.complete({'version': '9.8.7', 'buildNumber': '321'});
      await flushFontsAndSettle(tester);
      expect(find.textContaining('1.6.0'), findsNothing);
      if (isTablet) {
        expect(find.text('Notiflow v9.8.7'), findsOneWidget);
        expect(find.textContaining('Build 321 '), findsOneWidget);
      } else {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('settings-version-footer')),
            matching: find.text('v9.8.7'),
          ),
          findsOneWidget,
        );
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey('settings-licenses')),
      );
      await tester.tap(find.byKey(const ValueKey('settings-licenses')));
      await tester.pump();
      await flushFontsAndSettle(tester);
      expect(
        tester.widget<LicensePage>(find.byType(LicensePage)).applicationVersion,
        'v9.8.7',
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final malformed in [false, true]) {
    testWidgets(
      'Settings reports unavailable version instead of stale data (malformed: $malformed)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getAppVersion') {
                if (malformed) return {'version': '9.8.7'};
                throw PlatformException(code: 'APP_VERSION_UNAVAILABLE');
              }
              return null;
            });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });
        await tester.pumpWidget(
          wrapWithTheme(SettingsScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);
        await openSettingsCategory(tester, 'settings-category-about');
        final footer = find.byKey(const ValueKey('settings-version-footer'));
        await tester.scrollUntilVisible(footer, 400);
        expect(
          find.descendant(
            of: footer,
            matching: find.text('Version unavailable'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('v1.6.'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scenario in [
    (
      size: const Size(390, 844),
      availability: 1,
      versionAvailable: true,
      message: 'Notiflow is up to date (v9.8.7).',
    ),
    (
      size: const Size(1024, 1100),
      availability: 1,
      versionAvailable: false,
      message: 'Notiflow is up to date.',
    ),
    (
      size: const Size(390, 844),
      availability: -1,
      versionAvailable: true,
      message: 'Unable to check for updates. Please try again later.',
    ),
    (
      size: const Size(390, 844),
      availability: 0,
      versionAvailable: true,
      message: 'Unable to check for updates. Please try again later.',
    ),
  ]) {
    testWidgets('Update check reports actual status and version: $scenario', (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      const bridge = MethodChannel('com.notificationhandler/bridge');
      const updates = MethodChannel('com.notificationhandler/app_updates');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'getAppVersion') {
          if (!scenario.versionAvailable) {
            throw PlatformException(code: 'APP_VERSION_UNAVAILABLE');
          }
          return {'version': '9.8.7', 'buildNumber': '321'};
        }
        return null;
      });
      messenger.setMockMethodCallHandler(updates, (call) async {
        if (scenario.availability == -1) {
          throw PlatformException(code: 'PLAY_UNAVAILABLE');
        }
        return {
          'updateAvailability': scenario.availability,
          'immediateAllowed': false,
          'flexibleAllowed': false,
          'availableVersionCode': null,
          'installStatus': 0,
          'packageName': 'com.notificationhandler.notification_handler',
          'clientVersionStalenessDays': null,
          'updatePriority': 0,
        };
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(bridge, null);
        messenger.setMockMethodCallHandler(updates, null);
      });
      await tester.pumpWidget(
        wrapWithTheme(SettingsScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);
      final isTablet = scenario.size.width >= 900;
      await openSettingsCategory(tester, 'settings-category-about');
      final check = find.byKey(
        ValueKey(
          isTablet ? 'settings-check-updates' : 'settings-version-footer',
        ),
      );
      await tester.scrollUntilVisible(
        check,
        400,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(check);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(scenario.message), findsOneWidget);
      if (!isTablet) {
        expect(find.text('Check for updates'), findsNothing);
      }
      expect(find.textContaining('v1.6.1'), findsNothing);
      await pumpFor(tester, const Duration(seconds: 5));
    });
  }

  for (final scenario in [
    (size: const Size(390, 844), mode: ThemeMode.light),
    (size: const Size(390, 844), mode: ThemeMode.dark),
    (size: const Size(1024, 1100), mode: ThemeMode.light),
    (size: const Size(1024, 1100), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      "Settings opens What's New and navigates to History: $scenario",
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getAppVersion')
            return {'version': '1.6.3', 'buildNumber': '13'};
          return null;
        });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(channel, null);
        });
        WhatsNewDestination? destination;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(
              repository: repository,
              onWhatsNewDestination: (value) => destination = value,
            ),
          ),
        );
        await flushFontsAndSettle(tester);
        await openSettingsCategory(tester, 'settings-category-about');
        await tester.tap(find.byKey(const ValueKey('settings-whats-new')));
        await flushFontsAndSettle(tester);
        final sheet = find.byKey(const ValueKey('whats-new-sheet'));
        expect(sheet, findsOneWidget);
        expect(tester.getSize(sheet).width, lessThanOrEqualTo(560));
        expect(find.text('Version 1.6.3'), findsOneWidget);
        expect(find.text('Call-control options removed'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('whats-new-history')).first);
        await flushFontsAndSettle(tester);
        expect(destination, WhatsNewDestination.history);
        expect(sheet, findsNothing);
        if (scenario.size.width < 900) {
          expect(
            find.byKey(const ValueKey('settings-subpage-back')),
            findsNothing,
          );
          await openSettingsCategory(tester, 'settings-category-about');
        }
        await tester.tap(find.byKey(const ValueKey('settings-whats-new')));
        await flushFontsAndSettle(tester);
        expect(sheet, findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('whats-new-close')));
        await flushFontsAndSettle(tester);
      },
    );
  }

  for (final scenario in [
    (size: const Size(390, 844), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(390, 844), mode: ThemeMode.dark, scale: 1.5),
    (size: const Size(1024, 1100), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(1024, 1100), mode: ThemeMode.dark, scale: 1.0),
  ]) {
    testWidgets("What's New retains previous Play release: $scenario", (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      WhatsNewDestination? destination;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: scenario.mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scenario.scale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  destination = await showWhatsNewSheet(context, version: '1.6.8');
                },
                child: const Text('Open release notes'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open release notes'));
      await flushFontsAndSettle(tester);
      final previous = find.byKey(const ValueKey('whats-new-previous'));
      await tester.ensureVisible(previous);
      expect(find.text('Previous highlights'), findsOneWidget);
      expect(find.text('Version 1.6.8'), findsOneWidget);
      await tester.tap(previous);
      await flushFontsAndSettle(tester);
      expect(find.text('Quick Mute home-screen widget'), findsOneWidget);
      expect(
        find.descendant(
          of: previous,
          matching: find.byWidgetPredicate((widget) {
            if (widget is! Material || widget.shape is! Border) return false;
            final border = widget.shape! as Border;
            return border.top.style == BorderStyle.solid &&
                border.bottom.style == BorderStyle.none;
          }),
        ),
        findsOneWidget,
      );
      final dashboardAction = find.descendant(
        of: previous,
        matching: find.text('Open Dashboard'),
      ).first;
      await tester.ensureVisible(dashboardAction);
      await tester.tap(dashboardAction);
      await flushFontsAndSettle(tester);
      expect(destination, WhatsNewDestination.dashboard);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    "What's New waits for version metadata when opened from Settings",
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final version = Completer<Map<String, String>>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getAppVersion') return version.future;
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        wrapWithTheme(SettingsScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);
      await openSettingsCategory(tester, 'settings-category-about');
      await tester.tap(find.byKey(const ValueKey('settings-whats-new')));
      await tester.tap(find.byKey(const ValueKey('settings-whats-new')));
      await tester.pump();
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      version.complete({'version': '1.6.3', 'buildNumber': '13'});
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
    },
  );

  testWidgets(
    "What's New waits for startup permission and shows once per version",
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final permission = Completer<bool>();
      var version = '1.6.3';
      var buildNumber = '13';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getAppVersion')
          return {'version': version, 'buildNumber': buildNumber};
        if (call.method == 'requestNotificationPermissionOnStartup')
          return permission.future;
        if (call.method == 'consumePendingDigestOpen') return false;
        return null;
      });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        messenger.setMockMethodCallHandler(channel, null);
      });
      Widget shell() => MaterialApp(
        theme: AppTheme.lightTheme,
        home: MainNavigationShell(repository: repository),
      );
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      permission.complete(false);
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.3'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(whatsNewSeenVersionKey), '1.6.3');
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      buildNumber = '14';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      version = '1.6.4';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.4'), findsOneWidget);
      expect(find.text('Categorized Settings'), findsOneWidget);
      expect(find.text('Tab-scoped Clear Log'), findsOneWidget);
      expect(find.text('Call-control options removed'), findsNothing);
      expect(
        find.text('Release notes are not available for this version.'),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      version = '1.6.5';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.5'), findsOneWidget);
      expect(find.text('Customizable Daily Catch-up Summary'), findsOneWidget);
      expect(find.text('Sunday Insights Summary'), findsOneWidget);
      expect(find.text('Clearer summary controls'), findsOneWidget);
      expect(
        find.text('Release notes are not available for this version.'),
        findsNothing,
      );
      expect(find.text('Categorized Settings'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      version = '1.6.6';
      buildNumber = '16';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.6'), findsOneWidget);
      expect(find.text('Sensitive content protection'), findsOneWidget);
      expect(
        find.textContaining(
          'Detection is not guaranteed. Existing records and imported backups stay unchanged.',
        ),
        findsOneWidget,
      );
      expect(find.text('Digest that keeps up'), findsOneWidget);
      expect(find.text('Clear active Digest entries'), findsOneWidget);
      expect(find.text('Follow Notiflow'), findsOneWidget);
      expect(prefs.getString(whatsNewSeenVersionKey), '1.6.6');
      expect(
        find.text('Release notes are not available for this version.'),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      version = '1.6.7';
      buildNumber = '17';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.7'), findsOneWidget);
      expect(find.text('Quick Mute home-screen widget'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('whats-new-sheet')),
          matching: find.text('Weekly Insights'),
        ),
        findsOneWidget,
      );
      expect(find.text('Digest that keeps up'), findsOneWidget);
      expect(find.text('Clear active Digest entries'), findsOneWidget);
      expect(find.text('Follow Notiflow'), findsOneWidget);
      expect(find.text('Customizable Daily Catch-up Summary'), findsOneWidget);
      expect(find.text('Sunday Insights Summary'), findsOneWidget);
      expect(find.text('Clearer summary controls'), findsOneWidget);
      expect(find.text('Categorized Settings'), findsOneWidget);
      expect(find.text('Tab-scoped Clear Log'), findsOneWidget);
      expect(find.text('Refreshed Quick Mute card'), findsOneWidget);
      expect(find.text('Saved Rules & Rate Notiflow'), findsOneWidget);
      expect(prefs.getString(whatsNewSeenVersionKey), '1.6.7');
      expect(
        find.text('Release notes are not available for this version.'),
        findsNothing,
      );
      await tester.ensureVisible(find.text('Saved Rules & Rate Notiflow'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('whats-new-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      version = '1.6.8';
      buildNumber = '18';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.8'), findsOneWidget);
      expect(find.text('Encrypted local database'), findsOneWidget);
      expect(find.text('Separate Rules and History apps'), findsOneWidget);
      expect(find.text('Clearer weekly comparison'), findsOneWidget);
      expect(find.text('Previous highlights'), findsOneWidget);
      expect(prefs.getString(whatsNewSeenVersionKey), '1.6.8');
      expect(
        find.text('Release notes are not available for this version.'),
        findsNothing,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('whats-new-previous')));
      await tester.tap(find.byKey(const ValueKey('whats-new-previous')));
      await flushFontsAndSettle(tester);
      for (final title in [
        'Quick Mute home-screen widget',
        'Weekly Insights',
        'Digest that keeps up',
        'Clear active Digest entries',
        'Follow Notiflow',
        'Customizable Daily Catch-up Summary',
        'Sunday Insights Summary',
        'Clearer summary controls',
        'Categorized Settings',
        'Tab-scoped Clear Log',
        'Refreshed Quick Mute card',
        'Saved Rules & Rate Notiflow',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('whats-new-previous')),
            matching: find.text(title),
          ),
          findsOneWidget,
          reason: '$title remains in the previous release',
        );
      }
      await tester.ensureVisible(find.byKey(const ValueKey('whats-new-close')));
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      version = '1.6.9';
      buildNumber = '19';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.9'), findsOneWidget);
      expect(find.text('Privacy information in Settings'), findsOneWidget);
      expect(find.text('Encrypted local database'), findsOneWidget);
      expect(find.text('Separate Rules and History apps'), findsOneWidget);
      expect(find.text('Clearer weekly comparison'), findsOneWidget);
      expect(find.text('Previous highlights'), findsOneWidget);
      expect(prefs.getString(whatsNewSeenVersionKey), '1.6.9');
      expect(
        find.text('Release notes are not available for this version.'),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      version = '1.6.10';
      buildNumber = '20';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.10'), findsOneWidget);
      expect(find.text('Permanent block mode'), findsOneWidget);
      expect(find.text('Overnight Quick Mute'), findsOneWidget);
      expect(
        find.textContaining("window. Hold the button to customize your hours."),
        findsOneWidget,
      );
      expect(find.text('Dual Apps & exact-open'), findsOneWidget);
      expect(find.text('Previous highlights'), findsOneWidget);
      expect(prefs.getString(whatsNewSeenVersionKey), '1.6.10');
      expect(
        find.text('Release notes are not available for this version.'),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      version = '1.6.11';
      buildNumber = '21';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.6.11'), findsOneWidget);
      expect(find.text('VIP People'), findsOneWidget);
      expect(find.text('Permanent block mode'), findsOneWidget);
      expect(prefs.getString(whatsNewSeenVersionKey), '1.6.11');
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
      version = '1.7.0';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(shell());
      await flushFontsAndSettle(tester);
      expect(find.text('Version 1.7.0'), findsOneWidget);
      expect(
        find.text('Release notes are not available for this version.'),
        findsOneWidget,
      );
      expect(find.text('Customizable Daily Catch-up Summary'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await flushFontsAndSettle(tester);
    },
  );

  testWidgets("What's New opens History in the existing navigation shell", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getAppVersion')
        return {'version': '1.6.3', 'buildNumber': '13'};
      if (call.method == 'consumePendingDigestOpen') return false;
      return null;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MainNavigationShell(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('whats-new-history')).first);
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
    expect(
      find.byKey(const ValueKey('history-manage-apps-fab')),
      findsOneWidget,
    );
    expect(find.byType(MainNavigationShell), findsOneWidget);
  });

  testWidgets("What's New previous highlights open Digest", (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getAppVersion')
        return {'version': '1.6.3', 'buildNumber': '13'};
      if (call.method == 'consumePendingDigestOpen') return false;
      return null;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MainNavigationShell(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    expect(find.text('Previous highlights'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('whats-new-previous')));
    await flushFontsAndSettle(tester);
    final digest = find.byKey(const ValueKey('whats-new-digest'));
    await tester.ensureVisible(digest);
    await tester.tap(digest);
    await flushFontsAndSettle(tester);
    expect(find.textContaining('Nothing to catch up on'), findsOneWidget);
    expect(find.byType(MainNavigationShell), findsOneWidget);
  });

  testWidgets('Overview widgets open Apps on startup and Digest on a warm tap', (
    tester,
  ) async {
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? destination = 'apps';
    var reviews = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'consumePendingWidgetDestination') {
        final value = destination;
        destination = null;
        return value;
      }
      if (call.method == 'getActivityLog' || call.method == 'getDigest') {
        return '[]';
      }
      if (call.method == 'markDigestReviewed') reviews++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MainNavigationShell(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    expect(find.text('History'), findsOneWidget);
    expect(destination, isNull);

    destination = 'digest';
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('openWidget'),
      ),
      (_) {},
    );
    await flushFontsAndSettle(tester);
    expect(find.textContaining('Nothing to catch up on'), findsOneWidget);
    expect(destination, isNull);
    expect(reviews, 0);
  });

  testWidgets("What's New defers to a pending Digest destination", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getAppVersion')
        return {'version': '1.6.3', 'buildNumber': '13'};
      if (call.method == 'consumePendingDigestOpen') return true;
      return null;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MainNavigationShell(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    expect(find.textContaining('Nothing to catch up on'), findsOneWidget);
    expect(find.byKey(const ValueKey('whats-new-sheet')), findsNothing);
    await tester.tap(find.text('Dashboard').last);
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('whats-new-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('whats-new-close')));
    await flushFontsAndSettle(tester);
  });

  testWidgets(
    'Header transition restores scroll state, respects reduced motion and clears after resize',
    (tester) async {
      final controller = ScrollController(initialScrollOffset: 140);
      final count = ValueNotifier(40);
      addTearDown(controller.dispose);
      addTearDown(count.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: HeaderScrollTransition(
                child: ValueListenableBuilder<int>(
                  valueListenable: count,
                  builder: (_, items, _) => ListView.builder(
                    controller: controller,
                    itemCount: items,
                    itemExtent: 64,
                    itemBuilder: (_, i) => Text('Item $i'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final fade = find.byKey(const ValueKey('header-scroll-fade'));
      double opacity() =>
          tester.renderObject<RenderAnimatedOpacity>(fade).opacity.value;
      expect(opacity(), 1);
      controller.jumpTo(0);
      await tester.pump();
      expect(opacity(), 0);
      controller.jumpTo(140);
      await tester.pump();
      expect(opacity(), 1);
      count.value = 2;
      await tester.pumpAndSettle();
      expect(controller.offset, 0);
      expect(opacity(), 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Header transition ignores horizontal filter scrolling', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeaderScrollTransition(
            child: ListView(
              children: [
                SizedBox(
                  height: 100,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < 20; i++)
                        SizedBox(width: 120, child: Text('Filter $i')),
                    ],
                  ),
                ),
                const SizedBox(height: 1400),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.drag(find.text('Filter 0'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    final fade = find.byKey(const ValueKey('header-scroll-fade'));
    expect(tester.renderObject<RenderAnimatedOpacity>(fade).opacity.value, 0);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(390, 1000), const Size(800, 1100)]) {
    testWidgets(
      'History grouping respects intervening recorded activity ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const timestamp = 1795000000000;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'getActivityLog') return null;
          return jsonEncode([
            for (var i = 0; i < 4; i++)
              {
                'id': '$i',
                'packageName': i == 2
                    ? 'com.example.other'
                    : 'com.example.chat',
                'appName': i == 2 ? 'Other app' : 'Chat app',
                'timestampMs': timestamp - i * 60000,
                'isBlocked': false,
                'isHistoryOnly': i != 2,
                'title': 'Same chat',
                'message': 'Message $i',
              },
          ]);
        });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(channel, null);
        });
        final activityKey = GlobalKey<ActivityScreenState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: ActivityScreen(key: activityKey, repository: repository),
            ),
          ),
        );
        await flushFontsAndSettle(tester);
        activityKey.currentState!.showHistory();
        await flushFontsAndSettle(tester);
        expect(
          find.byKey(ValueKey('log-com.example.chat|${timestamp - 60000}')),
          findsWidgets,
        );
        expect(
          find.byKey(ValueKey('log-com.example.chat|${timestamp - 3 * 60000}')),
          findsWidgets,
        );
        expect(find.textContaining('2 messages'), findsOneWidget);
        expect(find.text('Other app'), findsNothing);
      },
    );

    testWidgets(
      'History source replaces delivery status in its badge ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method != 'getActivityLog') return null;
              return jsonEncode([
                for (var i = 0; i < 3; i++)
                  {
                    'id': '$i',
                    'packageName': 'com.example.history',
                    'appName': 'History App',
                    'timestampMs': 1795000000000 - i * 60000,
                    'isBlocked': i == 1,
                    if (i < 2) 'isHistoryOnly': true,
                    'title': [
                      'History allowed',
                      'History silenced',
                      'Rules allowed',
                    ][i],
                    'message': 'Message $i',
                  },
              ]);
            });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });
        await repository.startHistoryOnly(
          packageName: 'com.example.history',
          displayName: 'History App',
        );
        await tester.pumpWidget(
          wrapWithTheme(ActivityScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);

        expect(find.text('HISTORY'), findsNWidgets(2));
        expect(
          find.byKey(const ValueKey('history-manage-apps-fab')),
          findsNothing,
        );
        final all = find.byKey(const ValueKey('activity-filter-all'));
        final digest = find.byKey(const ValueKey('activity-filter-digest'));
        final history = find.byKey(const ValueKey('activity-filter-history'));
        final silenced = find.byKey(const ValueKey('activity-filter-silenced'));
        final allowed = find.byKey(const ValueKey('activity-filter-allowed'));
        expect(
          tester.getTopLeft(all).dx,
          lessThan(tester.getTopLeft(digest).dx),
        );
        expect(
          tester.getTopLeft(digest).dx,
          lessThan(tester.getTopLeft(history).dx),
        );
        expect(
          tester.getTopLeft(history).dx,
          lessThan(tester.getTopLeft(silenced).dx),
        );
        expect(
          tester.getTopLeft(silenced).dx,
          lessThan(tester.getTopLeft(allowed).dx),
        );
        expect(
          find.descendant(
            of: allowed,
            matching: find.text(size.width < 600 ? 'Allowed 1' : '1'),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(allowed);
        await tester.tap(allowed);
        await flushFontsAndSettle(tester);
        expect(find.textContaining('Rules allowed'), findsOneWidget);
        expect(find.textContaining('History allowed'), findsNothing);
        expect(find.text('HISTORY'), findsNothing);

        await tester.ensureVisible(history);
        await tester.tap(history);
        await flushFontsAndSettle(tester);
        expect(find.textContaining('Rules allowed'), findsNothing);
        expect(find.textContaining('History allowed'), findsOneWidget);
        expect(find.textContaining('History silenced'), findsOneWidget);
        expect(find.text('HISTORY'), findsNWidgets(2));
        expect(
          find.byKey(const ValueKey('history-manage-apps-fab')),
          findsOneWidget,
        );
        await repository.stopHistoryOnly(repository.historyApps.single.id);
        await flushFontsAndSettle(tester);
        expect(find.text('HISTORY'), findsNWidgets(2));

        await tester.ensureVisible(silenced);
        await tester.tap(silenced);
        await flushFontsAndSettle(tester);
        expect(find.textContaining('History silenced'), findsOneWidget);
        expect(find.textContaining('History allowed'), findsNothing);
        expect(find.text('HISTORY'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('history-manage-apps-fab')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'History Manage apps button animates and opens the picker ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method != 'getActivityLog') return null;
              return jsonEncode([
                for (var i = 0; i < 40; i++)
                  {
                    'id': '$i',
                    'packageName': 'com.example.history',
                    'appName': 'History App',
                    'timestampMs': 1795000000000 - i * 60000,
                    'isBlocked': false,
                    'isHistoryOnly': true,
                    'title': 'Message $i',
                  },
              ]);
            });
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });
        await tester.pumpWidget(
          wrapWithTheme(ActivityScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('activity-filter-history')));
        await flushFontsAndSettle(tester);
        final fab = find.byKey(const ValueKey('history-manage-apps-fab'));
        final original = tester.getRect(fab);
        final scroll = find.byType(ListView).last;
        await tester.drag(scroll, const Offset(0, -180));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getSize(fab).width, inExclusiveRange(60, original.width));
        expect(tester.getRect(fab).right, closeTo(original.right, 0.01));
        await tester.pumpAndSettle();
        expect(tester.getSize(fab).width, closeTo(60, 0.01));
        await tester.drag(scroll, const Offset(0, 100));
        await tester.pumpAndSettle();
        expect(tester.getSize(fab).width, closeTo(original.width, 0.01));
        await tester.tap(fab);
        await flushFontsAndSettle(tester);
        expect(find.text('Manage history apps'), findsOneWidget);
        expect(
          tester
              .widget<AddAppsScreen>(find.byType(AddAppsScreen))
              .historyManagement,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Rules Add cancellation and History promotion preserve recording ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        mockPlatform.installedApps = const [
          DiscoveredAppInfo(
            packageName: 'com.example.history',
            displayName: 'History App',
          ),
        ];
        await tester.pumpWidget(
          wrapWithTheme(AddAppsScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);
        await tester.tap(
          find.byKey(const ValueKey('add-app-com.example.history')),
        );
        await flushFontsAndSettle(tester);
        expect(repository.allManagedApps, isEmpty);
        expect(find.byType(ScheduleEditorScreen), findsOneWidget);
        Navigator.of(tester.element(find.byType(ScheduleEditorScreen))).pop();
        await flushFontsAndSettle(tester);
        expect(repository.allManagedApps, isEmpty);
        await repository.startHistoryOnly(
          packageName: 'com.example.history',
          displayName: 'History App',
        );
        await tester.pump();
        final id = repository.historyApps.single.id;
        expect(find.text('History on'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('add-app-com.example.history')),
        );
        await flushFontsAndSettle(tester);
        expect(find.byType(ScheduleEditorScreen), findsOneWidget);
        expect(repository.historyApps.single.id, id);
        Navigator.of(tester.element(find.byType(ScheduleEditorScreen))).pop();
        await flushFontsAndSettle(tester);
        expect(repository.historyApps.single.id, id);
        expect(repository.schedules, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'History checkboxes add recording without changing existing paused rules apps',
    (tester) async {
      mockPlatform.installedApps = const [
        DiscoveredAppInfo(packageName: 'com.fresh', displayName: 'Fresh'),
        DiscoveredAppInfo(packageName: 'com.rules', displayName: 'Rules App'),
      ];
      await repository.addApp(
        ManagedApp(
          id: 'rules',
          packageName: 'com.rules',
          displayName: 'Rules App',
          enabled: false,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      await tester.pumpWidget(
        wrapWithTheme(
          AddAppsScreen(repository: repository, historyManagement: true),
        ),
      );
      await flushFontsAndSettle(tester);
      expect(find.text('Using rules'), findsOneWidget);
      expect(find.text('Manage'), findsNothing);
      expect(
        find.byKey(const ValueKey('history-toggle-com.rules')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('history-toggle-com.fresh')));
      await flushFontsAndSettle(tester);
      expect(repository.historyApps.single.packageName, 'com.fresh');
      expect(repository.managedApps.single.enabled, isFalse);
      expect(repository.schedules, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Apps NF-006 sorts and immediately regroups History picker', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    mockPlatform.installedApps = const [
      DiscoveredAppInfo(packageName: 'com.zulu', displayName: 'Zulu'),
      DiscoveredAppInfo(packageName: 'com.beta', displayName: 'Beta'),
      DiscoveredAppInfo(packageName: 'com.alpha', displayName: 'Alpha'),
    ];
    await repository.startHistoryOnly(packageName: 'com.zulu', displayName: 'Zulu');
    await tester.pumpWidget(wrapWithTheme(
      AddAppsScreen(repository: repository, historyManagement: true),
    ));
    await flushFontsAndSettle(tester);
    double y(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(y('Zulu'), lessThan(y('Alpha')));
    expect(y('Alpha'), lessThan(y('Beta')));
    await tester.tap(find.byKey(const ValueKey('history-toggle-com.beta')));
    await flushFontsAndSettle(tester);
    expect(y('Beta'), lessThan(y('Zulu')));
    expect(y('Zulu'), lessThan(y('Alpha')));
    expect(find.byTooltip('Manage history'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Apps NF-006 saves a new rule and promotes History on save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    mockPlatform.installedApps = const [
      DiscoveredAppInfo(packageName: 'com.new', displayName: 'New App'),
      DiscoveredAppInfo(packageName: 'com.history', displayName: 'History App'),
    ];
    await repository.startHistoryOnly(
      packageName: 'com.history',
      displayName: 'History App',
    );
    final historyId = repository.historyApps.single.id;
    await tester.pumpWidget(wrapWithTheme(AddAppsScreen(repository: repository)));
    await flushFontsAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.new')));
    await flushFontsAndSettle(tester);
    expect(repository.managedApps, isEmpty);
    await tester.tap(find.byKey(const ValueKey('schedule-save-fab')));
    await flushFontsAndSettle(tester);
    expect(repository.managedApps.single.displayName, 'New App');
    expect(repository.schedules.single.appId, repository.managedApps.single.id);
    expect(find.byType(AppDetailsScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-details-done-fab')));
    await flushFontsAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('add-app-com.history')));
    await flushFontsAndSettle(tester);
    expect(repository.historyApps.single.id, historyId);
    await tester.tap(find.byKey(const ValueKey('schedule-save-fab')));
    await flushFontsAndSettle(tester);
    expect(repository.historyApps, isEmpty);
    expect(repository.managedApps.where((a) => a.id == historyId), hasLength(1));
    expect(repository.schedules.where((rule) => rule.appId == historyId), hasLength(1));
    expect(find.byType(AppDetailsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Apps NF-006 gates Apply rules and resets tab on navigation', (
    tester,
  ) async {
    await repository.startHistoryOnly(packageName: 'com.history', displayName: 'History App');
    await tester.pumpWidget(wrapWithTheme(
      MainNavigationShell(repository: repository, initialIndex: MainNavigationShell.rulesTab),
    ));
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('rules-apply-fab')), findsOneWidget);
    await tester.tap(find.text('History'));
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('rules-apply-fab')), findsNothing);
    expect(find.byKey(const ValueKey('history-app-com.history')), findsOneWidget);
    await tester.tap(find.text('Dashboard').last);
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Apps').last);
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('rules-apply-fab')), findsOneWidget);
    expect(find.byKey(const ValueKey('history-app-com.history')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Apps tabs show section counts and preserve selection', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      wrapWithTheme(DashboardScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);

    final tabs = find.byKey(const ValueKey('apps-mode-selector'));
    final rulesTab = find.byKey(const ValueKey('apps-mode-Rules'));
    final historyTab = find.byKey(const ValueKey('apps-mode-History'));
    expect(tester.getSemantics(rulesTab).hasFlag(ui.SemanticsFlag.isSelected), isTrue);
    expect(tester.getSemantics(historyTab).hasFlag(ui.SemanticsFlag.isSelected), isFalse);
    final rulesCount = find.byKey(const ValueKey('rules-reachable-count'));
    final historyCount = find.byKey(const ValueKey('managed-apps-count'));
    expect(find.text('RESTING NOW'), findsOneWidget);
    expect(find.text('CAN REACH YOU'), findsOneWidget);
    expect(tester.widget<Text>(rulesCount).data, '0');
    expect(find.descendant(of: tabs, matching: find.text('0')), findsNothing);
    expect(find.descendant(of: tabs, matching: find.byIcon(Icons.check)), findsNothing);

    final now = DateTime(2026);
    await repository.addApp(ManagedApp(
      id: 'rule-app',
      packageName: 'com.rule',
      displayName: 'Rule App',
      createdAt: now,
      updatedAt: now,
    ));
    await repository.startHistoryOnly(
      packageName: 'com.history.one',
      displayName: 'History One',
    );
    await repository.startHistoryOnly(
      packageName: 'com.history.two',
      displayName: 'History Two',
    );
    await flushFontsAndSettle(tester);
    expect(tester.widget<Text>(rulesCount).data, '1');
    expect(find.descendant(of: tabs, matching: find.text('1')), findsNothing);

    await tester.ensureVisible(find.text('Rule App'));
    await tester.longPress(find.text('Rule App'));
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('rules-delete-selected')), findsOneWidget);
    await tester.ensureVisible(rulesTab);
    await tester.tap(rulesTab);
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('rules-delete-selected')), findsOneWidget);

    await tester.tap(find.text('History'));
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('rules-delete-selected')), findsNothing);
    expect(tester.getSemantics(rulesTab).hasFlag(ui.SemanticsFlag.isSelected), isFalse);
    expect(tester.getSemantics(historyTab).hasFlag(ui.SemanticsFlag.isSelected), isTrue);
    expect(find.text('MANAGED APPS'), findsOneWidget);
    expect(tester.widget<Text>(historyCount).data, '2');
    expect(find.descendant(of: tabs, matching: find.text('2')), findsNothing);
    expect(find.descendant(of: tabs, matching: find.byIcon(Icons.check)), findsNothing);

    await repository.stopHistoryOnly(repository.historyApps.first.id);
    await flushFontsAndSettle(tester);
    expect(tester.widget<Text>(historyCount).data, '1');
    await repository.stopHistoryOnly(repository.historyApps.single.id);
    await flushFontsAndSettle(tester);
    expect(tester.widget<Text>(historyCount).data, '0');
    expect(find.text('No apps recording history yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('Apps Rules groups current status and keeps cross-section selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    for (final (id, name, enabled) in [
      ('muted', 'Muted App', true),
      ('allowed', 'Allowed App', true),
      ('paused', 'Paused App', false),
      ('gone', 'Gone App', true),
    ]) {
      await repository.addApp(ManagedApp(
        id: id,
        packageName: 'example.$id',
        displayName: name,
        enabled: enabled,
        createdAt: now,
        updatedAt: now,
      ));
    }
    await repository.saveRule(
      ScheduleRule(
        id: 'mute-rule',
        appId: 'muted',
        mode: ScheduleMode.allDayBlock,
        startTime: const TimeOfDayValue(hour: 0, minute: 0),
        endTime: const TimeOfDayValue(hour: 23, minute: 59),
        daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
        createdAt: now,
        updatedAt: now,
      ),
      autoSaveTemplate: false,
    );
    mockPlatform.uninstalledPackages = {'example.gone'};
    await tester.runAsync(
      () => InstalledAppsCache.instance.checkInstalled(['example.gone']),
    );
    await tester.pumpWidget(
      wrapWithTheme(DashboardScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);

    expect(tester.widget<Text>(find.byKey(const ValueKey('rules-resting-count'))).data, '1');
    expect(tester.widget<Text>(find.byKey(const ValueKey('rules-reachable-count'))).data, '1');
    expect(tester.widget<Text>(find.byKey(const ValueKey('rules-unavailable-count'))).data, '2');
    expect(
      tester.getTopLeft(find.text('RESTING NOW')).dy,
      lessThan(tester.getTopLeft(find.text('Muted App')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Muted App')).dy,
      lessThan(tester.getTopLeft(find.text('CAN REACH YOU')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Allowed App')).dy,
      lessThan(tester.getTopLeft(find.text('PAUSED & UNAVAILABLE')).dy),
    );
    expect(find.text('PAUSED'), findsOneWidget);
    expect(find.text('UNINSTALLED'), findsOneWidget);

    await tester.ensureVisible(find.text('Muted App'));
    await tester.longPress(find.text('Muted App'));
    await flushFontsAndSettle(tester);
    await tester.ensureVisible(find.text('Allowed App'));
    await tester.tap(find.text('Allowed App'));
    await flushFontsAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('rules-delete-selected')));
    await flushFontsAndSettle(tester);
    expect(find.text('Delete 2 Rules?'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await flushFontsAndSettle(tester);

    await repository.setTemporaryMute(
      appId: 'allowed',
      duration: const Duration(minutes: 10),
    );
    await flushFontsAndSettle(tester);
    expect(tester.widget<Text>(find.byKey(const ValueKey('rules-resting-count'))).data, '2');
    expect(tester.widget<Text>(find.byKey(const ValueKey('rules-reachable-count'))).data, '0');
    await tester.tap(find.byKey(const ValueKey('rules-delete-selected')));
    await flushFontsAndSettle(tester);
    expect(find.text('Delete 2 Rules?'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await flushFontsAndSettle(tester);
    expect(find.text('Allowed App'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Apps Rules refreshes when a temporary mute expires', (
    tester,
  ) async {
    final now = DateTime.now();
    await repository.addApp(ManagedApp(
      id: 'temporary',
      packageName: 'example.temporary',
      displayName: 'Temporary App',
      createdAt: now,
      updatedAt: now,
    ));
    await repository.setTemporaryMute(
      appId: 'temporary',
      duration: const Duration(seconds: 3),
    );
    await tester.pumpWidget(
      wrapWithTheme(DashboardScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);
    final restingCount = find.byKey(const ValueKey('rules-resting-count'));
    final reachableCount = find.byKey(const ValueKey('rules-reachable-count'));
    expect(tester.widget<Text>(restingCount).data, '1');
    expect(tester.widget<Text>(reachableCount).data, '0');

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3200)),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(tester.widget<Text>(restingCount).data, '0');
    expect(tester.widget<Text>(reachableCount).data, '1');
    expect(find.text('ALLOWED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets('Apps selector slides and respects reduced motion: $reduceMotion', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
            ),
            child: child!,
          ),
          home: DashboardScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      final indicator = find.byKey(const ValueKey('apps-mode-indicator'));
      final rules = find.byKey(const ValueKey('apps-mode-Rules'));
      final history = find.byKey(const ValueKey('apps-mode-History'));
      final historyLabel = find.descendant(of: history, matching: find.text('History'));
      final colors = Theme.of(tester.element(history)).colorScheme;
      final start = tester.getTopLeft(rules).dx;
      final end = tester.getTopLeft(history).dx;
      expect(tester.getTopLeft(indicator).dx, closeTo(start, 0.1));
      expect(tester.widget<Text>(historyLabel).style!.color, colors.onSurfaceVariant);

      await tester.tap(history);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final forward = tester.getTopLeft(indicator).dx;
      if (reduceMotion) {
        expect(forward, closeTo(end, 0.1));
        expect(tester.widget<Text>(historyLabel).style!.color, colors.onPrimary);
      } else {
        expect(forward, greaterThan(start));
        expect(forward, lessThan(end));
        expect(tester.widget<Text>(historyLabel).style!.color, isNot(colors.onSurfaceVariant));
        expect(tester.widget<Text>(historyLabel).style!.color, isNot(colors.onPrimary));
      }
      await tester.pump(const Duration(milliseconds: 150));
      final beforeReversal = tester.getTopLeft(indicator).dx;
      if (reduceMotion) {
        expect(beforeReversal, closeTo(end, 0.1));
      } else {
        expect(beforeReversal, greaterThan(forward));
        expect(beforeReversal, lessThan(end));
      }

      await tester.tap(rules);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final interrupted = tester.getTopLeft(indicator).dx;
      if (reduceMotion) {
        expect(interrupted, closeTo(start, 0.1));
      } else {
        expect(interrupted, lessThan(beforeReversal));
        expect(interrupted, greaterThan(start));
      }
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(indicator).dx, closeTo(start, 0.1));

      await tester.tap(history);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      if (!reduceMotion) {
        expect(tester.getTopLeft(indicator).dx, lessThan(end));
      }
      await tester.pump(const Duration(milliseconds: 150));
      if (!reduceMotion) {
        expect(tester.getTopLeft(indicator).dx, lessThan(end));
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(indicator).dx, closeTo(end, 0.1));
      await tester.tap(rules);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      if (reduceMotion) {
        expect(tester.getTopLeft(indicator).dx, closeTo(start, 0.1));
      } else {
        expect(tester.getTopLeft(indicator).dx, lessThan(end));
        expect(tester.getTopLeft(indicator).dx, greaterThan(start));
      }
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(indicator).dx, closeTo(start, 0.1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Animation preference snaps and restores Apps selector motion', (
    tester,
  ) async {
    final enabled = ValueNotifier(true);
    addTearDown(enabled.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) => PresentationMotion(
          notifier: enabled,
          child: child!,
        ),
        home: DashboardScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    final indicator = find.byKey(const ValueKey('apps-mode-indicator'));
    final rules = find.byKey(const ValueKey('apps-mode-Rules'));
    final history = find.byKey(const ValueKey('apps-mode-History'));
    final start = tester.getTopLeft(rules).dx;
    final end = tester.getTopLeft(history).dx;
    await tester.tap(history);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(indicator).dx, greaterThan(start));
    expect(tester.getTopLeft(indicator).dx, lessThan(end));
    enabled.value = false;
    await tester.pump();
    expect(tester.getTopLeft(indicator).dx, closeTo(end, 0.1));
    await tester.tap(rules);
    await tester.pump();
    expect(tester.getTopLeft(indicator).dx, closeTo(start, 0.1));
    enabled.value = true;
    await tester.pump();
    await tester.tap(history);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(indicator).dx, greaterThan(start));
    expect(tester.getTopLeft(indicator).dx, lessThan(end));
    await flushFontsAndSettle(tester);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(390, 844),
    const Size(800, 1200),
    const Size(1024, 1100),
  ]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('Apps cards share their design at $size in $mode', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final now = DateTime(2026);
        await repository.addApp(ManagedApp(
          id: 'rules-app',
          packageName: 'com.rules',
          displayName: 'A very long Rules application name',
          createdAt: now,
          updatedAt: now,
        ));
        await repository.startHistoryOnly(
          packageName: 'com.history',
          displayName: 'A very long History application name',
        );
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
            ),
            child: child!,
          ),
          home: DashboardScreen(repository: repository),
        ));
        await flushFontsAndSettle(tester);
        final tabs = find.byKey(const ValueKey('apps-mode-selector'));
        final rulesCount = find.byKey(const ValueKey('rules-reachable-count'));
        final historyCount = find.byKey(const ValueKey('managed-apps-count'));
        expect(tester.widget<Text>(rulesCount).data, '1');
        expect(find.descendant(of: tabs, matching: find.byIcon(Icons.check)), findsNothing);
        final rulesTab = find.byKey(const ValueKey('apps-mode-Rules'));
        final historyTab = find.byKey(const ValueKey('apps-mode-History'));
        final colors = Theme.of(tester.element(tabs)).colorScheme;
        final track = tester.widget<Container>(tabs).decoration! as BoxDecoration;
        expect(
          track.border,
          Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
        );
        expect(tester.getSize(rulesTab).width, tester.getSize(historyTab).width);
        expect(tester.getSize(rulesTab).height, greaterThanOrEqualTo(48));
        expect(
          tester.widget<TextButton>(rulesTab).style!.shape!.resolve({}),
          isA<StadiumBorder>(),
        );
        expect(
          (tester.widget<DecoratedBox>(
            find.byKey(const ValueKey('apps-mode-indicator')),
          ).decoration as ShapeDecoration).color,
          colors.primary,
        );
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('apps-mode-indicator'))).dx,
          closeTo(tester.getTopLeft(rulesTab).dx, 0.1),
        );
        final rulesCard = find.byKey(const ValueKey('rules-app-com.rules'));
        final rulesSurface = tester.widget<AnimatedContainer>(
          find.descendant(of: rulesCard, matching: find.byType(AnimatedContainer)).first,
        );
        final rulesSize = tester.getSize(rulesCard);
        final rulesName = tester.widget<Text>(
          find.text('A very long Rules application name'),
        );
        expect(find.descendant(of: rulesCard, matching: find.byType(StitchSwitch)), findsOneWidget);
        await tester.tap(find.text('History'));
        await flushFontsAndSettle(tester);
        expect(
          (tester.widget<Container>(tabs).decoration! as BoxDecoration).border,
          track.border,
        );
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('apps-mode-indicator'))).dx,
          closeTo(tester.getTopLeft(historyTab).dx, 0.1),
        );
        expect(tester.widget<Text>(historyCount).data, '1');
        expect(find.descendant(of: tabs, matching: find.byIcon(Icons.check)), findsNothing);
        final historyCard = find.byKey(const ValueKey('history-app-com.history'));
        final historySurface = tester.widget<AnimatedContainer>(
          find.descendant(of: historyCard, matching: find.byType(AnimatedContainer)).first,
        );
        final historyName = tester.widget<Text>(
          find.text('A very long History application name'),
        );
        expect(tester.getSize(historyCard), rulesSize);
        expect(historySurface.decoration, rulesSurface.decoration);
        expect(historySurface.padding, rulesSurface.padding);
        expect(historyName.style, rulesName.style);
        expect(find.descendant(of: historyCard, matching: find.byType(StitchSwitch)), findsNothing);
        expect(find.text('HISTORY ON'), findsOneWidget);
        await tester.tap(historyCard);
        await flushFontsAndSettle(tester);
        expect(find.text('Stop recording'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Apps NF-006 supports enlarged text on $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await repository.startHistoryOnly(
        packageName: 'com.history',
        displayName: 'History App',
      );
      mockPlatform.installedApps = const [
        DiscoveredAppInfo(packageName: 'com.history', displayName: 'History App'),
        DiscoveredAppInfo(packageName: 'com.other', displayName: 'Other App'),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
          ),
          child: child!,
        ),
        home: DashboardScreen(repository: repository),
      ));
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('History'));
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('history-app-com.history')));
      await flushFontsAndSettle(tester);
      expect(find.text('Add rules'), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byKey(const ValueKey('app-action-sheet')))).pop();
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('history-add-app-fab')));
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('history-toggle-com.history')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'History manager separates stop from confirmed deletion and reports errors',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final deletes = <String>[];
      var failDeletion = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'deleteHistoryForApp') {
              if (failDeletion)
                throw PlatformException(
                  code: 'FAILED',
                  message: 'History could not be deleted',
                );
              deletes.add((call.arguments as Map)['packageName'] as String);
            }
            return null;
          });
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      // Missing from the installed list: still removable in the manager.
      await repository.startHistoryOnly(
        packageName: 'com.example.history',
        displayName: 'History App',
      );
      await tester.pumpWidget(
        wrapWithTheme(
          DashboardScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('History'));
      await flushFontsAndSettle(tester);
      final manage = find.byKey(
        const ValueKey('history-app-com.example.history'),
      );
      await tester.tap(manage);
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('history-action-delete')));
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Cancel'));
      await flushFontsAndSettle(tester);
      expect(deletes, isEmpty);
      expect(repository.historyApps, hasLength(1));

      Future<void> requestDeletion() async {
        await tester.tap(manage);
        await flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('history-action-delete')));
        await flushFontsAndSettle(tester);
        expect(deletes, isEmpty);
        await tester.tap(find.byKey(const ValueKey('history-delete-confirm')));
        await tester.pump();
        await pumpFor(tester, const Duration(milliseconds: 350));
      }

      await requestDeletion();
      expect(find.text('History could not be deleted'), findsOneWidget);
      expect(repository.historyApps, hasLength(1));
      failDeletion = false;
      await requestDeletion();
      expect(deletes, ['com.example.history']);
      expect(repository.historyApps, hasLength(1));
      await tester.tap(manage);
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('history-action-stop')));
      await flushFontsAndSettle(tester);
      expect(repository.historyApps, isEmpty);
      expect(deletes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ActivityScreen displays Clear Log button in events section and handles empty state',
    (WidgetTester tester) async {
      mockEmptyActivityBridge();
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapWithTheme(ActivityScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);

      // Verify exactly one Clear Log button exists (in Events section)
      expect(find.text('Clear Log'), findsOneWidget);
      expect(find.text('Privacy Node'), findsNothing);
      expect(find.text('LOCAL'), findsNothing);

      // Tap Clear Log button when empty
      await tester.tap(find.text('Clear Log'));
      await pumpFor(tester, const Duration(milliseconds: 500));

      // Verify empty state toast
      expect(find.text('Activity log is already empty.'), findsOneWidget);
      await tester.pumpAndSettle();
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('ActivityScreen phone layout matches design ($mode)', (
      WidgetTester tester,
    ) async {
      mockEmptyActivityBridge();
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          home: Scaffold(body: ActivityScreen(repository: repository)),
        ),
      );
      await flushFontsAndSettle(tester);

      expect(find.textContaining('Recorded'), findsOneWidget);
      expect(find.text('Clear Log'), findsOneWidget);
      expect(find.text('All caught up'), findsOneWidget);
      expect(find.text('Intercepted'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final use24h in [false, true]) {
    testWidgets(
      'ActivityScreen record card uses compact text and date-time (24h: $use24h)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 1600);
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final ts = DateTime(2026, 9, 12, 23, 40);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getActivityLog') {
                return jsonEncode([
                  {
                    'packageName': 'com.whatsapp',
                    'appName': 'WhatsApp',
                    'timestampMs': ts.millisecondsSinceEpoch,
                    'isBlocked': true,
                    'title': 'Sunil AP 401',
                    'message': 'Hii',
                  },
                ]);
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await repository.setUse24HourFormat(use24h);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: ActivityScreen(repository: repository)),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(
          find.text(use24h ? '12 Sept, 23:40' : '12 Sept, 11:40 PM'),
          findsOneWidget,
        );
        double size(String t) =>
            tester.widget<Text>(find.text(t)).style!.fontSize!;
        FontWeight? weight(String t) =>
            tester.widget<Text>(find.text(t)).style!.fontWeight;
        for (final t in ['WhatsApp', 'Sunil AP 401', 'Hii']) {
          expect(size(t), 13);
        }
        expect(weight('Sunil AP 401'), FontWeight.w700);
        expect(weight('Hii'), FontWeight.w400);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Activity displays updated legacy reasons without changing notification text',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      const channel = MethodChannel('com.notificationhandler/bridge');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getActivityLog') {
              return jsonEncode([
                {
                  'id': 'legacy-history',
                  'packageName': 'com.chat',
                  'appName': 'Chat',
                  'timestampMs': DateTime.now().millisecondsSinceEpoch,
                  'isBlocked': false,
                  'isHistoryOnly': true,
                  'message': 'Hello; goodbye',
                  'reason': 'Recorded for history; no app-specific rules',
                },
              ]);
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: ActivityScreen(repository: repository)),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Hello; goodbye'));
      await tester.pumpAndSettle();
      expect(
        find.text('Recorded for history, no app-specific rules'),
        findsOneWidget,
      );
      expect(
        find.text('Recorded for history; no app-specific rules'),
        findsNothing,
      );
      expect(find.text('Hello; goodbye'), findsWidgets);
      await tester.binding.handlePopRoute();
      await flushFontsAndSettle(tester);
      final allowed = find.byKey(const ValueKey('activity-filter-allowed'));
      expect(
        find.descendant(of: allowed, matching: find.text('Allowed 0')),
        findsOneWidget,
      );
      await tester.ensureVisible(allowed);
      await tester.tap(allowed);
      await flushFontsAndSettle(tester);
      expect(find.text('Hello; goodbye'), findsNothing);
      expect(find.text('HISTORY'), findsNothing);
      final history = find.byKey(const ValueKey('activity-filter-history'));
      await tester.ensureVisible(history);
      await tester.tap(history);
      await flushFontsAndSettle(tester);
      expect(find.text('Hello; goodbye'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Activity log groups messages from one person into one card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final ts = DateTime(2026, 9, 12, 23, 40).millisecondsSinceEpoch;
    Map<String, dynamic> msg(int minutesAgo, String text) => {
      'packageName': 'com.whatsapp',
      'appName': 'WhatsApp',
      'timestampMs': ts - minutesAgo * 60000,
      'isBlocked': true,
      'title': 'Sunil',
      'message': text,
      'conversationKey': 'sunil@lid',
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getActivityLog') {
            return jsonEncode([
              msg(0, 'Third'),
              msg(5, 'Second'),
              msg(10, 'First'),
            ]);
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await repository.setUse24HourFormat(true);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: ActivityScreen(repository: repository)),
      ),
    );
    await flushFontsAndSettle(tester);

    expect(find.text('12 Sept, 23:40 · 3 messages'), findsOneWidget);
    expect(find.text('1 Event'), findsOneWidget);
    // Collapsed: only the latest message.
    expect(find.text('Third'), findsOneWidget);
    expect(find.text('First'), findsNothing);
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);

    // The arrow expands the card in place, oldest message first.
    await tester.tap(find.byIcon(Icons.expand_more_rounded));
    await tester.pumpAndSettle();
    final dy = [
      for (final t in ['First', 'Second', 'Third'])
        tester.getTopLeft(find.text(t)).dy,
    ];
    expect(dy[0] < dy[1] && dy[1] < dy[2], isTrue);
    expect(find.text('23:30'), findsNothing);

    await tester.tap(find.byIcon(Icons.expand_less_rounded));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);

    // Tapping the card itself opens the details sheet with every message.
    await tester.tap(find.text('Third'));
    await tester.pumpAndSettle();
    expect(find.text('Sunil · 3 messages'), findsOneWidget);
    expect(find.text('First'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 900), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 900), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 1300), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 1300), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Activity log resolves original icons and displays allowed and silenced events (${scenario.name})',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final icon = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
        );
        mockPlatform.installedApps = [
          DiscoveredAppInfo(
            packageName: 'com.whatsapp',
            displayName: 'WhatsApp',
            iconBytes: icon,
          ),
        ];
        final now = DateTime.now();
        await repository.addApp(
          ManagedApp(
            id: 'whatsapp',
            packageName: 'com.whatsapp',
            displayName: 'WhatsApp',
            enabled: false,
            createdAt: now,
            updatedAt: now,
          ),
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getActivityLog') {
                return jsonEncode([
                  for (final blocked in [false, true])
                    {
                      'packageName': 'com.whatsapp',
                      'timestampMs': now.millisecondsSinceEpoch,
                      'isBlocked': blocked,
                      'title': blocked ? 'Muted message' : 'Paused app message',
                      'message': 'Notification body',
                    },
                ]);
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: Scaffold(body: ActivityScreen(repository: repository)),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.textContaining('Paused app message'), findsOneWidget);
        expect(find.textContaining('Muted message'), findsOneWidget);
        final images = tester.widgetList<Image>(find.byType(Image)).toList();
        expect(images, hasLength(2));
        for (final image in images) {
          expect((image.image as MemoryImage).bytes, icon);
          expect(image.width, scenario.size.width < 600 ? 34 : 42);
          expect(image.height, scenario.size.width < 600 ? 34 : 42);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await flushFontsAndSettle(tester);
      },
    );
  }

  for (final scenario in [
    (
      name: 'light phone',
      size: const Size(390, 900),
      mode: ThemeMode.light,
      tablet: false,
    ),
    (
      name: 'dark phone',
      size: const Size(390, 900),
      mode: ThemeMode.dark,
      tablet: false,
    ),
    (
      name: 'light tablet',
      size: const Size(1024, 900),
      mode: ThemeMode.light,
      tablet: true,
    ),
    (
      name: 'dark tablet',
      size: const Size(1024, 900),
      mode: ThemeMode.dark,
      tablet: true,
    ),
  ]) {
    testWidgets(
      'MainNavigationShell nav icons match design on ${scenario.name}',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: MainNavigationShell(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        for (final label in ['Dashboard', 'Apps', 'Activity', 'Settings']) {
          expect(find.text(label), findsWidgets);
        }
        expect(find.text('Rules'), findsNothing);
        // Dashboard is the start tab.
        expect(find.byKey(const Key('digest_overview_card')), findsOneWidget);
        final labels = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .where(
              (d) => const [
                'Dashboard',
                'Rules',
                'Apps',
                'Activity',
                'Settings',
              ].contains(d),
            )
            .toList();
        expect(labels, ['Dashboard', 'Apps', 'Activity', 'Settings']);
        if (scenario.tablet) {
          expect(find.byType(SvgPicture), findsNothing);
          expect(find.byIcon(Icons.dashboard_outlined), findsOneWidget);
          expect(find.byIcon(Icons.tune), findsOneWidget);
          expect(
            find.byIcon(Icons.notifications_active_outlined),
            findsOneWidget,
          );
        } else {
          expect(find.byType(SvgPicture), findsNWidgets(4));
          expect(find.byIcon(Icons.tune_rounded), findsNothing);
          final floatingBar = find.byKey(
            const ValueKey('phone-floating-nav-bar'),
          );
          expect(floatingBar, findsOneWidget);
          final barRect = tester.getRect(floatingBar);
          expect(barRect.left, closeTo(16, 1));
          expect(barRect.right, closeTo(scenario.size.width - 16, 1));
          final decoration =
              tester.widget<Container>(floatingBar).decoration!
                  as BoxDecoration;
          expect(decoration.borderRadius, BorderRadius.circular(32));
        }

        await tester.tap(find.text('Settings').last);
        await flushFontsAndSettle(tester);
        expect(find.text('Settings'), findsWidgets);

        await tester.tap(find.text('Apps').last);
        await flushFontsAndSettle(tester);
        expect(
          tester.widget<StitchHeader>(find.byType(StitchHeader)).title,
          'Apps',
        );
        expect(find.text('RESTING NOW'), findsOneWidget);

        // Add Apps opens as its own page from Apps.
        await tester.tap(find.text('Add Apps').first);
        await flushFontsAndSettle(tester);
        expect(find.byType(AddAppsScreen), findsOneWidget);
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        navigator.pop();
        await flushFontsAndSettle(tester);
        expect(find.byType(AddAppsScreen), findsNothing);
        expect(find.text('RESTING NOW'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Phone floating navigation is transparent around the pill and clears Dashboard cards',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockEmptyActivityBridge();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);

      final floatingBar = find.byKey(
        const ValueKey('phone-floating-nav-bar'),
      );
      final navigationScaffold = find
          .ancestor(of: floatingBar, matching: find.byType(Scaffold))
          .first;
      expect(tester.widget<Scaffold>(navigationScaffold).extendBody, isTrue);

      await tester.tap(
        find.descendant(of: floatingBar, matching: find.text('Activity')),
      );
      await flushFontsAndSettle(tester);
      expect(
        tester.widgetList<SafeArea>(find.byType(SafeArea)).any(
          (safeArea) => !safeArea.bottom,
        ),
        isTrue,
      );
      await tester.tap(
        find.descendant(of: floatingBar, matching: find.text('Dashboard')),
      );
      await flushFontsAndSettle(tester);

      final scrollable = find.byType(Scrollable).first;
      final barRect = tester.getRect(floatingBar);
      expect(
        tester.getRect(scrollable).bottom,
        greaterThan(barRect.top),
      );
      await tester.drag(scrollable, const Offset(0, -4000));
      await tester.pumpAndSettle();

      final insights = find.byKey(const ValueKey('dashboard-insights'));
      expect(insights, findsOneWidget);
      expect(tester.getRect(insights).bottom, lessThanOrEqualTo(barRect.top));
      expect(
        barRect.top - tester.getRect(insights).bottom,
        lessThanOrEqualTo(20),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Phone floating actions clear navigation in $mode', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      mockEmptyActivityBridge();
      final now = DateTime.now();
      const channel = MethodChannel('com.notificationhandler/bridge');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getDigest') return '[]';
            if (call.method == 'getActivityLog') {
              return jsonEncode([
                for (var i = 0; i < 20; i++)
                  {
                    'packageName': 'example.history$i',
                    'appName': 'History app $i',
                    'timestampMs':
                        now.subtract(Duration(minutes: i)).millisecondsSinceEpoch,
                    'isHistoryOnly': true,
                    'isBlocked': false,
                    'title': 'History message $i',
                    'message': 'Recorded message',
                  },
              ]);
            }
            return null;
          });
      for (var i = 0; i < 12; i++) {
        await repository.addApp(ManagedApp(
          id: 'overlay-app-$i',
          packageName: 'example.overlay$i',
          displayName: 'Overlay app $i',
          createdAt: now,
          updatedAt: now,
        ));
      }
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: mode,
        home: MainNavigationShell(
          repository: repository,
          initialIndex: MainNavigationShell.rulesTab,
        ),
      ));
      await flushFontsAndSettle(tester);
      final bar = find.byKey(const ValueKey('phone-floating-nav-bar'));
      final barTop = tester.getTopLeft(bar).dy;
      void expectActionAboveBar(String key) {
        final bottom = tester.getBottomLeft(find.byKey(ValueKey(key))).dy;
        expect(barTop - bottom, inInclusiveRange(12, 24));
      }

      expectActionAboveBar('rules-apply-fab');
      expect(
        tester.getBottomLeft(find.byKey(const ValueKey('rules-add-app-fab'))).dy,
        lessThan(barTop),
      );
      final appsScrollable = find.byType(Scrollable).first;
      await tester.drag(appsScrollable, const Offset(0, -4000));
      await flushFontsAndSettle(tester);
      final appsList = tester.widget<ListView>(find.byType(ListView).first);
      final lastAppsChild =
          (appsList.childrenDelegate as SliverChildListDelegate).children.last;
      expect(
        barTop - tester.getBottomLeft(find.byWidget(lastAppsChild)).dy,
        inInclusiveRange(8, 20),
      );

      await tester.tap(find.descendant(of: bar, matching: find.text('Activity')));
      await flushFontsAndSettle(tester);
      tester.state<ActivityScreenState>(find.byType(ActivityScreen)).showHistory();
      await flushFontsAndSettle(tester);
      expectActionAboveBar('history-manage-apps-fab');
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -6000));
      await flushFontsAndSettle(tester);
      final lastHistoryCard = find.byKey(ValueKey(
        'log-example.history19|${now.subtract(const Duration(minutes: 19)).millisecondsSinceEpoch}',
      ));
      expect(
        barTop - tester.getBottomLeft(lastHistoryCard.first).dy,
        inInclusiveRange(8, 24),
      );

      await tester.tap(find.descendant(of: bar, matching: find.text('Settings')));
      await flushFontsAndSettle(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -4000));
      await flushFontsAndSettle(tester);
      final settingsList = tester.widget<ListView>(find.byType(ListView).first);
      final lastSettingsChild =
          (settingsList.childrenDelegate as SliverChildListDelegate).children.last;
      expect(
        barTop - tester.getBottomLeft(find.byWidget(lastSettingsChild)).dy,
        inInclusiveRange(8, 20),
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final reduced in [false, true]) {
      testWidgets('Phone navigation slides in $mode with reduced motion $reduced', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        mockEmptyActivityBridge();
        final animations = ValueNotifier(true);
        addTearDown(animations.dispose);
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) => PresentationMotion(
            notifier: animations,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
          ),
          home: MainNavigationShell(repository: repository),
        ));
        await flushFontsAndSettle(tester);
        final bar = find.byKey(const ValueKey('phone-floating-nav-bar'));
        final indicator = find.byKey(
          const ValueKey('phone-nav-selection-indicator'),
        );
        Finder label(String text) =>
            find.descendant(of: bar, matching: find.text(text));
        final start = tester.getCenter(label('Dashboard')).dx;
        final end = tester.getCenter(label('Settings')).dx;
        final selectedColor = mode == ThemeMode.dark
            ? AppTheme.darkPrimary
            : AppTheme.lightPrimary;
        final idleColor = mode == ThemeMode.dark
            ? AppTheme.darkOnSurfaceVariant
            : AppTheme.lightOnSurfaceVariant;
        expect(indicator, findsOneWidget);
        expect(tester.getCenter(indicator).dx, closeTo(start, 0.1));
        final barRect = tester.getRect(bar);
        final dashboardRect = tester.getRect(indicator);
        expect(dashboardRect.left - barRect.left,
            closeTo(dashboardRect.top - barRect.top, 0.1));
        expect(barRect.bottom - dashboardRect.bottom,
            closeTo(dashboardRect.top - barRect.top, 0.1));

        await tester.tap(label('Settings'));
        await tester.pump();
        expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 3);
        await tester.pump(const Duration(milliseconds: 100));
        final intermediate = tester.getCenter(indicator).dx;
        final labelColor = tester.widget<Text>(label('Settings')).style!.color;
        if (reduced) {
          expect(intermediate, closeTo(end, 0.1));
          expect(labelColor, selectedColor);
        } else {
          expect(intermediate, inExclusiveRange(start, end));
          expect(labelColor, isNot(idleColor));
          expect(labelColor, isNot(selectedColor));
        }
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.getCenter(indicator).dx, closeTo(end, 0.1));
        final settingsRect = tester.getRect(indicator);
        expect(barRect.right - settingsRect.right,
            closeTo(settingsRect.top - barRect.top, 0.1));
        expect(
          tester.widget<SvgPicture>(
            find.descendant(of: bar, matching: find.byType(SvgPicture)).at(3),
          ).colorFilter,
          ColorFilter.mode(selectedColor, BlendMode.srcIn),
        );

        await tester.tap(label('Dashboard'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        final beforeInterruption = tester.getCenter(indicator).dx;
        await tester.tap(label('Settings'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        if (!reduced) {
          expect(tester.getCenter(indicator).dx, greaterThan(beforeInterruption));
          expect(tester.getCenter(indicator).dx, lessThan(end));
        }
        animations.value = false;
        await tester.pump();
        expect(tester.getCenter(indicator).dx, closeTo(end, 0.1));
        expect(tester.widget<Text>(label('Settings')).style!.color, selectedColor);
        await tester.tap(label('Apps'));
        await tester.pump();
        expect(
          tester.getCenter(indicator).dx,
          closeTo(tester.getCenter(label('Apps')).dx, 0.1),
        );
        animations.value = true;
        await tester.pump();
        await tester.tap(label('Activity'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        if (!reduced) {
          expect(
            tester.getCenter(indicator).dx,
            inExclusiveRange(
              tester.getCenter(label('Apps')).dx,
              tester.getCenter(label('Activity')).dx,
            ),
          );
        }
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          tester.getCenter(indicator).dx,
          closeTo(tester.getCenter(label('Activity')).dx, 0.1),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final reduced in [false, true]) {
      testWidgets('Apps floating buttons reposition in $mode with reduced motion $reduced', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final now = DateTime.now();
        await repository.addApp(ManagedApp(
          id: 'animated-rule-app',
          packageName: 'example.animated',
          displayName: 'Animated app',
          createdAt: now,
          updatedAt: now,
        ));
        await repository.startHistoryOnly(
          packageName: 'example.history',
          displayName: 'History app',
        );
        final animations = ValueNotifier(true);
        addTearDown(animations.dispose);
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) => PresentationMotion(
            notifier: animations,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
          ),
          home: DashboardScreen(repository: repository),
        ));
        await flushFontsAndSettle(tester);
        final addRules = find.byKey(const ValueKey('rules-add-app-fab'));
        final addHistory = find.byKey(const ValueKey('history-add-app-fab'));
        final apply = find.byKey(const ValueKey('rules-apply-fab'));
        final upper = tester.getTopLeft(addRules);
        final lower = tester.getTopLeft(apply);
        final buttonSize = tester.getSize(addRules);
        await tester.tap(addRules);
        await flushFontsAndSettle(tester);
        expect(tester.widget<AddAppsScreen>(find.byType(AddAppsScreen)).historyManagement, isFalse);
        Navigator.of(tester.element(find.byType(AddAppsScreen))).pop();
        await flushFontsAndSettle(tester);

        await tester.tap(find.byKey(const ValueKey('apps-mode-History')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final movingDown = tester.getTopLeft(addHistory).dy;
        expect(tester.getSize(addHistory), buttonSize);
        if (reduced) {
          expect(movingDown, closeTo(lower.dy, 0.1));
          expect(apply, findsNothing);
        } else {
          expect(movingDown, inExclusiveRange(upper.dy, lower.dy));
          expect(tester.getTopLeft(apply).dx, greaterThan(lower.dx));
        }
        await tester.tap(addHistory);
        await flushFontsAndSettle(tester);
        expect(tester.widget<AddAppsScreen>(find.byType(AddAppsScreen)).historyManagement, isTrue);
        Navigator.of(tester.element(find.byType(AddAppsScreen))).pop();
        await flushFontsAndSettle(tester);
        expect(tester.getTopLeft(addHistory).dy, closeTo(lower.dy, 0.1));
        expect(apply, findsNothing);

        await tester.tap(find.byKey(const ValueKey('apps-mode-Rules')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final movingUp = tester.getTopLeft(addRules).dy;
        if (reduced) {
          expect(movingUp, closeTo(upper.dy, 0.1));
        } else {
          expect(movingUp, inExclusiveRange(upper.dy, lower.dy));
          expect(tester.getTopLeft(apply).dx, greaterThan(lower.dx));
        }
        await tester.tap(find.byKey(const ValueKey('apps-mode-History')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        if (!reduced) {
          expect(tester.getTopLeft(addHistory).dy, greaterThan(movingUp));
        }
        animations.value = false;
        await tester.pump();
        expect(tester.getTopLeft(addHistory).dy, closeTo(lower.dy, 0.1));
        expect(apply, findsNothing);
        await tester.tap(find.byKey(const ValueKey('apps-mode-Rules')));
        await tester.pump();
        expect(tester.getTopLeft(addRules).dy, closeTo(upper.dy, 0.1));
        expect(tester.getTopLeft(apply), lower);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Apps floating buttons slide on navigation in $mode', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockEmptyActivityBridge();
      final now = DateTime.now();
      await repository.addApp(ManagedApp(
        id: 'animated-rule-app',
        packageName: 'example.animated',
        displayName: 'Animated app',
        createdAt: now,
        updatedAt: now,
      ));
      await repository.startHistoryOnly(
        packageName: 'example.history',
        displayName: 'History app',
      );
      final animations = ValueNotifier(true);
      addTearDown(animations.dispose);
      await tester.pumpWidget(PresentationMotion(
        notifier: animations,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          home: MainNavigationShell(repository: repository),
        ),
      ));
      await flushFontsAndSettle(tester);
      final bar = find.byKey(const ValueKey('phone-floating-nav-bar'));
      Finder nav(String text) =>
          find.descendant(of: bar, matching: find.text(text));
      final add = find.byKey(const ValueKey('rules-add-app-fab'));
      final apply = find.byKey(const ValueKey('rules-apply-fab'));
      await tester.tap(nav('Apps'));
      await tester.pump();
      final entering = tester.getTopRight(add).dx;
      expect(entering, greaterThan(390));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopRight(add).dx, lessThan(entering));
      expect(tester.getTopRight(apply).dx, greaterThan(390));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getTopRight(add).dx, closeTo(374, 0.1));
      await tester.tap(find.byKey(const ValueKey('apps-mode-History')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final historyAdd = find.byKey(const ValueKey('history-add-app-fab'));
      final beforeLeaving = tester.getTopLeft(historyAdd);
      await tester.tap(nav('Settings'));
      await tester.pump();
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 3);
      expect(tester.getTopLeft(historyAdd).dx, closeTo(beforeLeaving.dx, 0.1));
      expect(tester.getTopLeft(historyAdd).dy, closeTo(beforeLeaving.dy, 0.1));
      expect(
        tester.widgetList<IgnorePointer>(
          find.ancestor(of: historyAdd, matching: find.byType(IgnorePointer)),
        ).any((widget) => widget.ignoring),
        isTrue,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(historyAdd).dx, greaterThan(beforeLeaving.dx));
      await tester.tap(nav('Apps'));
      await tester.pump();
      expect(historyAdd, findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopRight(add).dx, closeTo(374, 0.1));
      await tester.tap(nav('Activity'));
      await tester.pump();
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      expect(add, findsNothing);
      expect(apply, findsNothing);

      final manage = find.byKey(const ValueKey('history-manage-apps-fab'));
      await tester.tap(find.byKey(const ValueKey('activity-filter-history')));
      await tester.pump();
      expect(tester.getTopRight(manage).dx, greaterThan(390));
      await tester.pump(const Duration(milliseconds: 500));
      final managePosition = tester.getTopLeft(manage);
      expect(tester.getTopRight(manage).dx, closeTo(374, 0.1));
      await tester.tap(nav('Settings'));
      await tester.pump();
      expect(tester.getTopLeft(manage), managePosition);
      expect(
        tester.widgetList<IgnorePointer>(
          find.ancestor(of: manage, matching: find.byType(IgnorePointer)),
        ).any((widget) => widget.ignoring),
        isTrue,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(manage).dx, greaterThan(managePosition.dx));
      await tester.tap(nav('Activity'));
      await tester.pump();
      expect(manage, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(manage), managePosition);
      await tester.tap(nav('Settings'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 516));
      await tester.pump();
      expect(manage, findsNothing);

      await tester.tap(nav('Apps'));
      await tester.pump();
      await tester.tap(nav('Settings'));
      await tester.pump();
      await tester.pump();
      expect(add, findsNothing);
      expect(apply, findsNothing);

      await tester.tap(nav('Apps'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(nav('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      animations.value = false;
      await tester.pump();
      await tester.pump();
      expect(add, findsNothing);
      expect(apply, findsNothing);
      await tester.tap(nav('Apps'));
      await tester.pump();
      expect(tester.getTopRight(add).dx, closeTo(374, 0.1));
      await tester.tap(nav('Activity'));
      await tester.pump();
      expect(add, findsNothing);
      expect(apply, findsNothing);
      expect(tester.getTopLeft(manage), managePosition);
      await tester.tap(nav('Settings'));
      await tester.pump();
      expect(manage, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final reduced in [false, true]) {
      testWidgets('History Manage apps slides across filters in $mode with reduced motion $reduced', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        mockEmptyActivityBridge();
        final animations = ValueNotifier(true);
        addTearDown(animations.dispose);
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) => PresentationMotion(
            notifier: animations,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
          ),
          home: ActivityScreen(repository: repository),
        ));
        await flushFontsAndSettle(tester);
        final manage = find.byKey(const ValueKey('history-manage-apps-fab'));
        final history = find.byKey(const ValueKey('activity-filter-history'));
        final all = find.byKey(const ValueKey('activity-filter-all'));
        expect(manage, findsNothing);
        await tester.tap(history);
        await tester.pump();
        final entering = tester.getTopRight(manage).dx;
        expect(entering, reduced ? closeTo(374, 0.1) : greaterThan(390));
        await tester.pump(const Duration(milliseconds: 100));
        if (!reduced) {
          expect(tester.getTopRight(manage).dx, lessThan(entering));
        }
        await tester.pump(const Duration(milliseconds: 400));
        final position = tester.getTopLeft(manage);
        expect(tester.getTopRight(manage).dx, closeTo(374, 0.1));
        await tester.tap(manage);
        await flushFontsAndSettle(tester);
        expect(tester.widget<AddAppsScreen>(find.byType(AddAppsScreen)).historyManagement, isTrue);
        Navigator.of(tester.element(find.byType(AddAppsScreen))).pop();
        await flushFontsAndSettle(tester);
        await tester.tap(all);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        if (reduced) {
          expect(manage, findsNothing);
        } else {
          expect(tester.getTopLeft(manage).dx, greaterThan(position.dx));
          expect(
            tester.widgetList<IgnorePointer>(
              find.ancestor(of: manage, matching: find.byType(IgnorePointer)),
            ).any((widget) => widget.ignoring),
            isTrue,
          );
        }
        await tester.tap(history);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.getTopLeft(manage), position);
        await tester.tap(all);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 516));
        expect(manage, findsNothing);
        await tester.tap(history);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(all);
        await tester.pump();
        animations.value = false;
        await tester.pump();
        expect(manage, findsNothing);
        await tester.tap(history);
        await tester.pump();
        expect(tester.getTopLeft(manage), position);
        await tester.tap(all);
        await tester.pump();
        expect(manage, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  String digestJson(
    DateTime now, {
    bool reviewed = false,
    bool running = false,
    int? unreadCount,
  }) => jsonEncode([
    {
      'id': 7,
      'packageName': 'com.whatsapp',
      'appName': 'WhatsApp',
      'ruleName': 'Work hours',
      'startMs': now.subtract(const Duration(hours: 8)).millisecondsSinceEpoch,
      'endMs':
          (running
                  ? now.add(const Duration(hours: 1))
                  : now.subtract(const Duration(minutes: 5)))
              .millisecondsSinceEpoch,
      'reviewed': reviewed,
      'isPriority': true,
      'count': 3,
      'events': [
        for (var i = 1; i <= 3; i++)
          {
            'id': '$i',
            'packageName': 'com.whatsapp',
            'appName': 'WhatsApp',
            'title': 'Chat $i',
            'message': 'Message $i',
            'timestampMs': now
                .subtract(Duration(hours: i))
                .millisecondsSinceEpoch,
            'isBlocked': true,
            'reason': 'Scheduled quiet time',
            'windowId': 7,
            'digestRevision': 1,
            'activityRevision': 1,
            'hiddenSummaryVersions': [],
            'digestRead': unreadCount == null ? reviewed : i > unreadCount,
          },
      ],
    },
  ]);

  testWidgets('Dashboard summary motion follows changes and animation setting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    final enabled = ValueNotifier(true);
    final dashboardKey = GlobalKey<DashboardScreenState>();
    var unread = 0;
    var failDigest = false;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getDigest') {
        if (failDigest) throw PlatformException(code: 'DIGEST_UNAVAILABLE');
        return unread == 0
            ? '[]'
            : digestJson(DateTime.now(), running: true, unreadCount: unread);
      }
      if (call.method == 'getActivityLog') return '[]';
      return null;
    });
    addTearDown(() {
      enabled.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) => PresentationMotion(
          notifier: enabled,
          child: child!,
        ),
        home: DashboardScreen(
          key: dashboardKey,
          repository: repository,
          view: DashboardView.home,
        ),
      ),
    );
    final insightsMotion = find.byKey(
      const ValueKey('dashboard-insights-icon-motion'),
    );
    Matrix4 transform() => tester.widget<Transform>(insightsMotion).transform;
    expect(transform().getTranslation().y, greaterThan(0));
    await flushFontsAndSettle(tester);
    expect(transform().getTranslation().y, 0);

    final highlight = find.byKey(
      const ValueKey('dashboard-digest-icon-highlight'),
    );
    double highlightAlpha() =>
        (tester.widget<DecoratedBox>(highlight).decoration as BoxDecoration)
            .color!
            .a;
    expect(highlightAlpha(), 0);
    unread = 2;
    await dashboardKey.currentState!.refreshDigest();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(highlightAlpha(), greaterThan(0));
    expect(find.text('2 silenced notifications'), findsOneWidget);

    enabled.value = false;
    await tester.pump();
    expect(highlightAlpha(), 0);
    unread = 0;
    await dashboardKey.currentState!.refreshDigest();
    await tester.pump();
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('2 silenced notifications'), findsNothing);
    enabled.value = true;
    failDigest = true;
    await dashboardKey.currentState!.refreshDigest();
    await tester.pumpAndSettle();
    expect(find.text('Digest unavailable'), findsOneWidget);
    failDigest = false;
    unread = 1;
    await dashboardKey.currentState!.refreshDigest();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(highlightAlpha(), 0);
    expect(find.text('1 silenced notification'), findsOneWidget);
    await flushFontsAndSettle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard Insights motion settles when inactive or reduced', (
    tester,
  ) async {
    mockEmptyActivityBridge();
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    Widget dashboard({required bool active, required bool reduced}) =>
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: DashboardScreen(
            repository: repository,
            view: DashboardView.home,
            isActive: active,
          ),
        );
    final icon = find.byKey(const ValueKey('dashboard-insights-icon-motion'));
    double offset() => tester.widget<Transform>(icon).transform.getTranslation().y;
    await tester.pumpWidget(dashboard(active: false, reduced: false));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('dashboard-insights')),
        matching: find.byIcon(Icons.insights_rounded),
      ),
      findsOneWidget,
    );
    expect(offset(), 0);
    await tester.pumpWidget(dashboard(active: true, reduced: false));
    expect(offset(), greaterThan(0));
    await tester.pumpWidget(dashboard(active: true, reduced: true));
    expect(offset(), 0);
    await flushFontsAndSettle(tester);
  });

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 1400), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 1400), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 1300), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 1300), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Dashboard digest card opens the Activity Digest and marks it reviewed (${scenario.name})',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final now = DateTime.now();
        var reviewed = false;
        final reviewCalls = <Object?>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              switch (call.method) {
                case 'getDigest':
                  return digestJson(now, reviewed: reviewed);
                case 'getActivityLog':
                  return '[]';
                case 'markDigestReviewed':
                  reviewCalls.add(call.arguments);
                  reviewed = true;
                  return null;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: MainNavigationShell(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.text('3 silenced notifications'), findsOneWidget);
        expect(find.text('Review now'), findsOneWidget);

        await tester.tap(find.byKey(const Key('digest_overview_card')));
        await flushFontsAndSettle(tester);

        expect(find.text('Activity Log'), findsOneWidget);
        expect(find.byKey(const ValueKey('digest_window_7')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('digest_unreviewed_7')),
          findsOneWidget,
        );
        expect(find.text('3 silenced'), findsOneWidget);
        expect(find.text('WhatsApp'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('digest_window_7')));
        await flushFontsAndSettle(tester);

        expect(reviewCalls, [
          {
            'windowId': 7,
            'events': [
              {'id': 1, 'revision': 1},
              {'id': 2, 'revision': 1},
              {'id': 3, 'revision': 1},
            ],
          },
        ]);
        expect(find.byKey(const ValueKey('digest_unreviewed_7')), findsNothing);
        expect(find.textContaining('Chat 1'), findsOneWidget);
        expect(find.textContaining('Chat 3'), findsOneWidget);

        await tester.tap(find.text('Dashboard').last);
        await flushFontsAndSettle(tester);
        expect(find.text('All caught up'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Opening a digest window that is still running marks it reviewed',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      const channel = MethodChannel('com.notificationhandler/bridge');
      final now = DateTime.now();
      final markedIds = <Object?>[];
      var reviewed = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getDigest':
                return digestJson(now, running: true, reviewed: reviewed);
              case 'getActivityLog':
                return '[]';
              case 'markDigestReviewed':
                markedIds.add(call.arguments);
                reviewed = true;
                return null;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const Key('digest_overview_card')));
      await flushFontsAndSettle(tester);

      await tester.tap(find.byKey(const ValueKey('digest_window_7')));
      await flushFontsAndSettle(tester);

      expect(find.textContaining('Chat 1'), findsOneWidget);
      expect(markedIds, [
        {
          'windowId': 7,
          'events': [
            {'id': 1, 'revision': 1},
            {'id': 2, 'revision': 1},
            {'id': 3, 'revision': 1},
          ],
        },
      ]);
      expect(find.byKey(const ValueKey('digest_unreviewed_7')), findsNothing);
    },
  );

  testWidgets('Activity shows a retry when local storage cannot be read', (tester) async {
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var fail = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getActivityLog' && fail) {
        throw PlatformException(code: 'ACTIVITY_READ_ERROR');
      }
      if (call.method == 'getDigest' || call.method == 'getActivityLog') {
        return '[]';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(wrapWithTheme(ActivityScreen(repository: repository)));
    await flushFontsAndSettle(tester);
    expect(find.text('Could not load Activity and Digest.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Retry'));
    await flushFontsAndSettle(tester);
    expect(find.text('Could not load Activity and Digest.'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Empty Digest explains active and ended rule notifications', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getDigest' || call.method == 'getActivityLog') {
        return '[]';
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: MainNavigationShell(repository: repository),
    ));
    await flushFontsAndSettle(tester);
    await tester.tap(find.byKey(const Key('digest_overview_card')));
    await flushFontsAndSettle(tester);
    expect(
      find.text('Nothing to catch up on. Notifications silenced by active and ended rules are grouped here by app.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard counts only unseen Digest events', (tester) async {
        tester.view.physicalSize = const Size(390, 1400);
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getDigest') {
                return digestJson(DateTime.now(), running: true, unreadCount: 1);
              }
              if (call.method == 'getActivityLog') return '[]';
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(repository: repository),
        ));
        await flushFontsAndSettle(tester);
        expect(find.text('1 silenced notification'), findsOneWidget);
  });

  testWidgets('Digest review failure keeps the unread indicator', (tester) async {
        tester.view.physicalSize = const Size(390, 1400);
        tester.view.devicePixelRatio = 1;
        const channel = MethodChannel('com.notificationhandler/bridge');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getDigest') return digestJson(DateTime.now(), running: true);
              if (call.method == 'getActivityLog') return '[]';
              if (call.method == 'markDigestReviewed') {
                throw PlatformException(code: 'DIGEST_REVIEW_ERROR');
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(repository: repository),
        ));
        await flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const Key('digest_overview_card')));
        await flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('digest_window_7')));
        await tester.pump();
        expect(find.byKey(const ValueKey('digest_unreviewed_7')), findsOneWidget);
        expect(find.text('Could not mark Digest as read. Please try again.'), findsOneWidget);
  });

  testWidgets('Animation preference leaves loading and toast timing active', (
    tester,
  ) async {
    final enabled = ValueNotifier(false);
    addTearDown(enabled.dispose);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) => PresentationMotion(
          notifier: enabled,
          child: AppToastHost(child: child!),
        ),
        home: Scaffold(
          body: Builder(builder: (c) {
            context = c;
            return const CircularProgressIndicator();
          }),
        ),
      ),
    );
    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(TickerMode.of(tester.element(spinner)), isTrue);
    final timed = AppToast.show(context, message: 'Timed');
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(find.text('Timed'), findsOneWidget);
    await pumpFor(tester, AppToast.defaultDuration);
    expect(await timed, AppToastClosedReason.timeout);
    final undo = AppToast.show(context, message: 'Deleted', actionLabel: 'Undo');
    await pumpFor(tester, const Duration(milliseconds: 500));
    await tester.tap(find.text('Undo'));
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(await undo, AppToastClosedReason.action);
    expect(spinner, findsOneWidget);
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppToast closes on ×, on timeout, and when replaced', (
    tester,
  ) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    final first = AppToast.show(ctx, message: 'Saved', type: AppToastType.info);
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(find.text('Saved'), findsOneWidget);
    expect(find.byIcon(Icons.info_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(await first, AppToastClosedReason.dismissed);
    expect(find.text('Saved'), findsNothing);

    final timed = AppToast.show(ctx, message: 'Timed');
    await pumpFor(
      tester,
      AppToast.defaultDuration + const Duration(milliseconds: 400),
    );
    expect(await timed, AppToastClosedReason.timeout);
    expect(find.text('Timed'), findsNothing);

    final old = AppToast.show(ctx, message: 'Old', actionLabel: 'Undo');
    await pumpFor(tester, const Duration(milliseconds: 500));
    final replacement = AppToast.show(
      ctx,
      message: 'New',
      type: AppToastType.error,
    );
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(await old, AppToastClosedReason.replaced);
    expect(find.text('Old'), findsNothing);
    expect(find.text('New'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(await replacement, AppToastClosedReason.timeout);
  });

  testWidgets('AppToast floats above the phone nav bar', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
          bottomNavigationBar: const AppToastBottomBar(
            child: SizedBox(height: 80),
          ),
        ),
      ),
    );
    AppToast.show(ctx, message: 'Above nav');
    await pumpFor(tester, const Duration(milliseconds: 500));
    final rect = tester.getRect(
      find
          .ancestor(of: find.text('Above nav'), matching: find.byType(Material))
          .first,
    );
    expect(rect.bottom, lessThanOrEqualTo(800 - 80 - 12));
    await tester.pumpAndSettle();
  });

  testWidgets('AppToast floats above dialogs', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => AppToastHost(child: child!),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    showDialog<void>(
      context: ctx,
      builder: (_) => const AlertDialog(title: Text('Open dialog')),
    );
    await tester.pumpAndSettle();
    final closed = AppToast.show(ctx, message: 'On top');
    await pumpFor(tester, const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('Close'));
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(await closed, AppToastClosedReason.dismissed);
    expect(find.text('Open dialog'), findsOneWidget);
  });

  test('Screens show toasts only through AppToast', () {
    final offenders = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('showSnackBar('))
          f.path,
    ];
    expect(offenders, isEmpty);
  });

  for (final scenario in [
    (name: 'phone', size: const Size(390, 1400)),
    (name: 'tablet', size: const Size(1024, 1300)),
  ]) {
    testWidgets(
      'Swiping an Activity log card deletes it with Undo (${scenario.name})',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final now = DateTime.now();
        final deleted = <String>{};
        final deleteCalls = <Object?>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              switch (call.method) {
                case 'getActivityLog':
                  return jsonEncode([
                    for (final (id, pkg, title, hours) in [
                      ('10', 'com.slack', 'Slack ping', 1),
                      ('11', 'com.gmail', 'Mail in', 5),
                    ])
                      if (!deleted.contains(id))
                        {
                          'id': id,
                          'activityRevision': 1,
                          'hiddenSummaryVersions': [],
                          'packageName': pkg,
                          'title': title,
                          'message': 'Body',
                          'timestampMs': now
                              .subtract(Duration(hours: hours))
                              .millisecondsSinceEpoch,
                          'isBlocked': true,
                        },
                  ]);
                case 'getDigest':
                  return '[]';
                case 'deleteActivityEventVersions':
                  deleteCalls.add(call.arguments);
                  final events = (call.arguments as Map)['events'] as List;
                  final ids = events
                      .map((event) => (event as Map)['id'].toString())
                      .toList();
                  deleted.addAll(ids);
                  return {'deletedIds': ids, 'staleIds': <String>[]};
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: ActivityScreen(repository: repository)),
          ),
        );
        await flushFontsAndSettle(tester);
        expect(find.textContaining('Slack ping'), findsOneWidget);

        await tester.fling(
          find.textContaining('Slack ping'),
          const Offset(600, 0),
          2000,
        );
        await pumpFor(tester, const Duration(seconds: 1));
        expect(find.textContaining('Slack ping'), findsNothing);
        expect(find.text('Message deleted'), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await pumpFor(tester, const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.textContaining('Slack ping'), findsOneWidget);
        expect(deleteCalls, isEmpty);

        await tester.fling(
          find.textContaining('Slack ping'),
          const Offset(600, 0),
          2000,
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await flushFontsAndSettle(tester);
        expect(deleteCalls, [
          {
            'events': [
              {'id': 10, 'revision': 1, 'hiddenSummaries': []},
            ],
          },
        ]);
        expect(find.textContaining('Slack ping'), findsNothing);
        expect(find.textContaining('Mail in'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Swiping a digest card deletes its event versions from all tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    const channel = MethodChannel('com.notificationhandler/bridge');
    final now = DateTime.now();
    var windowDeleted = false;
    final deleteCalls = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getDigest':
              return windowDeleted ? '[]' : digestJson(now, reviewed: true);
            case 'getActivityLog':
              if (windowDeleted) return '[]';
              final window = (jsonDecode(digestJson(now)) as List).first as Map;
              return jsonEncode(window['events']);
            case 'deleteActivityEventVersions':
              deleteCalls.add(call.arguments);
              windowDeleted = true;
              final events = (call.arguments as Map)['events'] as List;
              return {
                'deletedIds': events
                    .map((event) => (event as Map)['id'].toString())
                    .toList(),
                'staleIds': <String>[],
              };
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: ActivityScreen(repository: repository)),
      ),
    );
    await flushFontsAndSettle(tester);
    expect(find.textContaining('Chat 1'), findsWidgets);

    await tester.tap(find.textContaining('Digest').first);
    await flushFontsAndSettle(tester);
    await tester.fling(
      find.byKey(const ValueKey('digest_window_7')),
      const Offset(600, 0),
      2000,
    );
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('digest_window_7')), findsNothing);
    expect(find.text('Digest deleted · 3 messages'), findsOneWidget);

    // Its messages leave the log too, before the delete is committed.
    await tester.tap(find.textContaining('All').first);
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(find.textContaining('Chat 1'), findsNothing);
    expect(deleteCalls, isEmpty);

    await tester.pump(const Duration(seconds: 5));
    await flushFontsAndSettle(tester);
    expect(deleteCalls, [
      {
        'events': [
          {'id': 1, 'revision': 1, 'hiddenSummaries': []},
          {'id': 2, 'revision': 1, 'hiddenSummaries': []},
          {'id': 3, 'revision': 1, 'hiddenSummaries': []},
        ],
      },
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Activity Digest filter shows an empty state when nothing was silenced',
    (tester) async {
      mockEmptyActivityBridge();
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: ActivityScreen(repository: repository)),
        ),
      );
      await flushFontsAndSettle(tester);

      await tester.tap(find.textContaining('Digest').first);
      await flushFontsAndSettle(tester);
      expect(find.textContaining('Nothing to catch up on'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final scenario in [
    (name: 'phone', size: const Size(390, 800)),
    (name: 'tablet', size: const Size(1024, 800)),
  ]) {
    testWidgets('StitchHeader has no theme controls on ${scenario.name}', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1.0;
      themeModeNotifier.value = ThemeMode.light;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        themeModeNotifier.value = ThemeMode.light;
      });

      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: themeModeNotifier,
          builder: (_, mode, _) => MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: mode,
            home: const Scaffold(
              body: Center(child: StitchHeader(title: 'Notiflow')),
            ),
          ),
        ),
      );
      await flushFontsAndSettle(tester);

      expect(find.text('Notiflow'), findsOneWidget);
      expectHeaderHasNoThemeControls();
      expect(
        Theme.of(tester.element(find.byType(StitchHeader))).brightness,
        Brightness.light,
      );
      themeModeNotifier.value = ThemeMode.dark;
      await flushFontsAndSettle(tester);
      expectHeaderHasNoThemeControls();
      expect(
        Theme.of(tester.element(find.byType(StitchHeader))).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'DashboardScreen renders "+ Add App" with single plus and no leading add icon',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      await repository.addApp(
        ManagedApp(
          id: 'com.example.test',
          packageName: 'com.example.test',
          displayName: 'Test App',
          createdAt: now,
          updatedAt: now,
        ),
      );

      await tester.pumpWidget(
        wrapWithTheme(DashboardScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);

      final addAppFab = find.byKey(const ValueKey('rules-add-app-fab'));
      final applyFab = find.byKey(const ValueKey('rules-apply-fab'));
      expect(addAppFab, findsOneWidget);
      expect(find.text('+ Add App'), findsNothing);
      expect(find.text('Add Apps'), findsNothing);
      expect(
        tester.getCenter(addAppFab).dy,
        lessThan(tester.getCenter(applyFab).dy),
      );
      await tester.tap(addAppFab);
      await flushFontsAndSettle(tester);
      expect(find.byType(AddAppsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'DashboardScreen shows only the big Add Apps button when no apps are managed',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapWithTheme(DashboardScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);

      expect(find.text('No apps managed yet'), findsOneWidget);
      expect(find.text('Add Apps'), findsOneWidget);
      expect(find.byKey(const ValueKey('rules-add-app-fab')), findsNothing);
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'App Details Done matches the Rules Add app colors and text ($mode)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final app = ManagedApp(
          id: 'matching-fab-app',
          packageName: 'com.example.matchingfab',
          displayName: 'Example',
          createdAt: now,
          updatedAt: now,
        );
        await repository.addApp(app);
        Widget themed(Widget home) => MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          home: home,
        );
        await tester.pumpWidget(
          themed(DashboardScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);
        final add = tester.widget<FloatingActionButton>(
          find.byKey(const ValueKey('rules-add-app-fab')),
        );
        final addTextStyle = tester.widget<Text>(find.text('Add app')).style;

        await tester.pumpWidget(
          themed(AppDetailsScreen(app: app, repository: repository)),
        );
        await flushFontsAndSettle(tester);
        final done = tester.widget<FloatingActionButton>(
          find.byKey(const ValueKey('app-details-done-fab')),
        );
        expect(done.backgroundColor, add.backgroundColor);
        expect(done.foregroundColor, add.foregroundColor);
        expect(tester.widget<Text>(find.text('Done')).style, addTextStyle);
      },
    );
  }

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 2400), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 2400), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 2000), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 2000), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'AppDetailsScreen section headers and Remove button placement on ${scenario.name}',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        final testApp = ManagedApp(
          id: 'com.example.test2',
          packageName: 'com.example.test2',
          displayName: 'Test App 2',
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: AppDetailsScreen(app: testApp, repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
        expect(find.text('+ Add Schedule'), findsNothing);
        expect(find.text('ACTIVE SCHEDULE RULES (0)'), findsOneWidget);
        expect(find.text('QUICK TEMPORARY BLOCK'), findsOneWidget);

        double top(String t) => tester.getTopLeft(find.text(t)).dy;
        expect(
          top('Remove from Apps Page'),
          greaterThan(top('Add Schedule Rule')),
        );
        final done = find.byKey(const ValueKey('app-details-done-fab'));
        expect(done.hitTestable(), findsOneWidget);
        expect(find.text('Save Changes'), findsNothing);
        expect(
          tester.getBottomLeft(find.text('Remove from Apps Page')).dy,
          lessThan(tester.getTopLeft(done).dy),
        );
        await tester.tap(done);
        await tester.pump();
        await flushFontsAndSettle(tester);
        expect(find.byType(MainNavigationShell), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'AppDetailsScreen schedule card edit/delete icons are right-aligned with the switch',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final testApp = ManagedApp(
        id: 'com.example.rules',
        packageName: 'com.example.rules',
        displayName: 'Rules App',
        createdAt: now,
        updatedAt: now,
      );
      await repository.addApp(testApp);
      await repository.saveRule(
        ScheduleRule(
          id: 'r1',
          appId: testApp.id,
          name: 'Work Focus Hours',
          mode: ScheduleMode.blockDuring,
          startTime: const TimeOfDayValue(hour: 9, minute: 0),
          endTime: const TimeOfDayValue(hour: 17, minute: 0),
          daysOfWeek: {1, 2, 3, 4, 5},
          createdAt: now,
          updatedAt: now,
        ),
        autoSaveTemplate: false,
      );

      await tester.pumpWidget(
        wrapWithTheme(AppDetailsScreen(app: testApp, repository: repository)),
      );
      await flushFontsAndSettle(tester);

      final deleteRight = tester
          .getTopRight(find.byIcon(Icons.delete_outline_rounded))
          .dx;
      final switchRight = tester
          .getTopRight(find.byType(StitchSwitch).first)
          .dx;
      expect((deleteRight - switchRight).abs(), lessThanOrEqualTo(2));
      expect(
        tester.getTopRight(find.byIcon(Icons.edit_outlined)).dx,
        lessThan(
          tester.getTopLeft(find.byIcon(Icons.delete_outline_rounded)).dx,
        ),
      );
    },
  );

  testWidgets(
    'AppDetailsScreen displays Quick Temporary Block section, mutes on tap, and toggles off',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final testApp = ManagedApp(
        id: 'com.example.quicktest',
        packageName: 'com.example.quicktest',
        displayName: 'Quick Test App',
        createdAt: now,
        updatedAt: now,
      );
      await repository.addApp(testApp);

      await tester.pumpWidget(
        wrapWithTheme(AppDetailsScreen(app: testApp, repository: repository)),
      );
      await flushFontsAndSettle(tester);

      // Verify section header exists
      expect(find.text('QUICK TEMPORARY BLOCK'), findsOneWidget);
      expect(find.text('15m Mute'), findsOneWidget);
      expect(find.text('30m Mute'), findsOneWidget);
      expect(find.text('1h Mute'), findsOneWidget);
      expect(find.text('+ Custom'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsNothing);
      final pillHeights = ['15m Mute', '30m Mute', '1h Mute', '+ Custom']
          .map(
            (t) => tester
                .getSize(
                  find
                      .ancestor(
                        of: find.text(t),
                        matching: find.byType(Container),
                      )
                      .first,
                )
                .height,
          )
          .toSet();
      expect(pillHeights, {48.0});
      expect(find.text('Clear Temporary Override'), findsNothing);

      // Tap 15m Mute pill
      await tester.tap(find.text('15m Mute'));
      await flushFontsAndSettle(tester);

      // Override should now be active
      expect(repository.getActiveOverride(testApp.id), isNotNull);
      expect(find.text('Clear Temporary Override'), findsOneWidget);
      expect(find.textContaining('LEFT'), findsOneWidget);

      // Tap 15m Mute again to toggle off
      await tester.tap(find.text('15m Mute'));
      await flushFontsAndSettle(tester);

      // Override should be cleared
      expect(repository.getActiveOverride(testApp.id), isNull);
      expect(find.text('Clear Temporary Override'), findsNothing);

      // Tap + Custom pill to open custom mute dialog
      await tester.tap(find.text('+ Custom'));
      await flushFontsAndSettle(tester);

      // Dialog should be open
      expect(find.text('Custom mute'), findsOneWidget);
      expect(find.textContaining('Silence notifications for'), findsNothing);
      expect(find.text('QUICK SELECT'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byIcon(Icons.do_not_disturb_on_rounded),
        ),
        findsNothing,
      );
      final dialogContent = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      );
      expect(
        tester.getTopLeft(find.text('QUICK SELECT')).dx,
        tester.getTopLeft(dialogContent).dx,
      );
      expect(find.text('3h'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Cancel')).dy,
        tester.getCenter(find.text('Mute for 3 hrs')).dy,
      );

      // Select 3h preset and confirm
      await tester.tap(find.text('3h'));
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Mute for 3 hrs'));
      await flushFontsAndSettle(tester);

      // Override should now be active for 3 hours and pill should dynamically display '3h Mute'
      expect(repository.getActiveOverride(testApp.id), isNotNull);
      expect(repository.getActiveOverride(testApp.id)!.durationMinutes, 180);
      expect(find.text('3h Mute'), findsOneWidget);
      expect(find.text('+ Custom'), findsNothing);
      expect(find.text('Clear Temporary Override'), findsOneWidget);

      // Tap Clear Temporary Override button
      await tester.tap(find.text('Clear Temporary Override'));
      await flushFontsAndSettle(tester);

      // Custom timer should now be cleared and pill should reset back to + Custom
      expect(repository.getActiveOverride(testApp.id), isNull);
      expect(find.text('Clear Temporary Override'), findsNothing);
      expect(find.text('+ Custom'), findsOneWidget);
      expect(find.text('3h Mute'), findsNothing);
    },
  );

  testWidgets('Custom mute dialog remains usable with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final app = ManagedApp(
      id: 'large-text-app',
      packageName: 'com.example.large',
      displayName: 'Example App',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await repository.addApp(app);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: AppDetailsScreen(app: app, repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.ensureVisible(find.text('+ Custom'));
    await tester.tap(find.text('+ Custom'));
    await flushFontsAndSettle(tester);
    expect(find.text('Custom mute'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Cancel')).dy,
      tester.getCenter(find.text('Mute for 3 hrs')).dy,
    );
    await tester.tap(find.text('24h Day'));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Cancel')).dy,
      tester.getCenter(find.text('Mute for 24 hrs')).dy,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await flushFontsAndSettle(tester);
    expect(repository.getActiveOverride(app.id), isNull);
  });

  for (final scenario in [
    (size: const Size(360, 800), mode: ThemeMode.light),
    (size: const Size(360, 800), mode: ThemeMode.dark),
    (size: const Size(800, 1200), mode: ThemeMode.light),
    (size: const Size(800, 1200), mode: ThemeMode.dark),
    (size: const Size(1024, 1100), mode: ThemeMode.light),
    (size: const Size(1024, 1100), mode: ThemeMode.dark),
  ]) {
    testWidgets('Move In categories adapt and move apps: $scenario', (tester) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      mockPlatform.installedApps = const [
        DiscoveredAppInfo(packageName: 'example.chat', displayName: 'Chat'),
        DiscoveredAppInfo(packageName: 'example.shop', displayName: 'AJIO'),
        DiscoveredAppInfo(packageName: 'example.unknown', displayName: 'Other app'),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: scenario.mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: AddAppsScreen(repository: repository),
      ));
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('move-apps-open')), findsNothing);
      expect(find.text('Discovered Applications (3)'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('app-category-more')));
      await tester.tap(find.byKey(const ValueKey('app-category-more')));
      await tester.pumpAndSettle();
      final travel = find.byKey(const ValueKey('sheet-app-category-travel'));
      await tester.ensureVisible(travel);
      await tester.tap(travel);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('Move In')).style?.fontSize,
        tester.widget<Text>(find.text('Discovered Applications (0)')).style?.fontSize,
      );
      await tester.tap(find.byKey(const ValueKey('move-apps-open')));
      await tester.pumpAndSettle();
      expect(find.text('Move apps to Travel & Transport'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final sheet = find.byType(BottomSheet);
      expect(tester.getSize(sheet).height, lessThanOrEqualTo(scenario.size.height * .85));
      if (scenario.size.width == 360) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 250);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
      Future<void> showApp(String packageName) async {
        await tester.scrollUntilVisible(
          find.byKey(ValueKey('move-app-$packageName')),
          60,
          scrollable: find.descendant(
            of: find.byKey(const ValueKey('move-apps-list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.ensureVisible(find.byKey(ValueKey('move-app-$packageName')));
        await tester.pumpAndSettle();
      }
      await showApp('example.chat');
      await tester.tap(find.byKey(const ValueKey('move-app-example.chat')));
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.assignedCategoryForPackage('example.chat'), isNull);
      await tester.tap(find.byKey(const ValueKey('move-apps-open')));
      await tester.pumpAndSettle();
      await showApp('example.shop');
      await tester.tap(find.byKey(const ValueKey('move-app-example.shop')));
      await tester.pump();
      await showApp('example.chat');
      await tester.tap(find.byKey(const ValueKey('move-app-example.chat')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('move-apps-confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('move-apps-confirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(repository.assignedCategoryForPackage('example.chat'), 'travel');
      expect(repository.assignedCategoryForPackage('example.shop'), 'travel');
      expect(find.text('Discovered Applications (2)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('App category assignments follow apps across category filters', (tester) async {
    tester.view.physicalSize = const Size(1024, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    mockPlatform.installedApps = const [
      DiscoveredAppInfo(packageName: 'example.chat', displayName: 'Chat'),
      DiscoveredAppInfo(packageName: 'example.shop', displayName: 'AJIO'),
    ];
    await repository.moveAppsToCategory({'example.chat'}, 'travel');
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: AddAppsScreen(repository: repository),
    ));
    await flushFontsAndSettle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('app-category-more')));
    await tester.tap(find.byKey(const ValueKey('app-category-more')));
    await tester.pumpAndSettle();
    final travel = find.byKey(const ValueKey('sheet-app-category-travel'));
    await tester.ensureVisible(travel);
    await tester.tap(travel);
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('AJIO'), findsNothing);
    final messaging = find.byKey(const ValueKey('app-category-messaging'));
    await tester.ensureVisible(messaging);
    await tester.tap(messaging);
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsNothing);
    final all = find.byKey(const ValueKey('app-category-all'));
    await tester.ensureVisible(all);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('AJIO'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: BulkApplyScreen(repository: repository),
    ));
    await flushFontsAndSettle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('app-category-more')));
    await tester.tap(find.byKey(const ValueKey('app-category-more')));
    await tester.pumpAndSettle();
    final bulkTravel = find.byKey(const ValueKey('sheet-app-category-travel'));
    await tester.ensureVisible(bulkTravel);
    await tester.tap(bulkTravel);
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('AJIO'), findsNothing);
    final now = DateTime(2026);
    final managed = ManagedApp(
      id: 'example.chat',
      packageName: 'example.chat',
      displayName: 'Chat',
      createdAt: now,
      updatedAt: now,
    );
    await repository.addApp(managed);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: AppDetailsScreen(repository: repository, app: managed),
    ));
    await flushFontsAndSettle(tester);
    expect(find.text('Travel & Transport'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Move In keeps search selections and shows save failures', (tester) async {
    final failing = FailingCategoryRepository(platformService: mockPlatform);
    addTearDown(failing.dispose);
    const apps = [
      DiscoveredAppInfo(packageName: 'example.one', displayName: 'Alpha'),
      DiscoveredAppInfo(packageName: 'example.two', displayName: 'Beta'),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showMoveAppsSheet(
            context,
            repository: failing,
            category: 'travel',
            apps: apps,
          ),
          child: const Text('Open picker'),
        ),
      )),
    ));
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('move-app-example.one')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('move-apps-search')), 'Beta');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move-app-example.two')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('move-apps-search')), '');
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('move-app-example.one'))).value, true);
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('move-app-example.two'))).value, true);
    await tester.ensureVisible(find.byKey(const ValueKey('move-apps-confirm')));
    await tester.tap(find.byKey(const ValueKey('move-apps-confirm')));
    await tester.pump();
    expect(find.text('Could not move apps. Please try again.'), findsOneWidget);
    expect(failing.assignedCategoryForPackage('example.one'), isNull);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (size: const Size(360, 800), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(360, 800), mode: ThemeMode.dark, scale: 2.0),
    (size: const Size(800, 1200), mode: ThemeMode.light, scale: 2.0),
    (size: const Size(800, 1200), mode: ThemeMode.dark, scale: 1.0),
    (size: const Size(1024, 1100), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(1024, 1100), mode: ThemeMode.dark, scale: 2.0),
  ]) {
    testWidgets('Move In sheet presentation: $scenario', (tester) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });
      final icon = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
      );
      final apps = [
        DiscoveredAppInfo(
          packageName: 'example.alpha',
          displayName: 'Alpha app with a longer name',
          iconBytes: icon,
        ),
        const DiscoveredAppInfo(packageName: 'example.beta', displayName: 'Beta Chat'),
      ];
      mockPlatform.installedApps = apps;
      await repository.moveAppsToCategory({'example.alpha'}, 'social');
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: scenario.mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scenario.scale)),
          child: child!,
        ),
        home: Builder(builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showMoveAppsSheet(
              context,
              repository: repository,
              category: 'travel',
              apps: [
                for (final app in apps)
                  DiscoveredAppInfo(packageName: app.packageName, displayName: app.displayName),
              ],
            ),
            child: const Text('Open picker'),
          ),
        )),
      ));
      await tester.tap(find.text('Open picker'));
      await flushFontsAndSettle(tester);
      final sheet = find.byType(BottomSheet);
      final sheetSize = tester.getSize(sheet);
      expect(sheetSize.height, lessThanOrEqualTo(scenario.size.height * .85));
      expect(sheetSize.height, greaterThan(scenario.size.height * .70));
      final sheetSurface = find.descendant(of: sheet, matching: find.byType(Material)).first;
      expect(tester.getSize(sheetSurface).width, lessThanOrEqualTo(640));
      final alpha = find.byKey(const ValueKey('move-app-example.alpha'));
      expect(find.descendant(of: alpha, matching: find.text('Social')), findsOneWidget);
      expect(find.descendant(of: alpha, matching: find.byType(ImportAppIcon)), findsOneWidget);
      expect(find.descendant(of: alpha, matching: find.byType(Image)), findsOneWidget);
      expect(mockPlatform.iconBatches.any((batch) => batch.contains('example.alpha')), isTrue);
      expect(find.text('example.alpha'), findsNothing);
      final beta = find.byKey(const ValueKey('move-app-example.beta'));
      await tester.scrollUntilVisible(
        beta,
        60,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('move-apps-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.descendant(of: beta, matching: find.text('Messaging')), findsOneWidget);
      expect(find.descendant(of: beta, matching: find.text('B')), findsOneWidget);
      final search = find.byKey(const ValueKey('move-apps-search'));
      expect(find.ancestor(of: search, matching: find.byType(FrostedSearchBar)), findsOneWidget);
      final cancel = find.byKey(const ValueKey('move-apps-cancel'));
      final confirm = find.byKey(const ValueKey('move-apps-confirm'));
      await tester.ensureVisible(cancel);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(search).dy, lessThan(tester.getTopLeft(cancel).dy));
      expect(tester.getSize(cancel), tester.getSize(confirm));
      final cancelShape = tester.widget<OutlinedButton>(cancel).style!.shape!.resolve({});
      final confirmShape = tester.widget<FilledButton>(confirm).style!.shape!.resolve({});
      expect(cancelShape, confirmShape);
      if (scenario.size.width == 360) {
        await tester.tap(search);
        tester.view.viewInsets = const FakeViewPadding(bottom: 250);
        await tester.pumpAndSettle();
        await tester.ensureVisible(search);
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(search).dy, lessThanOrEqualTo(scenario.size.height - 250));
        await tester.enterText(search, 'no match');
        await tester.pumpAndSettle();
        expect(find.text('No matching apps.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Move In cancellation never changes assignments', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    const app = DiscoveredAppInfo(packageName: 'example.chat', displayName: 'Chat');
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showMoveAppsSheet(
            context,
            repository: repository,
            category: 'travel',
            apps: const [app],
          ),
          child: const Text('Open picker'),
        ),
      )),
    ));
    for (final dismissal in ['cancel', 'back', 'barrier']) {
      await tester.tap(find.text('Open picker'));
      await tester.pumpAndSettle();
      final confirm = find.byKey(const ValueKey('move-apps-confirm'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('move-app-example.chat')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      if (dismissal == 'cancel') {
        await tester.tap(find.byKey(const ValueKey('move-apps-cancel')));
      } else if (dismissal == 'back') {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tapAt(const Offset(10, 10));
      }
      await tester.pumpAndSettle();
      expect(confirm, findsNothing);
      expect(repository.assignedCategoryForPackage(app.packageName), isNull);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'AddAppsScreen shows Manage for managed apps and opens app details',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      mockPlatform.installedApps = const [
        DiscoveredAppInfo(
          packageName: 'com.example.managed',
          displayName: 'Managed App',
        ),
        DiscoveredAppInfo(
          packageName: 'com.example.fresh',
          displayName: 'Fresh App',
        ),
      ];
      final now = DateTime.now();
      await repository.addApp(
        ManagedApp(
          id: 'com.example.managed',
          packageName: 'com.example.managed',
          displayName: 'Managed App',
          createdAt: now,
          updatedAt: now,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AddAppsScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);

      expect(find.text('Auto-synced'), findsNothing);
      expect(find.text('Active'), findsNothing);
      expect(find.text('Manage'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('add-app-com.example.fresh')),
        findsOneWidget,
      );
      expect(find.text('Add'), findsOneWidget);
      expect(find.text('Discovered Applications (2)'), findsOneWidget);

      await repository.removeApp('com.example.managed');
      await tester.pump();
      expect(find.text('Manage'), findsNothing);
      expect(find.text('Add'), findsNWidgets(2));

      await repository.addApp(
        ManagedApp(
          id: 'com.example.managed',
          packageName: 'com.example.managed',
          displayName: 'Managed App',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await tester.pump();
      expect(find.text('Manage'), findsOneWidget);

      await tester.tap(find.text('Manage'));
      await flushFontsAndSettle(tester);
      expect(find.byType(AppDetailsScreen), findsOneWidget);
    },
  );

  for (final size in [const Size(390, 844), const Size(1024, 900)]) {
    testWidgets(
      'Rules buttons animate together with anchored right edges ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (var i = 0; i < 20; i++) {
          await repository.addApp(
            ManagedApp(
              id: 'app_$i',
              packageName: 'com.app$i',
              displayName: 'App $i',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          );
        }
        await tester.pumpWidget(
          wrapWithTheme(DashboardScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);
        final add = find.byKey(const ValueKey('rules-add-app-fab'));
        final apply = find.byKey(const ValueKey('rules-apply-fab'));
        final initialAdd = tester.getRect(add);
        final initialApply = tester.getRect(apply);
        final scroll = find.byType(Scrollable).first;

        await tester.drag(scroll, const Offset(0, -180));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final midAdd = tester.getRect(add);
        final midApply = tester.getRect(apply);
        expect(midAdd.width, inExclusiveRange(60, initialAdd.width));
        expect(midApply.width, inExclusiveRange(60, initialApply.width));
        expect(midAdd.right, closeTo(initialAdd.right, 0.01));
        expect(midApply.right, closeTo(initialApply.right, 0.01));
        expect(
          (midAdd.width - 60) / (initialAdd.width - 60),
          closeTo((midApply.width - 60) / (initialApply.width - 60), 0.001),
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(add).width, closeTo(60, 0.01));
        expect(tester.getSize(apply).width, closeTo(60, 0.01));
        expect(tester.getRect(add).right, closeTo(initialAdd.right, 0.01));
        expect(tester.getRect(apply).right, closeTo(initialApply.right, 0.01));

        await tester.drag(scroll, const Offset(0, 100));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.getSize(add).width,
          inExclusiveRange(60, initialAdd.width),
        );
        expect(tester.getRect(add).right, closeTo(initialAdd.right, 0.01));
        expect(tester.getRect(apply).right, closeTo(initialApply.right, 0.01));
        await tester.drag(scroll, const Offset(0, -60));
        await tester.pumpAndSettle();
        expect(tester.getSize(add).width, closeTo(60, 0.01));
        expect(tester.getRect(add).right, closeTo(initialAdd.right, 0.01));
        expect(tester.getRect(apply).right, closeTo(initialApply.right, 0.01));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Add Apps icons update without rebuilding rows or shifting the list ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final icon = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
        );
        mockPlatform.installedApps = [
          for (var i = 0; i < 100; i++)
            DiscoveredAppInfo(
              packageName: 'com.app$i',
              displayName: 'App $i',
              iconBytes: icon,
            ),
        ];
        mockPlatform.iconsGate = Completer<void>();
        await tester.pumpWidget(
          wrapWithTheme(AddAppsScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);

        expect(find.byType(FrostedSearchListFade), findsOneWidget);
        final add = find.byKey(const ValueKey('add-app-com.app0'));
        final buttonBefore = tester.widget(add);
        final rectBefore = tester.getRect(add);
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position;
        final offsetBefore = position.pixels;
        mockPlatform.iconsGate!.complete();
        await flushFontsAndSettle(tester);
        expect(
          identical(tester.widget(add), buttonBefore),
          isTrue,
          reason: 'icon arrivals must not rebuild the page or app rows',
        );
        expect(tester.getRect(add), rectBefore);
        expect(position.pixels, offsetBefore);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('app-icon-com.app0')),
            matching: find.byType(Image),
          ),
          findsOneWidget,
        );
        expect(mockPlatform.iconBatches, isNotEmpty);
        expect(mockPlatform.iconBatches.every((b) => b.length <= 8), isTrue);
        expect(
          mockPlatform.iconBatches.expand((b) => b).toSet().length,
          lessThan(mockPlatform.installedApps.length),
          reason: 'prefetch remains viewport-bounded, not all apps up front',
        );
        final requests = mockPlatform.iconRequests;
        await InstalledAppsCache.instance.loadIcons(
          mockPlatform.iconBatches.expand((b) => b),
        );
        expect(
          mockPlatform.iconRequests,
          requests,
          reason: 'loaded icons stay cached',
        );

        final list = find.byType(Scrollable).last;
        await tester.fling(list, const Offset(0, -350), 1500);
        await flushFontsAndSettle(tester);
        await tester.enterText(find.byType(TextField), 'App 99');
        await flushFontsAndSettle(tester);
        expect(find.byKey(const ValueKey('add-app-com.app99')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Rules buttons respect reduced motion', (tester) async {
    for (var i = 0; i < 20; i++) {
      await repository.addApp(
        ManagedApp(
          id: 'app_$i',
          packageName: 'com.app$i',
          displayName: 'App $i',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: DashboardScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -180));
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('rules-add-app-fab'))).width,
      closeTo(60, 0.01),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('rules-apply-fab'))).width,
      closeTo(60, 0.01),
    );
  });

  test('InstalledAppsCache fetches icons once and flags uninstalled apps only after loading', () async {
    final cache = InstalledAppsCache.instance;
    mockPlatform.installedApps = [
      DiscoveredAppInfo(
        packageName: 'com.example.one',
        displayName: 'One App',
        iconBytes: Uint8List.fromList([1, 2, 3]),
      ),
    ];
    mockPlatform.uninstalledPackages = {'com.example.gone'};

    expect(cache.isUninstalled('com.example.gone'), isFalse);
    await cache.ensureLoaded();
    expect(cache.iconFor('com.example.one'), isNull);

    await cache.loadIcons(['com.example.one']);
    await cache.loadIcons(['com.example.one']);
    expect(cache.iconFor('com.example.one'), [1, 2, 3]);
    expect(mockPlatform.iconRequests, 1);

    await cache.checkInstalled(['com.example.one', 'com.example.gone']);
    expect(cache.isUninstalled('com.example.one'), isFalse);
    expect(cache.isUninstalled('com.example.gone'), isTrue);
  });

  testWidgets('Rules page greys out uninstalled apps but keeps the rule', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final now = DateTime.now();
    await repository.addApp(
      ManagedApp(
        id: 'com.example.gone',
        packageName: 'com.example.gone',
        displayName: 'Gone App',
        createdAt: now,
        updatedAt: now,
      ),
    );
    mockPlatform.uninstalledPackages = {'com.example.gone'};

    await tester.pumpWidget(
      wrapWithTheme(DashboardScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);
    expect(find.text('UNINSTALLED'), findsNothing);

    await tester.runAsync(
      () => InstalledAppsCache.instance.checkInstalled(['com.example.gone']),
    );
    await tester.pump();
    expect(find.text('UNINSTALLED'), findsOneWidget);

    await tester.tap(find.byType(StitchSwitch), warnIfMissed: false);
    await flushFontsAndSettle(tester);
    expect(repository.managedApps.single.enabled, isTrue);
    expect(find.byType(AppDetailsScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(AppDetailsScreen))).pop();
    await flushFontsAndSettle(tester);

    await tester.tap(find.text('Gone App'));
    await flushFontsAndSettle(tester);
    expect(find.byType(AppDetailsScreen), findsOneWidget);
  });

  testWidgets(
    'AddAppsScreen reuses the shared app list and refreshes only changed packages',
    (WidgetTester tester) async {
      mockPlatform.installedApps = [
        DiscoveredAppInfo(
          packageName: 'com.example.one',
          displayName: 'One App',
        ),
      ];
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: AddAppsScreen(key: UniqueKey(), repository: repository),
          ),
        );
      }

      await open();
      await flushFontsAndSettle(tester);
      expect(
        find.byKey(const ValueKey('add-app-com.example.one')),
        findsOneWidget,
      );

      mockPlatform.installedApps = [
        ...mockPlatform.installedApps,
        DiscoveredAppInfo(
          packageName: 'com.example.two',
          displayName: 'Two App',
        ),
      ];
      mockPlatform.installedAppsGate = Completer<void>();
      await open();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.byKey(const ValueKey('add-app-com.example.one')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('add-app-com.example.two')),
        findsNothing,
      );

      mockPlatform.installedAppsGate!.complete();
      mockPlatform.changeSequence = 1;
      mockPlatform.changedPackages = ['com.example.two'];
      InstalledAppsCache.instance.refreshChanges();
      await tester.pump();
      await flushFontsAndSettle(tester);
      expect(
        find.byKey(const ValueKey('add-app-com.example.two')),
        findsOneWidget,
      );
    },
  );

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 844), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 844), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 1300), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 1300), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Schedule editor aligns rule name and keeps Save visible (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: ScheduleEditorScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        final button = find.byKey(const ValueKey('schedule-save-fab'));
        expect(button.hitTestable(), findsOneWidget);
        final initialButton = tester.getRect(button);
        expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
        final dropdown = find.byKey(const ValueKey('template-dropdown'));
        final dropdownRect = tester.getRect(dropdown);
        await tester.tap(dropdown);
        await flushFontsAndSettle(tester);
        final menuItem = find.byType(MenuItemButton).first;
        final menuPanel = find
            .ancestor(of: menuItem, matching: find.byType(Material))
            .first;
        final menuRect = tester.getRect(menuPanel);
        expect(menuRect.top, greaterThanOrEqualTo(dropdownRect.bottom));
        expect(menuRect.top - dropdownRect.bottom, lessThan(12));
        expect((menuRect.left - dropdownRect.left).abs(), lessThan(1));
        expect((menuRect.width - dropdownRect.width).abs(), lessThan(1));
        await tester.tapAt(const Offset(5, 5));
        await flushFontsAndSettle(tester);

        await tester.enterText(find.byType(TextField), 'Work Focus Hours');
        await tester.pump();

        final textCenter = tester.getCenter(find.text('Work Focus Hours'));
        final iconCenter = tester.getCenter(
          find.byIcon(Icons.edit_note_rounded),
        );
        expect((textCenter.dy - iconCenter.dy).abs(), lessThan(1.5));

        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        position.jumpTo(position.maxScrollExtent);
        await flushFontsAndSettle(tester);
        expect(tester.getRect(button), initialButton);
        expect(button.hitTestable(), findsOneWidget);
        expect(
          tester.getBottomLeft(find.text('M')).dy,
          lessThan(tester.getTopLeft(button).dy),
        );

        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(button.hitTestable(), findsOneWidget);
        expect(
          tester.getBottomLeft(button).dy,
          lessThanOrEqualTo(scenario.size.height - 300),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [const Size(390, 844), const Size(1024, 900)]) {
    for (final updating in [false, true]) {
      testWidgets(
        'Floating Save ${updating ? 'updates' : 'creates'} app schedule ($size)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final app = ManagedApp(
            id: 'editor_app',
            packageName: 'com.editor',
            displayName: 'Editor App',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          );
          await repository.addApp(app);
          final original = ScheduleRule(
            id: 'original',
            appId: app.id,
            name: 'Evening',
            enabled: false,
            mode: ScheduleMode.allowDuring,
            startTime: const TimeOfDayValue(hour: 19, minute: 0),
            endTime: const TimeOfDayValue(hour: 21, minute: 0),
            daysOfWeek: {6, 7},
            allowVipContacts: false,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          );
          if (updating) {
            await repository.saveRule(original, autoSaveTemplate: false);
          }
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ScheduleEditorScreen(
                          repository: repository,
                          targetApp: app,
                          existingRule: updating ? original : null,
                        ),
                      ),
                    ),
                    child: const Text('Open editor'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open editor'));
          await flushFontsAndSettle(tester);
          final save = find.byKey(const ValueKey('schedule-save-fab'));
          expect(save.hitTestable(), findsOneWidget);
          expect(find.text('Urgent Call Escalation'), findsNothing);
          await tester.enterText(find.byType(TextField), 'Updated name');
          await tester.tap(save);
          await pumpFor(tester, const Duration(milliseconds: 600));

          expect(find.byType(ScheduleEditorScreen), findsNothing);
          final saved = repository.getRulesForApp(app.id).single;
          expect(saved.name, 'Updated name');
          if (updating) {
            expect(saved.id, original.id);
            expect(saved.enabled, isFalse);
            expect(saved.mode, original.mode);
            expect(saved.daysOfWeek, original.daysOfWeek);
            expect(saved.startTime, original.startTime);
            expect(saved.endTime, original.endTime);
            expect(saved.allowVipContacts, isFalse);
            expect(saved.createdAt, original.createdAt);
          } else {
            expect(saved.mode, ScheduleMode.blockDuring);
            expect(saved.daysOfWeek, {1, 2, 3, 4, 5});
            expect(saved.enabled, isTrue);
          }
          await pumpFor(tester, const Duration(seconds: 5));
        },
      );
    }

    testWidgets(
      'Floating Done stays visible and returns without removing app changes ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final app = ManagedApp(
          id: 'details_app',
          packageName: 'com.details',
          displayName: 'Details App',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );
        await repository.addApp(app);
        for (var i = 0; i < 12; i++) {
          await repository.saveRule(
            ScheduleRule(
              id: 'details_rule_$i',
              appId: app.id,
              name: 'Rule $i',
              mode: ScheduleMode.blockDuring,
              startTime: const TimeOfDayValue(hour: 9, minute: 0),
              endTime: const TimeOfDayValue(hour: 17, minute: 0),
              daysOfWeek: {1},
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
            autoSaveTemplate: false,
          );
        }
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          AppDetailsScreen(repository: repository, app: app),
                    ),
                  ),
                  child: const Text('Open details'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open details'));
        await flushFontsAndSettle(tester);
        final done = find.byKey(const ValueKey('app-details-done-fab'));
        expect(done.hitTestable(), findsOneWidget);
        final rect = tester.getRect(done);
        await tester.tap(find.byType(StitchSwitch).first);
        await tester.pumpAndSettle();
        expect(repository.managedApps.single.enabled, isFalse);

        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.getRect(done), rect);
        expect(
          tester.getBottomLeft(find.text('Remove from Apps Page')).dy,
          lessThan(rect.top),
        );
        await tester.tap(done);
        await flushFontsAndSettle(tester);
        expect(find.byType(AppDetailsScreen), findsNothing);
        expect(find.text('Open details'), findsOneWidget);
        expect(repository.managedApps.single.enabled, isFalse);
        expect(repository.getRulesForApp(app.id), hasLength(12));
      },
    );
  }

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 3600), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 3600), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 2600), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 2600), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Settings Saved Rules can edit and delete templates (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await repository.saveRuleTemplate(
          RuleTemplate(
            id: 'template_wrong',
            name: 'Wrong Rule',
            mode: ScheduleMode.blockDuring,
            startTime: const TimeOfDayValue(hour: 22, minute: 0),
            endTime: const TimeOfDayValue(hour: 23, minute: 0),
            daysOfWeek: const {6, 7},
            allowVipContacts: false,
            createdAt: DateTime.now(),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        await openSettingsCategory(tester, 'settings-category-saved-rules');

        expect(find.text('SAVED RULES'), findsOneWidget);
        final defaultTile = find.byKey(
          const ValueKey('saved-rule-template_work_focus'),
        );
        final wrongTile = find.byKey(
          const ValueKey('saved-rule-template_wrong'),
        );
        expect(
          find.descendant(of: defaultTile, matching: find.text('DEFAULT')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: defaultTile, matching: find.text('Focus Hours')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: defaultTile, matching: find.byTooltip('Delete')),
          findsNothing,
        );
        expect(
          find.descendant(of: defaultTile, matching: find.byTooltip('Edit')),
          findsNothing,
        );

        await tester.tap(
          find.descendant(of: wrongTile, matching: find.byTooltip('Edit')),
        );
        await flushFontsAndSettle(tester);
        expect(find.text('Edit Saved Rule'), findsOneWidget);
        expect(find.text('QUICK LOAD TEMPLATE / SAVED RULE'), findsNothing);
        expect(find.text('RULE NAME'), findsOneWidget);
        expect(
          find.text(
            'Apps already using this rule keep their current schedule.',
          ),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextField), 'Late Weekend');
        final everyday = find.text('Everyday');
        await tester.scrollUntilVisible(
          everyday,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(everyday);
        await tester.pump();
        final save = find.byKey(const ValueKey('schedule-save-fab'));
        await tester.tap(save);
        await flushFontsAndSettle(tester);
        expect(find.text('Edit Saved Rule'), findsNothing);
        expect(find.text('Late Weekend'), findsOneWidget);
        final edited = repository.ruleTemplates.firstWhere(
          (t) => t.id == 'template_wrong',
        );
        expect(edited.name, 'Late Weekend');
        expect(edited.daysOfWeek, {1, 2, 3, 4, 5, 6, 7});
        expect(edited.allowVipContacts, isFalse);

        await tester.tap(
          find.descendant(of: wrongTile, matching: find.byTooltip('Delete')),
        );
        await flushFontsAndSettle(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await flushFontsAndSettle(tester);
        expect(wrongTile, findsNothing);
        expect(
          repository.ruleTemplates.any((t) => t.id == 'template_wrong'),
          isFalse,
        );

        final addRuleRow = find.byKey(
          const ValueKey('settings-add-saved-rule'),
        );
        expect(addRuleRow, findsOneWidget);
        expect(find.text('Add rule'), findsOneWidget);
        await tester.tap(addRuleRow);
        await flushFontsAndSettle(tester);
        expect(find.text('New Rule'), findsOneWidget);
        expect(find.text('QUICK LOAD TEMPLATE / SAVED RULE'), findsNothing);
        await tester.enterText(find.byType(TextField), 'Quiet Morning');
        final weekends = find.text('Weekends');
        await tester.scrollUntilVisible(
          weekends,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(weekends);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('schedule-save-fab')));
        await flushFontsAndSettle(tester);
        expect(find.text('New Rule'), findsNothing);
        expect(find.text('Quiet Morning'), findsOneWidget);
        expect(
          repository.ruleTemplates.any((t) => t.name == 'Quiet Morning'),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Backup and Move In share sheet presentation: $mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => showBackupExportDialog(context),
                    child: const Text('Open backup'),
                  ),
                  TextButton(
                    onPressed: () => showMoveAppsSheet(
                      context,
                      repository: repository,
                      category: 'messaging',
                      apps: const [
                        DiscoveredAppInfo(
                          packageName: 'example.shared',
                          displayName: 'Example',
                        ),
                      ],
                    ),
                    child: const Text('Open move'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open backup'));
      await flushFontsAndSettle(tester);
      final backupStyle = tester
          .widget<Text>(find.text('Choose backup contents'))
          .style;
      final backupCancel = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Cancel'),
      );
      final backupConfirm = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Choose file'),
      );
      await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open move'));
      await flushFontsAndSettle(tester);
      final moveStyle = tester
          .widget<Text>(find.text('Move apps to Messaging'))
          .style;
      final moveCancel = tester.widget<OutlinedButton>(
        find.byKey(const ValueKey('move-apps-cancel')),
      );
      final moveConfirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('move-apps-confirm')),
      );
      expect(moveStyle, backupStyle);
      expect(
        moveCancel.style!.shape!.resolve({}),
        backupCancel.style!.shape!.resolve({}),
      );
      expect(
        moveConfirm.style!.shape!.resolve({}),
        backupConfirm.style!.shape!.resolve({}),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Backup export selection and privacy use bottom sheets', (
    tester,
  ) async {
    Object? selection;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  selection = await showBackupExportDialog(context);
                },
                child: const Text('Export'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(find.text('Choose backup contents'), findsOneWidget);
    expect(tester.widget<Text>(find.text('App categories')).style?.fontSize,
        tester.widget<Text>(find.text('Settings')).style?.fontSize);
    expect(tester.widget<Text>(find.text('Category names, icons and manual app assignments')).style?.fontSize,
        tester.widget<Text>(find.text('Four backup preferences')).style?.fontSize);
    expect(find.byIcon(Icons.backup_outlined), findsOneWidget);
    expect(find.text('Optional contents'), findsOneWidget);
    expect(find.text('Activity log'), findsOneWidget);
    expect(find.text('Always included'), findsOneWidget);
    expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
    expect(find.byIcon(Icons.history_rounded), findsOneWidget);
    final includedHeading = tester.widget<Text>(find.text('Always included'));
    expect(includedHeading.style?.fontWeight, FontWeight.w700);
    expect(includedHeading.style?.letterSpacing, 0.4);
    expect(find.byType(BottomSheet), findsOneWidget);
    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      tester.getSize(find.byType(BottomSheet)).height,
      lessThanOrEqualTo(screenHeight * 0.85),
    );

    await tester.ensureVisible(find.text('Settings'));
    await tester.tap(find.text('Settings'));
    await tester.ensureVisible(find.text('History'));
    await tester.tap(find.text('History'));
    await tester.ensureVisible(find.text('Choose file'));
    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(find.text('Keep this backup private'), findsOneWidget);
    expect(find.byIcon(Icons.privacy_tip_outlined), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text('Privacy warning'), findsOneWidget);
    expect(find.textContaining('not securely encrypted'), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      tester.getSize(find.byType(BottomSheet)).height,
      lessThanOrEqualTo(screenHeight * 0.85),
    );

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(selection, isNotNull);
    final export = selection! as BackupExportSelection;
    expect(export.includeSettings, isTrue);
    expect(export.includeInsights, isFalse);
    expect(export.activityCategories, contains('history'));
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('Import distinguishes missing and empty saved-rule sections', (
    tester,
  ) async {
    InspectedBackup backup(Map<String, dynamic> payload) => InspectedBackup(
      payload: payload,
      apps: const [],
      rules: const [],
      templates: const [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => showBackupImportDialog(context, backup({})),
                  child: const Text('Missing'),
                ),
                TextButton(
                  onPressed: () => showBackupImportDialog(
                    context,
                    backup({'ruleTemplates': <Object>[]}),
                  ),
                  child: const Text('Empty'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Missing'));
    await tester.pumpAndSettle();
    expect(find.text('Not included in this backup.'), findsOneWidget);
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Empty'));
    await tester.pumpAndSettle();
    expect(find.text('No saved rules in this backup.'), findsOneWidget);
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Import shows Activity availability and selected categories', (
    tester,
  ) async {
    BackupImportSelection? selection;
    Future<void> open(
      BuildContext context,
      Map<String, dynamic> payload,
    ) async {
      selection = await showBackupImportDialog(
        context,
        InspectedBackup(
          payload: payload,
          apps: const [],
          rules: const [],
          templates: const [],
        ),
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => open(context, {}),
                  child: const Text('Missing activity'),
                ),
                TextButton(
                  onPressed: () => open(context, {
                    'activity': {'categories': [], 'events': []},
                  }),
                  child: const Text('Empty activity'),
                ),
                TextButton(
                  onPressed: () => open(context, {
                    'activity': {
                      'categories': ['history'],
                      'events': [
                        {'packageName': 'com.chat', 'appName': 'Chat'},
                      ],
                    },
                  }),
                  child: const Text('Included activity'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Missing activity'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ACTIVITY LOG'));
    expect(
      find.textContaining('Not included in this backup. Select Activity'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Empty activity'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ACTIVITY LOG'));
    expect(
      find.text('No Activity categories are available in this backup.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Included activity'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('History'));
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Chat'),
          matching: find.byType(CheckboxListTile),
        ),
        matching: find.byType(ImportAppIcon),
      ),
      findsOneWidget,
    );
    expect(find.text('ACTIVITY APPS'), findsOneWidget);
    expect(find.byIcon(Icons.apps_rounded), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(selection?.activityCategories, {'history'});
    expect(selection?.activityPackages, {'com.chat'});
    await flushFontsAndSettle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Import shows Insights availability and app choices', (
    tester,
  ) async {
    final draft = BackupImportDraft();
    BackupImportSelection? selection;
    Future<void> open(
      BuildContext context,
      Map<String, dynamic> payload,
    ) async {
      selection = await showBackupImportDialog(
        context,
        InspectedBackup(
          payload: payload,
          apps: const [],
          rules: const [],
          templates: const [],
        ),
        draft: draft,
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => open(context, {}),
                  child: const Text('Missing insights'),
                ),
                TextButton(
                  onPressed: () => open(context, {
                    'insights': {
                      'buckets': [
                        {'packageName': 'com.chat', 'appName': 'Chat'},
                        {'packageName': 'com.mail', 'appName': 'Mail'},
                      ],
                    },
                  }),
                  child: const Text('Included insights'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Missing insights'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('INSIGHTS APPS'));
    expect(
      tester.getTopLeft(find.text('INSIGHTS APPS')).dy,
      greaterThan(tester.getTopLeft(find.text('ACTIVITY LOG')).dy),
    );
    expect(
      find.textContaining(
        'Not included in this backup. Select Weekly Insights',
      ),
      findsOneWidget,
    );
    expect(find.text('Restore Insights'), findsNothing);
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Included insights'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Restore Insights'));
    expect(find.text('Chat'), findsNothing);
    await tester.tap(find.text('Restore Insights'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Mail'));
    await tester.tap(find.text('Mail'));
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(selection?.insightsPackages, {'com.chat'});

    await tester.tap(find.text('Included insights'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Mail'));
    expect(
      tester
          .widget<CheckboxListTile>(
            find.ancestor(
              of: find.text('Mail'),
              matching: find.byType(CheckboxListTile),
            ),
          )
          .value,
      isFalse,
    );
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Backup choices disable unsupported sections and allow categories only',
    (tester) async {
      final backup = await inspectBackup(
        BackupCodec.encode({
          'app': 'Notiflow',
          'format': 'notiflow-backup-v2',
          'insights': 'invalid',
          'appCategories': {
            'items': [
              {'id': 'study', 'label': 'Study', 'iconId': 'apps'},
            ],
            'assignments': <String, String>{},
          },
        }),
      );
      BackupImportSelection? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async =>
                    selected = await showBackupImportDialog(context, backup),
                child: const Text('Open choices'),
              ),
            ),
          ),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Open choices'));
      await tester.pumpAndSettle();
      final unavailable = find.widgetWithText(
        CheckboxListTile,
        'Weekly Insights',
      );
      expect(tester.widget<CheckboxListTile>(unavailable).onChanged, isNull);
      expect(find.text('App categories'), findsOneWidget);
      final categoryText = tester.widget<Text>(find.text('App categories'));
      expect(categoryText.style?.fontSize,
          Theme.of(tester.element(find.text('App categories'))).textTheme.bodyMedium?.fontSize);
      await tester.tap(find.text('App categories'));
      await tester.ensureVisible(find.text('Review import'));
      await tester.tap(find.text('Review import'));
      await tester.pumpAndSettle();
      expect(selected?.importAppCategories, isTrue);
      expect(selected?.rulePackages, isEmpty);
      expect(selected?.insightsPackages, isEmpty);
    },
  );

  testWidgets('Categories-only backup restores and reports categories', (tester) async {
    final content = BackupCodec.encode({
      'app': 'Notiflow', 'format': 'notiflow-backup-v2',
      'appCategories': {
        'items': [{'id': 'study', 'label': 'Study', 'iconId': 'apps'}],
        'assignments': <String, String>{},
      },
    });
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(builder: (context) => Scaffold(body: TextButton(
        onPressed: () => importSelectiveBackupWithUi(context, repository, content),
        child: const Text('Open categories backup'),
      ))),
    ));
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Open categories backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('App categories'));
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Restore selected'));
    await tester.tap(find.text('Restore selected'));
    await tester.pumpAndSettle();
    expect(repository.allAppCategories.where((item) => item.label == 'Study'), hasLength(1));
    expect(find.text('App categories'), findsOneWidget);
    expect(find.text('No new items restored'), findsNothing);
  });

  testWidgets('Review shows modes only for selected optional data', (
    tester,
  ) async {
    mockPlatform.installedApps = [
      DiscoveredAppInfo(
        packageName: 'com.activity',
        displayName: 'Activity Chat',
        iconBytes: base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
        ),
      ),
    ];
    final payload =
        jsonDecode(repository.exportRulesJson()) as Map<String, dynamic>;
    payload['activity'] = {
      'categories': ['history', 'digest', 'silenced', 'allowed'],
      'events': [
        {
          'id': 'event-1',
          'packageName': 'com.activity',
          'appName': 'Activity Chat',
          'timestampMs': 1000000,
          'action': 'allowed',
          'historyOnly': true,
        },
      ],
      'windows': [],
      'ranges': [
        {
          'packageName': 'com.activity',
          'category': 'history',
          'startMs': DateTime(2026, 11, 22, 9).millisecondsSinceEpoch,
          'endMs': DateTime(2026, 11, 22, 18).millisecondsSinceEpoch,
        },
      ],
    };
    payload['insights'] = {
      'buckets': [
        {
          'packageName': 'com.insight',
          'appName': 'Insight Mail',
          'hourMs': 1000000,
          'allowed': 1,
          'silenced': 0,
        },
      ],
      'coverage': [],
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => importSelectiveBackupWithUi(
                context,
                repository,
                BackupCodec.encode(payload),
              ),
              child: const Text('Open restore'),
            ),
          ),
        ),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Open restore'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();

    Finder reviewContent(String title, String value) => find.descendant(
      of: find.byKey(ValueKey('import-review-$title')),
      matching: find.text(value),
    );
    expect(reviewContent('ACTIVITY APPS', 'None selected.'), findsOneWidget);
    expect(reviewContent('INSIGHTS APPS', 'None selected.'), findsOneWidget);
    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('History'));
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    for (final category in ['Digest', 'Silenced', 'Allowed']) {
      await tester.ensureVisible(find.text(category));
      await tester.tap(find.text(category));
      await tester.pumpAndSettle();
    }
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Activity Chat'),
          matching: find.byType(CheckboxListTile),
        ),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Restore Insights'));
    await tester.tap(find.text('Restore Insights'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Insight Mail'),
          matching: find.byType(CheckboxListTile),
        ),
        matching: find.byType(ImportAppIcon),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    for (final category in {
      'History': Icons.history_rounded,
      'Digest': Icons.inbox_rounded,
      'Silenced': Icons.notifications_off_rounded,
      'Allowed': Icons.notifications_active_rounded,
    }.entries) {
      final label = reviewContent('ACTIVITY', category.key);
      expect(label, findsOneWidget);
      expect(
        find.descendant(
          of: find.ancestor(of: label, matching: find.byType(ImportDetailRow)),
          matching: find.byIcon(category.value),
        ),
        findsOneWidget,
      );
    }
    expect(reviewContent('ACTIVITY APPS', 'Activity Chat'), findsOneWidget);
    expect(reviewContent('INSIGHTS APPS', 'Insight Mail'), findsOneWidget);
    for (final section in ['ACTIVITY APPS', 'INSIGHTS APPS']) {
      expect(reviewContent(section, 'Mode: Merge.'), findsOneWidget);
      final appName = section == 'ACTIVITY APPS'
          ? 'Activity Chat'
          : 'Insight Mail';
      expect(
        tester
            .widget<Text>(reviewContent(section, 'Mode: Merge.'))
            .style
            ?.fontSize,
        tester.widget<Text>(reviewContent(section, appName)).style?.fontSize,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey('import-review-$section')),
          matching: find.byType(ImportAppIcon),
        ),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('import-review-ACTIVITY APPS')),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    final modeGroups = find.byType(RadioGroup<BackupDataMode>);
    final activityMode = modeGroups.at(1);
    final activityReplace = find.descendant(
      of: activityMode,
      matching: find.text('Replace'),
    );
    await tester.ensureVisible(activityReplace);
    await tester.tap(activityReplace);
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Activity replacement covers:'), findsOneWidget);
    expect(
      tester
          .widget<Text>(reviewContent('ACTIVITY APPS', 'Mode: Replace.'))
          .style
          ?.fontSize,
      tester
          .widget<Text>(reviewContent('ACTIVITY APPS', 'Activity Chat'))
          .style
          ?.fontSize,
    );
    expect(find.text('Activity Chat'), findsNWidgets(2));
    expect(find.textContaining('History\n'), findsOneWidget);
    expect(find.textContaining('Nov 22'), findsOneWidget);
    expect(find.textContaining('com.activity'), findsNothing);
    expect(find.textContaining('com.insight'), findsNothing);
    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Activity Chat'));
    await tester.tap(find.text('Activity Chat'));
    await tester.ensureVisible(find.text('Insight Mail'));
    await tester.tap(find.text('Insight Mail'));
    await tester.ensureVisible(find.text('Review import'));
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(reviewContent('ACTIVITY APPS', 'None selected.'), findsOneWidget);
    expect(reviewContent('INSIGHTS APPS', 'None selected.'), findsOneWidget);
    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await flushFontsAndSettle(tester);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (mode: ThemeMode.light, scale: 1.0),
    (mode: ThemeMode.dark, scale: 1.5),
  ]) {
    testWidgets(
      'Import complete reports selected optional results ($scenario)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        mockPlatform.backupRestoreResult = {
          'events': 2,
          'skippedEvents': 1,
          'oldEvents': 2,
          'windows': 1,
          'buckets': 3,
          'skippedBuckets': 1,
          'oldBuckets': 0,
          'skippedCoverage': 1,
        };
        final icon = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
        );
        mockPlatform.installedApps = [
          DiscoveredAppInfo(
            packageName: 'com.activity',
            displayName: 'Activity Chat',
            iconBytes: icon,
          ),
        ];
        final payload =
            jsonDecode(repository.exportRulesJson()) as Map<String, dynamic>;
        payload['settings'] = {'use24HourFormat': true};
        payload['activity'] = {
          'categories': ['history', 'digest'],
          'events': [
            {
              'id': 'event-1',
              'packageName': 'com.activity',
              'appName': 'Activity Chat',
              'timestampMs': 1000000,
              'action': 'allowed',
              'historyOnly': true,
            },
          ],
          'windows': [],
          'ranges': [],
        };
        payload['insights'] = {
          'buckets': [
            {
              'packageName': 'com.insight',
              'appName': 'Insight Mail',
              'hourMs': 1000000,
              'allowed': 1,
              'silenced': 0,
            },
          ],
          'coverage': [],
        };
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scenario.scale)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => importSelectiveBackupWithUi(
                    context,
                    repository,
                    BackupCodec.encode(payload),
                  ),
                  child: const Text('Open restore'),
                ),
              ),
            ),
          ),
        );
        await flushFontsAndSettle(tester);
        await tester.tap(find.text('Open restore'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cancel'));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Import failed'), findsNothing);
        await tester.tap(find.text('Open restore'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('RESTORE SETTINGS'));
        await tester.tap(find.text('RESTORE SETTINGS'));
        await tester.ensureVisible(find.text('History'));
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Digest'));
        await tester.tap(find.text('Digest'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Restore Insights'));
        await tester.tap(find.text('Restore Insights'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Review import'));
        await tester.tap(find.text('Review import'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Restore selected'));
        await tester.tap(find.text('Restore selected'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Import complete'), findsOneWidget);
        expect(find.text('Import failed'), findsNothing);
        expect(find.textContaining('2 Activity events'), findsOneWidget);
        expect(find.textContaining('3 Insights entries'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_AppToastView',
          ),
          findsNothing,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          lessThanOrEqualTo(844 * 0.85),
        );
        final scroll = find.descendant(
          of: find.byType(ImportSummarySheet),
          matching: find.byType(Scrollable),
        );
        expect(scroll, findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('import-summary-activity')),
          80,
          scrollable: scroll,
        );
        expect(find.text('Categories: History, Digest'), findsOneWidget);
        final activitySection = find.byKey(
          const ValueKey('import-summary-activity'),
        );
        expect(find.text('Activity Chat'), findsOneWidget);
        expect(
          find.descendant(of: activitySection, matching: find.byType(Image)),
          findsOneWidget,
        );
        expect(find.text('2 events restored · 3 skipped'), findsOneWidget);
        expect(find.text('1 Digest window restored'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('import-summary-insights')),
          80,
          scrollable: scroll,
        );
        final insightsSection = find.byKey(
          const ValueKey('import-summary-insights'),
        );
        expect(find.text('Insight Mail'), findsOneWidget);
        expect(
          find.descendant(
            of: insightsSection,
            matching: find.byType(ImportAppIcon),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: insightsSection, matching: find.text('I')),
          findsOneWidget,
        );
        expect(find.text('3 entries restored · 1 skipped'), findsOneWidget);
        expect(
          find.textContaining('Source-device Insights coverage'),
          findsOneWidget,
        );
        expect(find.textContaining('com.activity'), findsNothing);
        expect(find.textContaining('com.insight'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('import-summary-done')));
        await flushFontsAndSettle(tester);
        mockPlatform.failBackupRestore = true;
        await tester.tap(find.text('Open restore'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('History'));
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Review import'));
        await tester.tap(find.text('Review import'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Restore selected'));
        await tester.tap(find.text('Restore selected'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Import failed'), findsOneWidget);
        expect(find.text('Import complete'), findsNothing);
        AppToast.hide();
        await tester.pumpWidget(const SizedBox.shrink());
        await flushFontsAndSettle(tester);
      },
    );
  }

  testWidgets('Invalid import shows the unsupported format message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  importSelectiveBackupWithUi(context, repository, 'invalid'),
              child: const Text('Import'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Import'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Unsupported backup format. Import an encoded .notiflow backup. Plain JSON backups are no longer supported.'),
      findsOneWidget,
    );
    expect(find.text('Import complete'), findsNothing);
    AppToast.hide();
    await tester.pumpAndSettle();
  });

  testWidgets('Picker failures show Import failed and cancellation is silent', (
    tester,
  ) async {
    mockPlatform.backupPicker = Completer<String?>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => restoreBackupFromFile(context, repository),
              child: const Text('Import'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Import'));
    await tester.pump();
    mockPlatform.backupPicker!.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Import failed'), findsNothing);

    mockPlatform.backupPicker = Completer<String?>();
    await tester.tap(find.text('Import'));
    await tester.pump();
    mockPlatform.backupPicker!.completeError(StateError('Picker failed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Import failed'), findsOneWidget);
    expect(find.text('Import complete'), findsNothing);
    AppToast.hide();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Import summary shows skipped optional data without claiming it was restored',
    (tester) async {
      final report = ImportReport(
        skippedRuleConflicts: 2,
        skippedSavedRuleConflicts: 1,
        activity: const ImportReportDataSection(
          apps: [
            ImportAppInfo(
              packageName: 'com.missing',
              displayName: 'App name unavailable',
            ),
          ],
          categories: ['Allowed'],
          mode: 'Merge',
          restored: 0,
          skipped: 3,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportSummarySheet(report: report, repository: repository),
          ),
        ),
      );
      await flushFontsAndSettle(tester);
      expect(find.text('2 rules skipped due to conflicts.'), findsOneWidget);
      expect(
        find.text('1 saved rule skipped due to conflicts.'),
        findsOneWidget,
      );
      expect(find.text('0 events restored · 3 skipped'), findsOneWidget);
      expect(find.text('App name unavailable'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('import-summary-insights')),
        findsNothing,
      );
      expect(find.text('No data was restored.'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Backup confirmation fits short content and scrolls long content',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => showBackupConfirmationSheet(
                      context,
                      title: 'Review restore',
                      content: const TextSpan(text: 'A short summary.'),
                      confirmLabel: 'Restore selected',
                    ),
                    child: const Text('Short'),
                  ),
                  TextButton(
                    onPressed: () => showBackupConfirmationSheet(
                      context,
                      title: 'Review restore',
                      content: TextSpan(
                        text: List.filled(100, 'Selected app').join('\n'),
                      ),
                      confirmLabel: 'Restore selected',
                    ),
                    child: const Text('Long'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Short'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(BottomSheet)).height, lessThan(400));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Long'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(BottomSheet)).height, lessThan(844));
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Import sheets remain usable with large text', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => showBackupImportDialog(
                    context,
                    const InspectedBackup(
                      payload: {},
                      apps: [],
                      rules: [],
                      templates: [],
                    ),
                  ),
                  child: const Text('Open import'),
                ),
                TextButton(
                  onPressed: () => showBackupConfirmationSheet(
                    context,
                    title: 'Review restore',
                    content: const TextSpan(text: 'Backup privacy warning.'),
                    reviewSections: [
                      BackupReviewSection(
                        title: 'RULES APP',
                        content: List.filled(30, 'Selected app').join('\n'),
                        icon: Icons.tune_rounded,
                      ),
                    ],
                    confirmLabel: 'Restore selected',
                    isImportReview: true,
                  ),
                  child: const Text('Open review'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Review import'));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open review'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Restore selected'));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Restore selected'));
    await flushFontsAndSettle(tester);
  });

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 844), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 1300), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Import summary removes a waiting app only after confirmation (${scenario.name})',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final vaulted = ManagedApp(
          id: 'app_meesho',
          packageName: 'com.meesho',
          displayName: 'Meesho',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          isDormantVault: true,
        );
        await repository.addApp(vaulted);
        final report = ImportReport(
          waiting: [ImportReportApp(app: vaulted, ruleCount: 1)],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showImportSummarySheet(
                    context,
                    report,
                    repository: repository,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await flushFontsAndSettle(tester);

        final remove = find.byKey(
          const ValueKey('import-summary-remove-app_meesho'),
        );
        await tester.tap(remove);
        await flushFontsAndSettle(tester);
        expect(find.text('Remove Meesho?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await flushFontsAndSettle(tester);
        expect(remove, findsOneWidget);
        expect(
          repository.dormantVaultApps.any((a) => a.id == 'app_meesho'),
          isTrue,
        );

        await tester.tap(remove);
        await flushFontsAndSettle(tester);
        await tester.tap(
          find.byKey(const ValueKey('import-summary-remove-confirm')),
        );
        await tester.pump();
        await pumpFor(tester, const Duration(milliseconds: 400));
        expect(remove, findsNothing);
        expect(
          find.byKey(const ValueKey('import-summary-waiting')),
          findsNothing,
        );
        expect(
          repository.dormantVaultApps.any((a) => a.id == 'app_meesho'),
          isFalse,
        );
        expect(find.text('Removed Meesho from the vault'), findsOneWidget);
        await pumpFor(tester, const Duration(seconds: 4));
      },
    );
  }

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 844), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 1300), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Settings Dormant Vault card lists vaulted apps and removes after confirmation (${scenario.name})',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await repository.addApp(
          ManagedApp(
            id: 'app_meesho',
            packageName: 'com.meesho',
            displayName: 'Meesho',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
            isDormantVault: true,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        await openSettingsCategory(tester, 'settings-category-backup-data');

        final card = find.byKey(const ValueKey('settings-dormant-vault'));
        await tester.ensureVisible(card);
        expect(
          find.descendant(of: card, matching: find.text('1 APP')),
          findsOneWidget,
        );
        await tester.tap(card);
        await flushFontsAndSettle(tester);
        expect(
          find.byKey(const ValueKey('dormant-vault-app_meesho')),
          findsOneWidget,
        );

        final remove = find.byKey(
          const ValueKey('import-summary-remove-app_meesho'),
        );
        await tester.tap(remove);
        await flushFontsAndSettle(tester);
        expect(find.text('Remove Meesho?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await flushFontsAndSettle(tester);
        expect(repository.dormantVaultApps, hasLength(1));

        await tester.tap(remove);
        await flushFontsAndSettle(tester);
        await tester.tap(
          find.byKey(const ValueKey('import-summary-remove-confirm')),
        );
        await tester.pump();
        await pumpFor(tester, const Duration(milliseconds: 400));
        expect(repository.dormantVaultApps, isEmpty);
        expect(
          find.byKey(const ValueKey('dormant-vault-empty')),
          findsOneWidget,
        );
        expect(find.text('No uninstalled apps in the vault'), findsOneWidget);
        expect(find.text('Removed Meesho from the vault'), findsOneWidget);
        await pumpFor(tester, const Duration(seconds: 4));

        await tester.tap(find.byKey(const ValueKey('dormant-vault-done')));
        await flushFontsAndSettle(tester);
        expect(
          find.descendant(of: card, matching: find.text('0 APPS')),
          findsOneWidget,
        );
        expect(find.textContaining('No uninstalled apps.'), findsOneWidget);
      },
    );
  }

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 844), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 844), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 1300), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 1300), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Settings import shows a progress dialog until the backup is restored (${scenario.name})',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        mockPlatform.installedApps = const [
          DiscoveredAppInfo(packageName: 'com.slack', displayName: 'Slack'),
        ];
        await repository.addApp(
          ManagedApp(
            id: 'app_import_slack',
            packageName: 'com.slack',
            displayName: 'Slack',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );
        final backupPayload =
            jsonDecode(repository.exportRulesJson()) as Map<String, dynamic>;
        final savedRule = RuleTemplate.defaultWorkFocus.copyWith(
          id: 'template_evening',
          name: 'Evening focus',
          startTime: const TimeOfDayValue(hour: 18, minute: 0),
          endTime: const TimeOfDayValue(hour: 22, minute: 0),
          isPreSeeded: false,
        );
        (backupPayload['ruleTemplates'] as List).add(savedRule.toJson());
        final backup = BackupCodec.encode(backupPayload);
        mockPlatform.backupPicker = Completer<String?>();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        await openSettingsCategory(tester, 'settings-category-backup-data');

        final importButton = find.byKey(const ValueKey('settings-import'));
        await tester.ensureVisible(importButton);
        await tester.tap(importButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Importing backup…'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.byType(ImportRulesScreen), findsNothing);

        mockPlatform.backupPicker!.complete(backup);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Choose what to restore'), findsOneWidget);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('SAVED RULES'),
          ),
          findsOneWidget,
        );
        expect(find.text('Evening focus'), findsOneWidget);
        for (final icon in [
          Icons.bookmark_outline_rounded,
          Icons.tune_rounded,
          Icons.history_rounded,
          Icons.insights_rounded,
        ]) {
          expect(find.byIcon(icon), findsWidgets, reason: '$icon');
        }
        await tester.ensureVisible(find.text('Evening focus'));
        final lockIcon = find.byIcon(Icons.lock_outline).first;
        final checkbox = find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Checkbox),
            )
            .first;
        expect(
          tester.getCenter(lockIcon).dx,
          closeTo(tester.getCenter(checkbox).dx, 1),
        );
        final expectedSurface = scenario.mode == ThemeMode.dark
            ? AppTheme.darkSurfaceContainerLow
            : AppTheme.lightSurfaceContainerLow;
        expect(
          tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
          expectedSurface,
        );
        final heading = tester.widget<Text>(find.text('RULES APPS'));
        final app = tester.widget<Text>(find.text('Slack'));
        expect(heading.style?.fontSize, app.style?.fontSize);
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text('Slack'),
              matching: find.byType(CheckboxListTile),
            ),
            matching: find.byType(ImportAppIcon),
          ),
          findsOneWidget,
        );
        expect(find.text('com.slack'), findsNothing);
        expect(find.text('RULES BEHAVIOR'), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('RULES BEHAVIOR')).style?.fontWeight,
          FontWeight.w700,
        );
        final settings = tester.widget<Text>(find.text('RESTORE SETTINGS'));
        expect(settings.style, heading.style);
        await tester.ensureVisible(find.text('RESTORE SETTINGS'));
        await tester.tap(find.text('RESTORE SETTINGS'));
        await tester.ensureVisible(find.text('Replace'));
        await tester.tap(find.text('Replace'));
        await tester.ensureVisible(find.text('Review import'));
        final reviewButton = find.ancestor(
          of: find.text('Review import'),
          matching: find.byType(FilledButton),
        );
        final expectedRight =
            scenario.size.width / 2 +
            (scenario.size.width < 640 ? scenario.size.width : 640) / 2 -
            24;
        expect(tester.getRect(reviewButton).right, closeTo(expectedRight, 1));
        await tester.tap(find.text('Review import'));
        await tester.pumpAndSettle();
        expect(find.text('Review restore'), findsOneWidget);
        expect(find.byType(BottomSheet), findsOneWidget);
        await tester.ensureVisible(find.text('Back'));
        await tester.tap(find.text('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Choose what to restore'), findsOneWidget);
        expect(
          tester
              .widget<CheckboxListTile>(
                find.ancestor(
                  of: find.text('RESTORE SETTINGS'),
                  matching: find.byType(CheckboxListTile),
                ),
              )
              .value,
          isTrue,
        );
        expect(
          tester
              .widget<RadioGroup<BackupDataMode>>(
                find.byType(RadioGroup<BackupDataMode>),
              )
              .groupValue,
          BackupDataMode.replace,
        );
        await tester.ensureVisible(find.text('RESTORE SETTINGS'));
        await tester.tap(find.text('RESTORE SETTINGS'));
        await tester.ensureVisible(find.text('Merge'));
        await tester.tap(find.text('Merge'));
        await tester.ensureVisible(find.text('Review import'));
        await tester.tap(find.text('Review import'));
        await tester.pumpAndSettle();
        expect(find.text('Review restore'), findsOneWidget);
        for (final label in [
          'SAVED RULES',
          'RULES APP',
          'ACTIVITY',
          'ACTIVITY APPS',
          'INSIGHTS APPS',
        ]) {
          expect(find.byKey(ValueKey('import-review-$label')), findsOneWidget);
        }
        final savedSection = find.byKey(
          const ValueKey('import-review-SAVED RULES'),
        );
        final rulesSection = find.byKey(
          const ValueKey('import-review-RULES APP'),
        );
        expect(
          find.descendant(
            of: rulesSection,
            matching: find.byType(ImportAppIcon),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: rulesSection,
                  matching: find.text('Mode: Merge.'),
                ),
              )
              .style
              ?.fontSize,
          tester
              .widget<Text>(
                find.descendant(of: rulesSection, matching: find.text('Slack')),
              )
              .style
              ?.fontSize,
        );
        final activitySection = find.byKey(
          const ValueKey('import-review-ACTIVITY'),
        );
        expect(
          tester
              .getTopLeft(
                find.descendant(
                  of: savedSection,
                  matching: find.text('SAVED RULES'),
                ),
              )
              .dy,
          lessThan(
            tester
                .getTopLeft(
                  find.descendant(
                    of: rulesSection,
                    matching: find.text('RULES APP'),
                  ),
                )
                .dy,
          ),
        );
        expect(
          tester
              .getTopLeft(
                find.descendant(
                  of: rulesSection,
                  matching: find.text('RULES APP'),
                ),
              )
              .dy,
          lessThan(
            tester
                .getTopLeft(
                  find.descendant(
                    of: activitySection,
                    matching: find.text('ACTIVITY'),
                  ),
                )
                .dy,
          ),
        );
        final savedContents = find.descendant(
          of: savedSection,
          matching: find.textContaining('Evening focus'),
        );
        expect(savedContents, findsOneWidget);
        expect(
          find.descendant(
            of: find.ancestor(
              of: savedContents,
              matching: find.byType(ImportDetailRow),
            ),
            matching: find.byIcon(Icons.bookmark_border_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: savedSection,
            matching: find.text('Merge, conflicts skipped.'),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(savedSection);
        await tester.tap(
          find.descendant(of: savedSection, matching: find.text('SAVED RULES')),
        );
        await tester.pumpAndSettle();
        expect(savedContents, findsNothing);
        await tester.tap(
          find.descendant(of: savedSection, matching: find.text('SAVED RULES')),
        );
        await tester.pumpAndSettle();
        expect(savedContents, findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('import-review-ACTIVITY APPS')),
            matching: find.text('None selected.'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('import-review-INSIGHTS APPS')),
            matching: find.text('None selected.'),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
          expectedSurface,
        );
        final restoreButton = find.ancestor(
          of: find.text('Restore selected'),
          matching: find.byType(FilledButton),
        );
        await tester.ensureVisible(restoreButton);
        expect(tester.getRect(restoreButton).right, closeTo(expectedRight, 1));
        await tester.tap(find.text('Restore selected'));
        await tester.pumpAndSettle();
        expect(find.text('Importing backup…'), findsNothing);
        expect(find.text('Import complete'), findsOneWidget);
        expect(
          repository.ruleTemplates.any(
            (template) => template.id == savedRule.id,
          ),
          isTrue,
        );
        expect(
          find.byKey(const ValueKey('import-summary-imported')),
          findsOneWidget,
        );
        expect(find.text('Backup file restored successfully!'), findsNothing);

        // Sections start expanded; the chevron collapses them.
        final importedSection = find.byKey(
          const ValueKey('import-summary-imported'),
        );
        const firstApp = 'Slack';
        expect(
          find.descendant(of: importedSection, matching: find.text(firstApp)),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(of: importedSection, matching: find.text('Imported')),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.descendant(of: importedSection, matching: find.text(firstApp)),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey('import-summary-done')));
        await flushFontsAndSettle(tester);
        expect(find.text('Import complete'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scenario in [
    (
      name: 'light phone',
      size: const Size(390, 4000),
      mode: ThemeMode.light,
      tablet: false,
    ),
    (
      name: 'dark phone',
      size: const Size(390, 4000),
      mode: ThemeMode.dark,
      tablet: false,
    ),
    (
      name: 'light tablet',
      size: const Size(1024, 3000),
      mode: ThemeMode.light,
      tablet: true,
    ),
    (
      name: 'dark tablet',
      size: const Size(1024, 3000),
      mode: ThemeMode.dark,
      tablet: true,
    ),
  ]) {
    testWidgets(
      'Settings follows the new design and hides tablet-only items on phone (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        Future<void> returnToHubIfPhone() async {
          if (!scenario.tablet) {
            await tester.tap(
              find.byKey(const ValueKey('settings-subpage-back')),
            );
            await flushFontsAndSettle(tester);
          }
        }

        // Hub / left-pane structure: Focus Shield & all 5 categories always visible.
        expect(find.text('Manage Notification Access'), findsOneWidget);
        expect(find.textContaining('Focus Shield'), findsOneWidget);
        expect(
          find.text('Engine health, security & preferences'),
          findsNothing,
        );
        for (final categoryKey in const [
          'settings-category-saved-rules',
          'settings-category-notifications',
          'settings-category-backup-data',
          'settings-category-privacy',
          'settings-category-about',
        ]) {
          expect(find.byKey(ValueKey(categoryKey)), findsOneWidget);
        }
        expect(
          find.text('ENGINE & BACKGROUND SERVICES'),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('settings-version-footer')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('settings-detail-savedRules')),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        if (!scenario.tablet) {
          expect(find.text('Check for updates'), findsNothing);
          expect(
            find.text('100% On-Device · Zero Telemetry · Offline Engine'),
            findsNothing,
          );
        }

        // Saved Rules
        await openSettingsCategory(tester, 'settings-category-saved-rules');
        expect(find.text('SAVED RULES'), findsOneWidget);
        expect(
          find.textContaining('Focus Shield'),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        await returnToHubIfPhone();

        // Notifications & Behavior
        await openSettingsCategory(tester, 'settings-category-notifications');
        expect(find.text('TRIAGE & AUTOMATION PREFERENCES'), findsOneWidget);
        expect(find.text('Keep Unmanaged Apps Untouched'), findsOneWidget);
        expect(find.text('24-Hour Time Format'), findsOneWidget);
        expect(find.text('Allow Priority Phone Calls'), findsNothing);
        expect(
          find.text('Standard Rule Profile'),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        expect(find.text('CATCH-UP DIGEST'), findsNothing);
        final before = repository.unmanagedAppsUntouched;
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('toggle-unmanaged')),
            matching: find.byType(StitchSwitch),
          ),
        );
        await flushFontsAndSettle(tester);
        expect(repository.unmanagedAppsUntouched, !before);
        await returnToHubIfPhone();

        // Backup & Data
        await openSettingsCategory(tester, 'settings-category-backup-data');
        expect(find.text('RULES BACKUP & PORTABILITY'), findsOneWidget);
        for (final label in const [
          'DANGER ZONE',
          'Export Rules Backup',
          'Import Rules Backup',
        ]) {
          expect(
            find.text(label),
            scenario.tablet ? findsWidgets : findsNothing,
            reason: label,
          );
        }
        expect(
          find.text('Export Rules'),
          scenario.tablet ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Import Rules'),
          scenario.tablet ? findsNothing : findsOneWidget,
        );
        await returnToHubIfPhone();

        // Privacy & Security
        await openSettingsCategory(tester, 'settings-category-privacy');
        expect(find.text('ON-DEVICE INTEGRITY & STORAGE'), findsOneWidget);
        expect(find.text('Zero Telemetry Guarantee'), findsOneWidget);
        expect(
          find.text('View Security & Privacy Audit Report'),
          findsOneWidget,
        );
        await tester.tap(find.text('View Security & Privacy Audit Report'));
        await flushFontsAndSettle(tester);
        expect(find.textContaining('Detection cannot catch everything.'), findsOneWidget);
        expect(find.textContaining('Existing Activity and imported backups'), findsOneWidget);
        await tester.ensureVisible(find.text('Close Audit'));
        await tester.tap(find.text('Close Audit'));
        await flushFontsAndSettle(tester);
        expect(find.text('0.00 B'), findsNothing);
        expect(
          find.text(
            scenario.tablet ? 'Encrypted Local Storage' : 'Encrypted Locally',
          ),
          findsOneWidget,
        );
        expect(
          find.text('No internet permission or telemetry in Notiflow.'),
          findsOneWidget,
        );
        expect(
          find.text('Android Keystore'),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        await returnToHubIfPhone();

        // About & Updates
        await openSettingsCategory(tester, 'settings-category-about');
        expect(
          find.byKey(const ValueKey('settings-whats-new')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('settings-rate-app')), findsOneWidget);
        expect(find.byKey(const ValueKey('settings-licenses')), findsOneWidget);
        expect(
          find.text('DIAGNOSTICS & SYSTEM METRICS'),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Licenses'),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('settings-check-updates')),
          scenario.tablet ? findsOneWidget : findsNothing,
        );
        if (!scenario.tablet) {
          expect(find.text('Check for updates'), findsNothing);
          expect(
            find.byKey(const ValueKey('settings-version-footer')),
            findsOneWidget,
          );
          expect(
            find.text('100% On-Device · Zero Telemetry · Offline Engine'),
            findsOneWidget,
          );
          final footer = tester.widget<InkWell>(
            find.byKey(const ValueKey('settings-version-footer')),
          );
          expect(footer.onTap, isNotNull);
        }
        await returnToHubIfPhone();
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scenario in [
    (size: const Size(360, 800), mode: ThemeMode.light),
    (size: const Size(360, 800), mode: ThemeMode.dark),
    (size: const Size(800, 1200), mode: ThemeMode.light),
    (size: const Size(800, 1200), mode: ThemeMode.dark),
    (size: const Size(1024, 1100), mode: ThemeMode.light),
    (size: const Size(1024, 1100), mode: ThemeMode.dark),
  ]) {
    testWidgets('Privacy cards adapt to $scenario with enlarged text', (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: scenario.mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
            ),
            child: child!,
          ),
          home: SettingsScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      final privacyCategory = find.byKey(
        const ValueKey('settings-category-privacy'),
      );
      await tester.ensureVisible(privacyCategory);
      await tester.pumpAndSettle();
      await tester.tap(privacyCategory);
      await flushFontsAndSettle(tester);
      for (final key in [
        'settings-sensitive-content-card',
        'settings-activity-retention-card',
        'settings-backup-privacy-card',
      ]) {
        final card = find.byKey(ValueKey(key));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        expect(card, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Sensitive content'), findsOneWidget);
      expect(find.text('Activity retention'), findsOneWidget);
      expect(find.text('Backup privacy'), findsOneWidget);
      expect(find.textContaining('Detected sensitive content is hidden'), findsOneWidget);
      expect(find.textContaining('Backup files are not encrypted'), findsOneWidget);
    });
  }

  for (final size in [const Size(390, 844), const Size(1024, 1100)]) {
    testWidgets('Privacy cards open all Activity from settings at $size', (
      tester,
    ) async {
      mockEmptyActivityBridge();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final shellKey = GlobalKey<MainNavigationShellState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(
            key: shellKey,
            repository: repository,
            initialIndex: MainNavigationShell.settingsTab,
          ),
        ),
      );
      await flushFontsAndSettle(tester);
      shellKey.currentState!.openWhatsNewDestination(WhatsNewDestination.history);
      await flushFontsAndSettle(tester);
      expect(find.byKey(const ValueKey('history-manage-apps-fab')), findsOneWidget);
      shellKey.currentState!.switchTab(MainNavigationShell.settingsTab);
      await flushFontsAndSettle(tester);
      await openSettingsCategory(tester, 'settings-category-privacy');
      final openActivity = find.byKey(const ValueKey('settings-open-activity'));
      await tester.ensureVisible(openActivity);
      await tester.tap(openActivity);
      await flushFontsAndSettle(tester);
      expect(find.byType(ActivityScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('history-manage-apps-fab')), findsNothing);
      expect(find.text('Clear Log'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 4000), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 4000), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 3000), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 3000), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Settings catch-up digest toggle asks for notification permission (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        var enabled = false;
        var permission = false;
        final calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call.method);
              switch (call.method) {
                case 'getDigestSettings':
                  return {'enabled': enabled, 'permissionGranted': permission};
                case 'setDigestEnabled':
                  enabled = (call.arguments as Map)['enabled'] as bool;
                  return null;
                case 'requestNotificationPermission':
                  return permission;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        await openSettingsCategory(tester, 'settings-category-notifications');

        expect(find.text('CATCH-UP DIGEST'), findsOneWidget);
        expect(find.text('Daily Catch-up Summary'), findsOneWidget);
        expect(find.text('NEEDS PERMISSION'), findsNothing);

        final toggle = find.descendant(
          of: find.byKey(const ValueKey('toggle-digest')),
          matching: find.byType(StitchSwitch),
        );
        await tester.tap(toggle);
        await flushFontsAndSettle(tester);
        expect(enabled, isTrue);
        expect(calls, contains('requestNotificationPermission'));
        expect(find.text('NEEDS PERMISSION'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-digest-allow')),
          findsOneWidget,
        );

        permission = true;
        await tester.tap(find.byKey(const ValueKey('settings-digest-allow')));
        await flushFontsAndSettle(tester);
        expect(find.text('ALLOWED'), findsNothing);
        expect(
          find.byKey(const ValueKey('settings-digest-allow')),
          findsNothing,
        );

        calls.clear();
        await tester.tap(toggle);
        await flushFontsAndSettle(tester);
        expect(enabled, isFalse);
        expect(calls, isNot(contains('requestNotificationPermission')));
        expect(find.text('ALLOWED'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  Future<void> pickTimeInDialog(
    WidgetTester tester, {
    required int hour24,
    required int minute,
  }) async {
    final inputModeBtn = find.byIcon(Icons.keyboard_outlined);
    expect(inputModeBtn, findsOneWidget);
    await tester.tap(inputModeBtn);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    await tester.enterText(fields.at(0), hour12.toString());
    await tester.enterText(fields.at(1), minute.toString().padLeft(2, '0'));
    await tester.pump();
    await tester.tap(find.text(hour24 >= 12 ? 'PM' : 'AM'));
    await tester.pump();
    await tester.tap(find.text('OK'));
  }

  Finder notificationsHubAttentionDot() => find.descendant(
    of: find.byKey(const ValueKey('settings-category-notifications')),
    matching: find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).shape == BoxShape.circle &&
          w.constraints?.maxWidth == 8 &&
          w.constraints?.maxHeight == 8,
    ),
  );

  for (final scenario in [
    (name: 'light phone', size: const Size(390, 844), mode: ThemeMode.light),
    (name: 'dark phone', size: const Size(390, 844), mode: ThemeMode.dark),
    (name: 'light tablet', size: const Size(1024, 1100), mode: ThemeMode.light),
    (name: 'dark tablet', size: const Size(1024, 1100), mode: ThemeMode.dark),
  ]) {
    testWidgets(
      'Daily Catch-up Summary customizable times, 24h toggle, 1h validation, and Hub subtitle (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var digestEnabled = true;
        var morningMinutes = 420;
        var eveningMinutes = 1140;
        final setDigestTimesCalls = <Map<String, int>>[];

        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getDigestSettings':
              return {
                'enabled': digestEnabled,
                'permissionGranted': true,
                'morningMinutes': morningMinutes,
                'eveningMinutes': eveningMinutes,
                'weeklyInsightsEnabled': true,
              };
            case 'setDigestEnabled':
              digestEnabled = (call.arguments as Map)['enabled'] as bool;
              return null;
            case 'setDigestTimes':
              final args = Map<String, dynamic>.from(call.arguments as Map);
              morningMinutes = (args['morningMinutes'] as num).toInt();
              eveningMinutes = (args['eveningMinutes'] as num).toInt();
              setDigestTimesCalls.add({
                'morningMinutes': morningMinutes,
                'eveningMinutes': eveningMinutes,
              });
              return null;
            case 'getInsights':
              return jsonEncode({
                'enabled': true,
                'buckets': [],
                'coverage': [],
              });
            case 'getAppVersion':
              return {'version': '1.6.3', 'buildNumber': '13'};
          }
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          AppToast.hide();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('settings-category-notifications')),
            matching: find.text(
              'Summaries at 7:00 AM & 7:00 PM · Weekly Insights · Triage',
            ),
          ),
          findsOneWidget,
        );

        await openSettingsCategory(tester, 'settings-category-notifications');

        final morningCard = find.byKey(
          const ValueKey('settings-digest-morning-time'),
        );
        final eveningCard = find.byKey(
          const ValueKey('settings-digest-evening-time'),
        );
        final digestCard = find.byKey(const ValueKey('settings-digest-card'));
        final digestToggle = find.byKey(const ValueKey('toggle-digest'));
        final digestReset = find.byKey(const ValueKey('settings-digest-reset'));
        expect(
          find.byKey(const ValueKey('settings-digest-morning-reset')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('settings-digest-evening-reset')),
          findsNothing,
        );
        await tester.scrollUntilVisible(
          morningCard,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(morningCard);
        await tester.pumpAndSettle();
        expect(digestReset, findsOneWidget);
        expect(
          find.descendant(of: digestCard, matching: digestReset),
          findsOneWidget,
        );
        expect(
          find.descendant(of: digestToggle, matching: digestReset),
          findsOneWidget,
        );
        expect(
          tester.getRect(digestReset).right,
          closeTo(
            tester
                .getRect(
                  find.descendant(
                    of: digestToggle,
                    matching: find.byType(StitchSwitch),
                  ),
                )
                .right,
            1,
          ),
        );
        expect(
          tester.getRect(digestReset).bottom,
          lessThan(
            tester
                .getRect(
                  find.descendant(
                    of: digestToggle,
                    matching: find.byType(StitchSwitch),
                  ),
                )
                .top,
          ),
        );
        expect(
          tester.getRect(digestReset).center.dy,
          closeTo(
            tester.getRect(find.text('Daily Catch-up Summary')).center.dy,
            12,
          ),
        );
        expect(tester.widget<IconButton>(digestReset).onPressed, isNull);

        expect(
          find.descendant(of: morningCard, matching: find.text('7:00 AM')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: morningCard, matching: find.text('Morning')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: morningCard,
            matching: find.text('7:00 PM \u2013 7:00 AM'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: eveningCard, matching: find.text('7:00 PM')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: eveningCard, matching: find.text('Evening')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: eveningCard,
            matching: find.text('7:00 AM \u2013 7:00 PM'),
          ),
          findsOneWidget,
        );

        // Toggle 24-hour format ON and verify morning/evening cards update.
        final toggle24h = find.byKey(const ValueKey('toggle-24h'));
        await tester.scrollUntilVisible(
          toggle24h,
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(toggle24h);
        await tester.tap(
          find.descendant(of: toggle24h, matching: find.byType(StitchSwitch)),
        );
        await flushFontsAndSettle(tester);

        await tester.scrollUntilVisible(
          morningCard,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(morningCard);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: morningCard, matching: find.text('07:00')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: morningCard,
            matching: find.text('19:00 \u2013 07:00'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: eveningCard, matching: find.text('19:00')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: eveningCard,
            matching: find.text('07:00 \u2013 19:00'),
          ),
          findsOneWidget,
        );

        // Restore 12-hour format before picking in AM/PM mode.
        await tester.scrollUntilVisible(
          toggle24h,
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(toggle24h);
        await tester.tap(
          find.descendant(of: toggle24h, matching: find.byType(StitchSwitch)),
        );
        await flushFontsAndSettle(tester);

        // Pick new valid Morning time (8:30 AM = 510 minutes).
        await tester.scrollUntilVisible(
          morningCard,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(morningCard);
        await tester.pumpAndSettle();
        await tester.tap(morningCard);
        await tester.pumpAndSettle();
        await pickTimeInDialog(tester, hour24: 8, minute: 30);
        await flushFontsAndSettle(tester);

        expect(setDigestTimesCalls, [
          {'morningMinutes': 510, 'eveningMinutes': 1140},
        ]);
        expect(
          find.descendant(of: morningCard, matching: find.text('8:30 AM')),
          findsOneWidget,
        );

        // Pick new valid Evening time (9:00 PM = 1260 minutes).
        await tester.ensureVisible(eveningCard);
        await tester.tap(eveningCard);
        await tester.pumpAndSettle();
        await pickTimeInDialog(tester, hour24: 21, minute: 0);
        await flushFontsAndSettle(tester);

        expect(setDigestTimesCalls, [
          {'morningMinutes': 510, 'eveningMinutes': 1140},
          {'morningMinutes': 510, 'eveningMinutes': 1260},
        ]);
        expect(
          find.descendant(of: eveningCard, matching: find.text('9:00 PM')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: eveningCard, matching: find.text('Evening')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: morningCard,
            matching: find.text('9:00 PM \u2013 8:30 AM'),
          ),
          findsOneWidget,
        );

        // Verify labels and period hints follow each selected time even when
        // the earlier slot falls in the evening and the later slot in morning.
        await tester.tap(morningCard);
        await tester.pumpAndSettle();
        await pickTimeInDialog(tester, hour24: 18, minute: 0);
        await flushFontsAndSettle(tester);
        expect(
          find.descendant(of: morningCard, matching: find.text('Evening')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: morningCard, matching: find.text('Morning')),
          findsNothing,
        );
        await tester.tap(eveningCard);
        await tester.pumpAndSettle();
        await pickTimeInDialog(tester, hour24: 7, minute: 0);
        await flushFontsAndSettle(tester);
        expect(
          find.descendant(
            of: morningCard,
            matching: find.text('7:00 AM \u2013 6:00 PM'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: eveningCard, matching: find.text('Morning')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: eveningCard,
            matching: find.text('6:00 PM \u2013 7:00 AM'),
          ),
          findsOneWidget,
        );

        await tester.tap(morningCard);
        await tester.pumpAndSettle();
        await pickTimeInDialog(tester, hour24: 8, minute: 30);
        await flushFontsAndSettle(tester);
        expect(
          find.descendant(of: morningCard, matching: find.text('Morning')),
          findsOneWidget,
        );
        await tester.tap(eveningCard);
        await tester.pumpAndSettle();
        await pickTimeInDialog(tester, hour24: 21, minute: 0);
        await flushFontsAndSettle(tester);

        // Pick a Morning time < 60 minutes from Evening (8:30 PM -> 30 min diff).
        await tester.ensureVisible(morningCard);
        await tester.tap(morningCard);
        await tester.pumpAndSettle();
        await pickTimeInDialog(tester, hour24: 20, minute: 30);
        await pumpFor(tester, const Duration(milliseconds: 400));

        expect(setDigestTimesCalls, hasLength(6));
        expect(
          find.text('Choose times at least 1 hour apart.'),
          findsOneWidget,
        );
        await pumpFor(tester, const Duration(seconds: 5));

        // Verify live Hub subtitle reflects updated Morning & Evening times.
        final backBtn = find.byKey(const ValueKey('settings-subpage-back'));
        final isPhone = backBtn.evaluate().isNotEmpty;
        if (isPhone) {
          await tester.tap(backBtn);
          await flushFontsAndSettle(tester);
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('settings-category-notifications')),
            matching: find.text(
              'Summaries at 8:30 AM & 9:00 PM · Weekly Insights · Triage',
            ),
          ),
          findsOneWidget,
        );

        if (isPhone) {
          await openSettingsCategory(tester, 'settings-category-notifications');
        }
        await tester.ensureVisible(digestReset);
        expect(tester.widget<IconButton>(digestReset).onPressed, isNotNull);
        await tester.tap(digestReset);
        await flushFontsAndSettle(tester);
        expect(
          find.descendant(of: morningCard, matching: find.text('7:00 AM')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: eveningCard, matching: find.text('7:00 PM')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: morningCard,
            matching: find.text('7:00 PM \u2013 7:00 AM'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: eveningCard,
            matching: find.text('7:00 AM \u2013 7:00 PM'),
          ),
          findsOneWidget,
        );
        expect(setDigestTimesCalls, hasLength(7));
        expect(tester.widget<IconButton>(digestReset).onPressed, isNull);

        if (isPhone) {
          await tester.tap(backBtn);
          await flushFontsAndSettle(tester);
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('settings-category-notifications')),
            matching: find.text(
              'Summaries at 7:00 AM & 7:00 PM · Weekly Insights · Triage',
            ),
          ),
          findsOneWidget,
        );

        // Toggle Daily Catch-up Summary OFF: cards hide and Hub subtitle updates.
        if (isPhone) {
          await openSettingsCategory(tester, 'settings-category-notifications');
        }
        await tester.scrollUntilVisible(
          digestToggle,
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(digestToggle);
        await tester.tap(
          find.descendant(
            of: digestToggle,
            matching: find.byType(StitchSwitch),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(morningCard, findsNothing);
        expect(eveningCard, findsNothing);

        if (isPhone) {
          await tester.tap(backBtn);
          await flushFontsAndSettle(tester);
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('settings-category-notifications')),
            matching: find.text(
              'Daily summaries off · Weekly Insights · Triage',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Sunday Insights Summary toggle, shared permission state, Collect Insights gating, and Hub dot (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var digestEnabled = false;
        var weeklyEnabled = false;
        var insightsEnabled = true;
        var permissionGranted = false;
        final weeklyCalls = <bool>[];
        var permissionRequests = 0;

        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getDigestSettings':
              return {
                'enabled': digestEnabled,
                'permissionGranted': permissionGranted,
                'morningMinutes': 420,
                'eveningMinutes': 1140,
                'weeklyInsightsEnabled': weeklyEnabled,
              };
            case 'setDigestEnabled':
              digestEnabled = (call.arguments as Map)['enabled'] as bool;
              return null;
            case 'setWeeklyInsightsEnabled':
              weeklyEnabled = (call.arguments as Map)['enabled'] as bool;
              weeklyCalls.add(weeklyEnabled);
              return null;
            case 'requestNotificationPermission':
              permissionRequests++;
              return permissionGranted;
            case 'getInsights':
              return jsonEncode({
                'enabled': insightsEnabled,
                'buckets': [],
                'coverage': [],
              });
            case 'setInsightsEnabled':
              insightsEnabled = (call.arguments as Map)['enabled'] as bool;
              return null;
            case 'getAppVersion':
              return {'version': '1.6.3', 'buildNumber': '13'};
          }
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        // Both summaries off -> no attention dot, disabled Hub subtitle.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('settings-category-notifications')),
            matching: find.text(
              'Daily summaries off · Weekly Insights · Triage',
            ),
          ),
          findsOneWidget,
        );
        expect(notificationsHubAttentionDot(), findsNothing);

        await openSettingsCategory(tester, 'settings-category-notifications');

        final weeklyRow = find.byKey(
          const ValueKey('toggle-weekly-insights-notify'),
        );
        final insightsRow = find.byKey(const ValueKey('insights-collection'));
        final digestRow = find.byKey(const ValueKey('toggle-digest'));

        Future<void> tapSwitch(Finder row) async {
          final toggle = find.descendant(
            of: row,
            matching: find.byType(StitchSwitch),
          );
          await Scrollable.ensureVisible(
            tester.element(toggle),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          expect(toggle.hitTestable(), findsOneWidget);
          await tester.tap(toggle);
        }

        await tester.scrollUntilVisible(
          weeklyRow,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(weeklyRow);
        await tester.pumpAndSettle();

        expect(find.text('Sunday Insights Summary'), findsOneWidget);
        expect(find.text('NEEDS PERMISSION'), findsNothing);
        expect(
          find.byKey(const ValueKey('settings-digest-allow')),
          findsNothing,
        );

        // Turn Sunday Insights Summary ON while permission is missing.
        await tapSwitch(weeklyRow);
        await flushFontsAndSettle(tester);

        expect(weeklyCalls, [true]);
        expect(permissionRequests, 1);
        expect(
          find.descendant(
            of: weeklyRow,
            matching: find.text('NEEDS PERMISSION'),
          ),
          findsOneWidget,
        );
        expect(find.text('NEEDS PERMISSION'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-digest-allow')),
          findsOneWidget,
        );

        // Verify Hub attention dot is shown when Sunday Insights Summary lacks permission.
        final backBtn = find.byKey(const ValueKey('settings-subpage-back'));
        final isPhone = backBtn.evaluate().isNotEmpty;
        if (isPhone) {
          await tester.tap(backBtn);
          await flushFontsAndSettle(tester);
          expect(notificationsHubAttentionDot(), findsOneWidget);
          await openSettingsCategory(tester, 'settings-category-notifications');
        } else {
          expect(notificationsHubAttentionDot(), findsOneWidget);
        }

        // Enable Daily Catch-up Summary too -> still only ONE NEEDS PERMISSION and ONE Allow row.
        await tester.scrollUntilVisible(
          digestRow,
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(digestRow);
        await tapSwitch(digestRow);
        await flushFontsAndSettle(tester);

        expect(find.text('NEEDS PERMISSION'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-digest-allow')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: weeklyRow,
            matching: find.text('NEEDS PERMISSION'),
          ),
          findsNothing,
        );

        // Turn Daily Catch-up Summary back OFF.
        await tapSwitch(digestRow);
        await flushFontsAndSettle(tester);

        // Turn Collect Insights OFF -> dims/disables Sunday Insights Summary and clears Hub dot.
        await tester.scrollUntilVisible(
          insightsRow,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(insightsRow);
        await tapSwitch(insightsRow);
        await flushFontsAndSettle(tester);

        expect(insightsEnabled, isFalse);
        final weeklyOpacity = tester.widget<Opacity>(
          find.ancestor(of: weeklyRow, matching: find.byType(Opacity)).first,
        );
        final weeklyAbsorb = tester.widget<AbsorbPointer>(
          find
              .ancestor(of: weeklyRow, matching: find.byType(AbsorbPointer))
              .first,
        );
        expect(weeklyOpacity.opacity, 0.5);
        expect(weeklyAbsorb.absorbing, isTrue);
        expect(
          find.text('Turn on Collect Insights to receive weekly summaries.'),
          findsOneWidget,
        );
        expect(find.text('NEEDS PERMISSION'), findsNothing);
        expect(
          find.byKey(const ValueKey('settings-digest-allow')),
          findsNothing,
        );

        if (isPhone) {
          await tester.tap(backBtn);
          await flushFontsAndSettle(tester);
          expect(notificationsHubAttentionDot(), findsNothing);
          await openSettingsCategory(tester, 'settings-category-notifications');
          await tester.scrollUntilVisible(
            insightsRow,
            200,
            scrollable: find.byType(Scrollable).last,
          );
        } else {
          expect(notificationsHubAttentionDot(), findsNothing);
        }

        // Turn Collect Insights back ON, then grant permission via Allow row under Weekly Insights.
        await tester.ensureVisible(insightsRow);
        await tapSwitch(insightsRow);
        await flushFontsAndSettle(tester);

        final allowBtn = find.byKey(const ValueKey('settings-digest-allow'));
        await tester.scrollUntilVisible(
          allowBtn,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await Scrollable.ensureVisible(
          tester.element(allowBtn),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        permissionGranted = true;
        await tester.tap(allowBtn);
        await flushFontsAndSettle(tester);

        expect(
          find.descendant(of: weeklyRow, matching: find.text('ALLOWED')),
          findsNothing,
        );
        expect(find.text('ALLOWED'), findsNothing);
        expect(find.text('NEEDS PERMISSION'), findsNothing);
        expect(allowBtn, findsNothing);
        if (isPhone) {
          await tester.tap(backBtn);
          await flushFontsAndSettle(tester);
        }
        expect(notificationsHubAttentionDot(), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Notifications & Behavior renders without overflow at 1.3x text scale (${scenario.name})',
      (WidgetTester tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1.0;
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var digestEnabled = true;

        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getDigestSettings':
              return {
                'enabled': digestEnabled,
                'permissionGranted': false,
                'morningMinutes': 420,
                'eveningMinutes': 1140,
                'weeklyInsightsEnabled': true,
              };
            case 'setDigestEnabled':
              digestEnabled = (call.arguments as Map)['enabled'] as bool;
              return null;
            case 'getInsights':
              return jsonEncode({
                'enabled': true,
                'buckets': [],
                'coverage': [],
              });
            case 'getAppVersion':
              return {'version': '1.6.3', 'buildNumber': '13'};
          }
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        await openSettingsCategory(tester, 'settings-category-notifications');
        expect(
          find.byKey(const ValueKey('settings-digest-morning-time')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('settings-digest-evening-time')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('toggle-weekly-insights-notify')),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(
          find.byKey(const ValueKey('toggle-weekly-insights-notify')),
          findsOneWidget,
        );

        // Also check 1.3x text scale when Catch-up Digest is OFF and Allow appears under Weekly Insights.
        final digestToggle = find.byKey(const ValueKey('toggle-digest'));
        await tester.scrollUntilVisible(
          digestToggle,
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(
          find.descendant(
            of: digestToggle,
            matching: find.byType(StitchSwitch),
          ),
        );
        await flushFontsAndSettle(tester);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('settings-digest-allow')),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(
          find.byKey(const ValueKey('settings-digest-allow')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  group('MainNavigationShell Insights deep-linking', () {
    testWidgets(
      'Cold start with pending Insights open switches to Dashboard, pushes InsightsScreen once, and pops cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        SharedPreferences.setMockInitialValues({
          whatsNewSeenVersionKey: '1.6.3',
        });

        const bridge = MethodChannel('com.notificationhandler/bridge');
        const updates = MethodChannel('com.notificationhandler/app_updates');
        const states = MethodChannel(
          'com.notificationhandler/app_update_states',
        );
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var pendingInsights = true;
        final now = DateTime.now();

        messenger.setMockMethodCallHandler(bridge, (call) async {
          switch (call.method) {
            case 'getAppVersion':
              return {'version': '1.6.3', 'buildNumber': '13'};
            case 'requestNotificationPermissionOnStartup':
              return true;
            case 'consumePendingDigestOpen':
              return false;
            case 'consumePendingInsightsOpen':
              final pending = pendingInsights;
              pendingInsights = false;
              return pending;
            case 'getInsights':
              return jsonEncode({
                'enabled': true,
                'coverage': [
                  {
                    'startMs': now
                        .subtract(const Duration(days: 8))
                        .millisecondsSinceEpoch,
                  },
                ],
                'buckets': [
                  {
                    'packageName': 'com.chat',
                    'appName': 'Chat',
                    'hourMs': now
                        .subtract(const Duration(hours: 1))
                        .millisecondsSinceEpoch,
                    'allowed': 1,
                    'silenced': 2,
                  },
                ],
              });
          }
          return null;
        });
        messenger.setMockMethodCallHandler(updates, (_) async => null);
        messenger.setMockMethodCallHandler(states, (_) async => null);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(bridge, null);
          messenger.setMockMethodCallHandler(updates, null);
          messenger.setMockMethodCallHandler(states, null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MainNavigationShell(
              repository: repository,
              initialIndex: MainNavigationShell.settingsTab,
            ),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.byType(InsightsScreen), findsOneWidget);
        expect(find.text('Weekly Insights'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await flushFontsAndSettle(tester);

        expect(find.byType(InsightsScreen), findsNothing);
        expect(
          find.byKey(const ValueKey('dashboard-insights')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Live openInsights MethodChannel callback switches to Dashboard and avoids duplicate pushes when already open',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        SharedPreferences.setMockInitialValues({
          whatsNewSeenVersionKey: '1.6.3',
        });

        const bridge = MethodChannel('com.notificationhandler/bridge');
        const updates = MethodChannel('com.notificationhandler/app_updates');
        const states = MethodChannel(
          'com.notificationhandler/app_update_states',
        );
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var pendingInsights = false;
        final now = DateTime.now();

        messenger.setMockMethodCallHandler(bridge, (call) async {
          switch (call.method) {
            case 'getAppVersion':
              return {'version': '1.6.3', 'buildNumber': '13'};
            case 'requestNotificationPermissionOnStartup':
              return true;
            case 'consumePendingDigestOpen':
              return false;
            case 'consumePendingInsightsOpen':
              final pending = pendingInsights;
              pendingInsights = false;
              return pending;
            case 'getInsights':
              return jsonEncode({
                'enabled': true,
                'coverage': [
                  {
                    'startMs': now
                        .subtract(const Duration(days: 8))
                        .millisecondsSinceEpoch,
                  },
                ],
                'buckets': [],
              });
          }
          return null;
        });
        messenger.setMockMethodCallHandler(updates, (_) async => null);
        messenger.setMockMethodCallHandler(states, (_) async => null);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          messenger.setMockMethodCallHandler(bridge, null);
          messenger.setMockMethodCallHandler(updates, null);
          messenger.setMockMethodCallHandler(states, null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: MainNavigationShell(
              repository: repository,
              initialIndex: MainNavigationShell.rulesTab,
            ),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.byType(InsightsScreen), findsNothing);

        Future<void> triggerOpenInsights() async {
          pendingInsights = true;
          await messenger.handlePlatformMessage(
            bridge.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('openInsights'),
            ),
            (_) {},
          );
          await flushFontsAndSettle(tester);
        }

        await triggerOpenInsights();
        expect(find.byType(InsightsScreen), findsOneWidget);

        // Sending openInsights again while InsightsScreen is open must not push a duplicate route.
        await triggerOpenInsights();
        expect(find.byType(InsightsScreen), findsOneWidget);

        // Single back press returns directly to Dashboard.
        await tester.binding.handlePopRoute();
        await flushFontsAndSettle(tester);
        expect(find.byType(InsightsScreen), findsNothing);
        expect(
          find.byKey(const ValueKey('dashboard-insights')),
          findsOneWidget,
        );

        // After closing, another openInsights callback opens InsightsScreen again.
        await triggerOpenInsights();
        expect(find.byType(InsightsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('SettingsScreen Hub and Split View', () {
    const categories = [
      (
        key: 'settings-category-saved-rules',
        title: 'Saved Rules',
        detailKey: 'settings-detail-savedRules',
      ),
      (
        key: 'settings-category-notifications',
        title: 'Notifications & Behavior',
        detailKey: 'settings-detail-notifications',
      ),
      (
        key: 'settings-category-appearance',
        title: 'Appearance',
        detailKey: 'settings-detail-appearance',
      ),
      (
        key: 'settings-category-backup-data',
        title: 'Backup & Data',
        detailKey: 'settings-detail-backupAndData',
      ),
      (
        key: 'settings-category-privacy',
        title: 'Privacy & Security',
        detailKey: 'settings-detail-privacy',
      ),
      (
        key: 'settings-category-about',
        title: 'About & Updates',
        detailKey: 'settings-detail-about',
      ),
    ];

    for (final scenario in [
      (size: const Size(360, 800), mode: ThemeMode.light),
      (size: const Size(360, 800), mode: ThemeMode.dark),
      (size: const Size(800, 1200), mode: ThemeMode.light),
      (size: const Size(800, 1200), mode: ThemeMode.dark),
      (size: const Size(1024, 1100), mode: ThemeMode.light),
      (size: const Size(1024, 1100), mode: ThemeMode.dark),
    ]) {
      testWidgets('Privacy Policy opens externally at $scenario', (
        tester,
      ) async {
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var launchCount = 0;
        var failLaunch = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'openPrivacyPolicy') {
            launchCount++;
            if (failLaunch) {
              throw PlatformException(code: 'PRIVACY_POLICY_UNAVAILABLE');
            }
          }
          return null;
        });
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: scenario.mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
              ),
              child: child!,
            ),
            home: SettingsScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);
        final about = find.byKey(const ValueKey('settings-category-about'));
        await tester.ensureVisible(about);
        await tester.pumpAndSettle();
        await tester.tap(about);
        await flushFontsAndSettle(tester);
        final policy = find.byKey(const ValueKey('settings-privacy-policy'));
        await tester.ensureVisible(policy);
        await tester.pumpAndSettle();
        expect(find.text('Privacy Policy'), findsOneWidget);
        await tester.tap(policy);
        await tester.pump();
        expect(launchCount, 1);
        expect(tester.takeException(), isNull);

        failLaunch = true;
        await tester.tap(policy);
        await tester.pump();
        await tester.pump();
        expect(launchCount, 2);
        expect(find.text('Could not open Privacy Policy.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'Root Hub lists social profiles after categories and opens their links',
      (tester) async {
        const channel = MethodChannel('com.notificationhandler/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        var failInstagram = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'openSocialProfile') {
            calls.add(call);
            if (failInstagram && call.arguments['profile'] == 'instagram') {
              throw PlatformException(
                code: 'SOCIAL_PROFILE_UNAVAILABLE',
                message: 'No app can open this profile.',
              );
            }
          }
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final size in [const Size(390, 844), const Size(1024, 1100)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.light,
              home: SettingsScreen(
                repository: repository,
                showBackButton: true,
              ),
            ),
          );
          await flushFontsAndSettle(tester);

          final socialLinks = find.byKey(
            const ValueKey('settings-social-links'),
          );
          expect(find.text('FOLLOW NOTIFLOW'), findsNothing);
          final caption = find.text('Follow for updates!');
          expect(caption, findsOneWidget);
          final logoIcons = tester
              .widgetList<FaIcon>(
                find.descendant(of: socialLinks, matching: find.byType(FaIcon)),
              )
              .map((icon) => icon.icon!.codePoint)
              .toList();
          expect(logoIcons, [
            FontAwesomeIcons.instagram.codePoint,
            FontAwesomeIcons.threads.codePoint,
          ]);
          expect(
            tester.getRect(socialLinks).top,
            greaterThan(
              tester
                  .getRect(
                    find.byKey(const ValueKey('settings-category-about')),
                  )
                  .bottom,
            ),
          );
          expect(
            tester
                .getRect(
                  find.byKey(const ValueKey('settings-social-instagram')),
                )
                .center
                .dy,
            tester
                .getRect(find.byKey(const ValueKey('settings-social-threads')))
                .center
                .dy,
          );
          expect(
            tester.getRect(caption).top,
            greaterThan(
              tester
                  .getRect(
                    find.byKey(const ValueKey('settings-social-threads')),
                  )
                  .bottom,
            ),
          );
          expect(
            tester.getCenter(caption).dx,
            closeTo(tester.getCenter(socialLinks).dx, 0.1),
          );

          for (final profile in [
            (key: 'settings-social-instagram', id: 'instagram'),
            (key: 'settings-social-threads', id: 'threads'),
          ]) {
            final button = find.byKey(ValueKey(profile.key));
            expect(tester.getSize(button), const Size(48, 48));
            final icon = tester.widget<FaIcon>(
              find.descendant(of: button, matching: find.byType(FaIcon)),
            );
            expect(icon.size, 22);
            expect(
              tester.getSize(
                find.descendant(of: button, matching: find.byType(Ink)),
              ),
              const Size(36, 36),
            );
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            await tester.tap(button);
            await tester.pump();
            expect(calls.last.method, 'openSocialProfile');
            expect(calls.last.arguments, {'profile': profile.id});
          }

          expect(tester.takeException(), isNull);
        }

        failInstagram = true;
        await tester.ensureVisible(
          find.byKey(const ValueKey('settings-social-instagram')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('settings-social-instagram')),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Could not open Instagram.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        'Phone Hub opens every category sub-page without header theme controls ($mode)',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1.0;
          themeModeNotifier.value = mode;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            themeModeNotifier.value = ThemeMode.system;
          });

          await tester.pumpWidget(
            ValueListenableBuilder<ThemeMode>(
              valueListenable: themeModeNotifier,
              builder: (_, currentMode, _) => MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: currentMode,
                home: SettingsScreen(
                  repository: repository,
                  showBackButton: true,
                ),
              ),
            ),
          );
          await flushFontsAndSettle(tester);

          expect(find.text('Settings'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('settings-version-footer')),
            findsNothing,
          );

          for (final category in categories) {
            await openSettingsCategory(tester, category.key);
            expect(
              find.byKey(const ValueKey('settings-subpage-back')),
              findsOneWidget,
            );
            expect(find.text(category.title), findsOneWidget);
            if (category.key == 'settings-category-about') {
              expect(
                find.byKey(const ValueKey('settings-version-footer')),
                findsOneWidget,
              );
              expect(
                find.text('100% On-Device · Zero Telemetry · Offline Engine'),
                findsOneWidget,
              );
            }

            final brightness = Theme.of(
              tester.element(
                find.byKey(const ValueKey('settings-subpage-back')),
              ),
            ).brightness;
            expect(
              brightness,
              mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
            );
            expectHeaderHasNoThemeControls();

            await tester.tap(
              find.byKey(const ValueKey('settings-subpage-back')),
            );
            await flushFontsAndSettle(tester);
            expect(
              find.byKey(const ValueKey('settings-subpage-back')),
              findsNothing,
            );
            expect(find.text('Settings'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        },
      );

      testWidgets(
        'Tablet Split View switches category details without duplicating badges or version ($mode)',
        (tester) async {
          tester.view.physicalSize = const Size(1024, 1100);
          tester.view.devicePixelRatio = 1.0;
          const channel = MethodChannel('com.notificationhandler/bridge');
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getDigestSettings':
                return {'enabled': true, 'permissionGranted': false};
              case 'getAppVersion':
                return {'version': '9.8.7', 'buildNumber': '321'};
              default:
                return null;
            }
          });
          addTearDown(() {
            messenger.setMockMethodCallHandler(channel, null);
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: SettingsScreen(repository: repository),
            ),
          );
          await flushFontsAndSettle(tester);

          expect(
            find.byKey(const ValueKey('settings-subpage-back')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('settings-social-links')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('settings-version-footer')),
            findsNothing,
          );
          expect(find.textContaining('Focus Shield'), findsOneWidget);

          for (final category in categories) {
            await openSettingsCategory(tester, category.key);
            expect(find.byKey(ValueKey(category.detailKey)), findsOneWidget);
            expect(find.textContaining('Focus Shield'), findsOneWidget);
            for (final leftItem in categories) {
              expect(find.byKey(ValueKey(leftItem.key)), findsOneWidget);
            }
            if (category.key == 'settings-category-notifications') {
              expect(find.text('NEEDS PERMISSION'), findsOneWidget);
            }
            if (category.key == 'settings-category-about') {
              expect(
                find.byKey(const ValueKey('settings-version-footer')),
                findsNothing,
              );
              expect(
                find.byKey(const ValueKey('settings-check-updates')),
                findsOneWidget,
              );
              expect(
                find.byKey(const ValueKey('settings-licenses')),
                findsOneWidget,
              );
              expect(find.text('Notiflow v9.8.7'), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          }
        },
      );
    }

    testWidgets(
      'Portrait tablet (800x1200) uses Hub and pushed sub-pages with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: SettingsScreen(repository: repository, showBackButton: true),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.text('Settings'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-version-footer')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('settings-detail-savedRules')),
          findsNothing,
        );

        for (final category in categories) {
          await openSettingsCategory(tester, category.key);
          expect(
            find.byKey(const ValueKey('settings-subpage-back')),
            findsOneWidget,
          );
          expect(find.byKey(ValueKey(category.detailKey)), findsNothing);
          if (category.key == 'settings-category-about') {
            expect(
              find.byKey(const ValueKey('settings-check-updates')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('settings-version-footer')),
              findsNothing,
            );
          }
          await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
          await flushFontsAndSettle(tester);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'Phone Hub and all sub-pages render with zero overflow at 1.3x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: SettingsScreen(repository: repository, showBackButton: true),
          ),
        );
        await flushFontsAndSettle(tester);
        expect(tester.takeException(), isNull);

        for (final category in categories) {
          await openSettingsCategory(tester, category.key);
          expect(
            find.byKey(const ValueKey('settings-subpage-back')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
          await flushFontsAndSettle(tester);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('Apply rules wizard', () {
    Future<void> seed() async {
      mockPlatform.installedApps = [
        DiscoveredAppInfo(packageName: 'com.slack', displayName: 'Slack'),
        DiscoveredAppInfo(packageName: 'com.mail', displayName: 'Mail'),
      ];
      await repository.addApp(
        ManagedApp(
          id: 'app_slack',
          packageName: 'com.slack',
          displayName: 'Slack',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
    }

    for (final scenario in [
      (size: const Size(360, 800), mode: ThemeMode.light, scale: 1.0),
      (size: const Size(360, 800), mode: ThemeMode.dark, scale: 2.0),
      (size: const Size(800, 1200), mode: ThemeMode.light, scale: 2.0),
      (size: const Size(800, 1200), mode: ThemeMode.dark, scale: 1.0),
      (size: const Size(1024, 1100), mode: ThemeMode.light, scale: 1.0),
      (size: const Size(1024, 1100), mode: ThemeMode.dark, scale: 2.0),
    ]) {
      testWidgets('floating app search: $scenario', (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        mockPlatform.installedApps = [
          for (var i = 0; i < 15; i++)
            DiscoveredAppInfo(
              packageName: 'example.app$i',
              displayName: 'Example ${i.toString().padLeft(2, '0')}',
            ),
        ];
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: scenario.mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scenario.scale),
            ),
            child: child!,
          ),
          home: BulkApplyScreen(repository: repository),
        ));
        await flushFontsAndSettle(tester);
        if (scenario.size.width < 600) {
          await tester.tap(find.byKey(const ValueKey('bulk-rule-template_work_focus')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('bulk-next')));
          await tester.pumpAndSettle();
        }
        final search = find.byKey(const ValueKey('bulk-search'));
        expect(find.byType(FrostedSearchListFade), findsOneWidget);
        final bottomAction = find.byKey(ValueKey(
          scenario.size.width < 600 ? 'bulk-next' : 'bulk-apply',
        ));
        expect(tester.getBottomLeft(search).dy, lessThan(tester.getTopLeft(bottomAction).dy));
        expect(find.byType(BackdropFilter), findsWidgets);

        await tester.enterText(search, 'Example 14');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('bulk-app-example.app14')), findsOneWidget);
        expect(find.text('Example 00'), findsNothing);
        await tester.tap(find.descendant(
          of: search,
          matching: find.byIcon(Icons.close_rounded),
        ));
        await tester.pumpAndSettle();
        expect(find.text('Example 00'), findsOneWidget);
        if (scenario.size.width < 600) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 250);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
          expect(tester.getBottomLeft(search).dy, lessThan(tester.getTopLeft(bottomAction).dy));
          expect(find.text('Choose apps'), findsNothing);
          await tester.enterText(search, 'Example 03');
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('bulk-app-example.app3')), findsOneWidget);
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          expect(find.text('Choose apps'), findsOneWidget);
          await tester.tap(find.descendant(
            of: search,
            matching: find.byIcon(Icons.close_rounded),
          ));
          await tester.pumpAndSettle();
        }
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('bulk-app-example.app14')),
          200,
          scrollable: find.descendant(
            of: find.byKey(const ValueKey('bulk-apps-list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.drag(find.byKey(const ValueKey('bulk-apps-list')), const Offset(0, -500));
        await tester.pumpAndSettle();
        final lastApp = find.byKey(const ValueKey('bulk-app-example.app14'));
        expect(tester.getBottomLeft(lastApp).dy, lessThan(tester.getTopLeft(search).dy));
        await tester.tap(lastApp);
        await tester.pumpAndSettle();
        expect(find.text('1 app selected'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'phone: FAB → rules → apps → review → apply, then undo per rule and all',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await seed();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: DashboardScreen(repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        final fab = find.byKey(const ValueKey('rules-apply-fab'));
        expect(fab, findsOneWidget);
        await tester.longPress(find.text('Slack'));
        await flushFontsAndSettle(tester);
        expect(fab, findsNothing, reason: 'hidden during multi-select');
        await tester.tap(find.byKey(
          const ValueKey('rules-reachable-count-select-all'),
        ));
        await flushFontsAndSettle(tester);
        expect(fab, findsOneWidget);

        await tester.tap(fab);
        await flushFontsAndSettle(tester);
        expect(find.byType(BulkApplyScreen), findsOneWidget);

        final next = find.byKey(const ValueKey('bulk-next'));
        expect(tester.widget<FilledButton>(next).onPressed, isNull);
        await tester.tap(
          find.byKey(const ValueKey('bulk-rule-template_work_focus')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Block · 9:00 AM - 5:00 PM · Mon-Fri'),
          findsOneWidget,
        );
        await tester.tap(next);
        await flushFontsAndSettle(tester);

        await tester.tap(find.byKey(const ValueKey('bulk-select-all')));
        await tester.pumpAndSettle();
        await tester.tap(next);
        await flushFontsAndSettle(tester);

        expect(find.text('1 rule → 2 apps'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('bulk-review-line')))
              .data,
          '2 new schedules',
        );
        expect(find.text('NEW'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('bulk-apply')));
        await flushFontsAndSettle(tester);

        expect(find.text('Rules applied'), findsOneWidget);
        expect(repository.schedules.length, 2);
        final mail = repository.managedApps.firstWhere(
          (a) => a.packageName == 'com.mail',
        );

        final slackRule = repository.getRulesForApp('app_slack').single;
        await tester.tap(
          find.byKey(ValueKey('bulk-result-remove-rule-${slackRule.id}')),
        );
        await flushFontsAndSettle(tester);
        expect(find.text('Remove Focus Hours?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('bulk-result-confirm')));
        await pumpFor(tester, const Duration(milliseconds: 600));
        expect(repository.getRulesForApp('app_slack'), isEmpty);
        expect(
          repository.managedApps.any((a) => a.id == 'app_slack'),
          isTrue,
          reason: 'pre-existing app is kept',
        );
        expect(find.text('Removed Focus Hours from Slack'), findsOneWidget);
        await pumpFor(tester, const Duration(seconds: 5));

        await tester.tap(find.byKey(const ValueKey('bulk-result-undo-all')));
        await flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('bulk-result-confirm')));
        await pumpFor(tester, const Duration(milliseconds: 600));
        expect(repository.schedules, isEmpty);
        expect(
          repository.managedApps.any((a) => a.id == mail.id),
          isFalse,
          reason: 'app added by the batch is removed when empty',
        );
        expect(find.text('Rules applied'), findsNothing);
        await pumpFor(tester, const Duration(seconds: 5));
      },
    );

    testWidgets('step 1: New rule creates a saved rule and selects it', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await seed();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: BulkApplyScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);

      // Same schedule as Focus Hours: offered to use the existing rule.
      await tester.tap(find.byKey(const ValueKey('bulk-new-rule')));
      await flushFontsAndSettle(tester);
      expect(find.text('New Rule'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Copy');
      await tester.tap(find.byKey(const ValueKey('schedule-save-fab')));
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Use Focus Hours'));
      await pumpFor(tester, const Duration(milliseconds: 600));
      expect(repository.ruleTemplates.length, 1);
      expect(find.text('1 rule selected'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('bulk-new-rule')));
      await flushFontsAndSettle(tester);
      await tester.enterText(find.byType(TextField).first, 'Weekend calm');
      await tester.ensureVisible(find.text('Weekends'));
      await tester.tap(find.text('Weekends'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('schedule-save-fab')));
      await pumpFor(tester, const Duration(milliseconds: 600));

      final created = repository.ruleTemplates.firstWhere(
        (t) => t.name == 'Weekend calm',
      );
      expect(created.daysOfWeek, {6, 7});
      expect(find.byKey(ValueKey('bulk-rule-${created.id}')), findsOneWidget);
      expect(find.text('2 rules selected'), findsOneWidget);
      await pumpFor(tester, const Duration(seconds: 5));
    });

    testWidgets('tablet: panels side by side with review bar Apply', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await seed();

      BulkApplyResult? popped;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  popped = await Navigator.of(context).push<BulkApplyResult>(
                    MaterialPageRoute(
                      builder: (_) => BulkApplyScreen(repository: repository),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await flushFontsAndSettle(tester);

      expect(find.byKey(const ValueKey('bulk-next')), findsNothing);
      expect(find.text('Choose rules and apps'), findsOneWidget);
      final rule = find.byKey(const ValueKey('bulk-rule-template_work_focus'));
      final app = find.byKey(const ValueKey('bulk-app-com.mail'));
      expect(tester.getCenter(rule).dx, lessThan(tester.getCenter(app).dx));

      await tester.tap(rule);
      await tester.tap(app);
      await tester.pumpAndSettle();
      expect(find.text('1 rule → 1 app'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('bulk-apply')));
      await flushFontsAndSettle(tester);
      expect(popped?.addedCount, 1);
      expect(
        repository.managedApps.any((a) => a.packageName == 'com.mail'),
        isTrue,
      );
    });
  });

  group('Rate Notiflow integration', () {
    void mockBridgeForShell(
      WidgetTester tester, {
      bool updateAvailable = false,
    }) {
      const bridge = MethodChannel('com.notificationhandler/bridge');
      const updates = MethodChannel('com.notificationhandler/app_updates');
      const states = MethodChannel('com.notificationhandler/app_update_states');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'getAppVersion') {
          return {'version': '1.6.3', 'buildNumber': '13'};
        }
        if (call.method == 'requestNotificationPermissionOnStartup') {
          return true;
        }
        if (call.method == 'consumePendingDigestOpen') return false;
        return null;
      });
      messenger.setMockMethodCallHandler(states, (_) async => null);
      messenger.setMockMethodCallHandler(updates, (call) async {
        if (call.method == 'checkForUpdate' && updateAvailable) {
          return {
            'updateAvailability': 2,
            'immediateAllowed': false,
            'flexibleAllowed': true,
            'availableVersionCode': 14,
            'installStatus': 0,
            'packageName': 'com.notificationhandler.notification_handler',
            'clientVersionStalenessDays': 2,
            'updatePriority': 3,
          };
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(bridge, null);
        messenger.setMockMethodCallHandler(updates, null);
        messenger.setMockMethodCallHandler(states, null);
      });
    }

    Future<void> seedActiveSchedule() async {
      final now = DateTime.now();
      final app = ManagedApp(
        id: 'rate_app_test',
        packageName: 'com.rate.test',
        displayName: 'Test Chat',
        enabled: true,
        createdAt: now,
        updatedAt: now,
      );
      await repository.addApp(app);
      await repository.saveRule(
        ScheduleRule(
          id: 'rate_rule_1',
          appId: app.id,
          name: 'Work Focus',
          mode: ScheduleMode.blockDuring,
          startTime: const TimeOfDayValue(hour: 9, minute: 0),
          endTime: const TimeOfDayValue(hour: 17, minute: 0),
          daysOfWeek: {1, 2, 3, 4, 5},
          createdAt: now,
          updatedAt: now,
        ),
        autoSaveTemplate: false,
      );
    }

    testWidgets(
      'Rate Notiflow prompts eligible user and handles Not now, Rate, and Opt-out',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        mockBridgeForShell(tester);
        await seedActiveSchedule();
        mockPlatform.permissionGranted = true;

        final baseNow = DateTime(2026, 12, 6, 12);
        var currentNow = baseNow;
        var openStoreCalls = 0;

        Future<void> pumpEligibleShell() async {
          final controller = AppRatingController(
            now: () => currentNow,
            openPlayStore: () async {
              openStoreCalls++;
            },
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: MainNavigationShell(
                repository: repository,
                ratingController: controller,
              ),
            ),
          );
          await flushFontsAndSettle(tester);
        }

        // 1. Not now: closes without opening Play Store, starts cooldown.
        SharedPreferences.setMockInitialValues({
          whatsNewSeenVersionKey: '1.6.3',
          prefRateFirstActiveMs: baseNow
              .subtract(const Duration(days: 7))
              .millisecondsSinceEpoch,
        });
        await pumpEligibleShell();
        expect(find.text('Rate Notiflow'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('rate-app-later')));
        await flushFontsAndSettle(tester);
        expect(find.text('Rate Notiflow'), findsNothing);
        expect(openStoreCalls, 0);
        var prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt(prefRatePromptCount), 1);
        expect(prefs.getBool(prefRateOptedOut), isNull);

        // 2. Rate on Google Play: invokes openPlayStore and sets opt-out.
        currentNow = baseNow.add(const Duration(days: 91));
        await tester.pumpWidget(const SizedBox());
        await pumpEligibleShell();
        expect(find.text('Rate Notiflow'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('rate-app-confirm')));
        await flushFontsAndSettle(tester);
        expect(find.text('Rate Notiflow'), findsNothing);
        expect(openStoreCalls, 1);
        prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(prefRateOptedOut), isTrue);

        // 3. Don't ask again: persists opt-out without calling openPlayStore.
        SharedPreferences.setMockInitialValues({
          whatsNewSeenVersionKey: '1.6.3',
          prefRateFirstActiveMs: baseNow
              .subtract(const Duration(days: 10))
              .millisecondsSinceEpoch,
        });
        currentNow = baseNow;
        await tester.pumpWidget(const SizedBox());
        await pumpEligibleShell();
        expect(find.text('Rate Notiflow'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('rate-app-never')));
        await flushFontsAndSettle(tester);
        expect(find.text('Rate Notiflow'), findsNothing);
        expect(openStoreCalls, 1);
        prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(prefRateOptedOut), isTrue);
      },
    );

    testWidgets(
      'Rate Notiflow does not prompt ineligible users or during active sheets/banners',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final now = DateTime(2026, 12, 6, 12);
        var openStoreCalls = 0;

        Future<void> pumpShell({bool updateAvailable = false}) async {
          mockBridgeForShell(tester, updateAvailable: updateAvailable);
          final controller = AppRatingController(
            now: () => now,
            openPlayStore: () async {
              openStoreCalls++;
            },
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: MainNavigationShell(
                repository: repository,
                ratingController: controller,
              ),
            ),
          );
          await flushFontsAndSettle(tester);
        }

        // Case A: new install (< 7 days) even with active schedule + access.
        await seedActiveSchedule();
        mockPlatform.permissionGranted = true;
        SharedPreferences.setMockInitialValues({
          whatsNewSeenVersionKey: '1.6.3',
          prefRateFirstActiveMs: now
              .subtract(const Duration(days: 6))
              .millisecondsSinceEpoch,
        });
        await pumpShell();
        expect(find.text('Rate Notiflow'), findsNothing);

        // Case B: active What's New blocks Rate Notiflow prompt.
        SharedPreferences.setMockInitialValues({
          prefRateFirstActiveMs: now
              .subtract(const Duration(days: 10))
              .millisecondsSinceEpoch,
        });
        await tester.pumpWidget(const SizedBox());
        await pumpShell();
        expect(find.byKey(const ValueKey('whats-new-sheet')), findsOneWidget);
        expect(find.text('Rate Notiflow'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('whats-new-close')));
        await flushFontsAndSettle(tester);

        // Case C: active update notice suppresses Rate Notiflow prompt.
        SharedPreferences.setMockInitialValues({
          whatsNewSeenVersionKey: '1.6.3',
          prefRateFirstActiveMs: now
              .subtract(const Duration(days: 10))
              .millisecondsSinceEpoch,
        });
        await tester.pumpWidget(const SizedBox());
        await pumpShell(updateAvailable: true);
        expect(find.text('Update available'), findsOneWidget);
        expect(find.text('Rate Notiflow'), findsNothing);

        // Case D: no schedules or managed apps.
        await repository.resetAllData();
        SharedPreferences.setMockInitialValues({
          whatsNewSeenVersionKey: '1.6.3',
          prefRateFirstActiveMs: now
              .subtract(const Duration(days: 10))
              .millisecondsSinceEpoch,
        });
        await tester.pumpWidget(const SizedBox());
        await pumpShell();
        expect(find.text('Rate Notiflow'), findsNothing);
        expect(openStoreCalls, 0);
      },
    );

    for (final scenario in [
      (size: const Size(390, 844), mode: ThemeMode.light),
      (size: const Size(390, 844), mode: ThemeMode.dark),
      (size: const Size(1024, 1100), mode: ThemeMode.light),
      (size: const Size(1024, 1100), mode: ThemeMode.dark),
    ]) {
      testWidgets(
        'Settings shows Rate Notiflow and handles Play Store launch and errors: $scenario',
        (tester) async {
          tester.view.physicalSize = scenario.size;
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          var shouldFail = false;
          var openStoreCalls = 0;
          final controller = AppRatingController(
            openPlayStore: () async {
              openStoreCalls++;
              if (shouldFail) {
                throw PlatformException(code: 'PLAY_STORE_UNAVAILABLE');
              }
            },
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: scenario.mode,
              home: SettingsScreen(
                repository: repository,
                ratingController: controller,
              ),
            ),
          );
          await flushFontsAndSettle(tester);
          await openSettingsCategory(tester, 'settings-category-about');

          final entry = find.byKey(const ValueKey('settings-rate-app'));
          expect(entry, findsOneWidget);
          expect(find.text('Rate Notiflow'), findsOneWidget);
          expect(find.text('Share a rating on Google Play'), findsOneWidget);

          await tester.tap(entry);
          await flushFontsAndSettle(tester);
          expect(openStoreCalls, 1);
          expect(find.text('Could not open Google Play.'), findsNothing);

          shouldFail = true;
          await tester.tap(entry);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(openStoreCalls, 2);
          expect(find.text('Could not open Google Play.'), findsOneWidget);
          await pumpFor(tester, const Duration(seconds: 5));
        },
      );
    }
  });

  group('Permanent Block (NF-022)', () {
    test('isCovered24x7ByBlockRules detects 24/7 continuous coverage', () {
      final now = DateTime(2026, 12, 22);
      ScheduleRule makeRule({
        required String id,
        required ScheduleMode mode,
        int startH = 0,
        int startM = 0,
        int endH = 0,
        int endM = 0,
        Set<int> days = const {1, 2, 3, 4, 5, 6, 7},
        bool enabled = true,
      }) {
        return ScheduleRule(
          id: id,
          appId: 'app_1',
          enabled: enabled,
          mode: mode,
          startTime: TimeOfDayValue(hour: startH, minute: startM),
          endTime: TimeOfDayValue(hour: endH, minute: endM),
          daysOfWeek: days,
          createdAt: now,
          updatedAt: now,
        );
      }

      expect(isCovered24x7ByBlockRules(const []), isFalse);
      expect(
        isCovered24x7ByBlockRules([
          makeRule(id: 'r1', mode: ScheduleMode.allDayBlock),
        ]),
        isTrue,
      );
      expect(
        isCovered24x7ByBlockRules([
          makeRule(id: 'r1', mode: ScheduleMode.allDayBlock, enabled: false),
        ]),
        isFalse,
      );
      expect(
        isCovered24x7ByBlockRules([
          makeRule(
            id: 'r1',
            mode: ScheduleMode.allDayBlock,
            days: const {1, 2, 3, 4, 5},
          ),
        ]),
        isFalse,
      );
      expect(
        isCovered24x7ByBlockRules([
          makeRule(
            id: 'first',
            mode: ScheduleMode.blockDuring,
            endH: 11,
            endM: 59,
          ),
          makeRule(
            id: 'second',
            mode: ScheduleMode.blockDuring,
            startH: 12,
            startM: 1,
            endH: 23,
            endM: 59,
          ),
        ]),
        isFalse,
      );
      expect(
        isCovered24x7ByBlockRules([
          makeRule(
            id: 'weekday',
            mode: ScheduleMode.allDayBlock,
            days: const {1, 2, 3, 4, 5},
          ),
          makeRule(
            id: 'weekend',
            mode: ScheduleMode.allDayBlock,
            days: const {6, 7},
            enabled: false,
          ),
        ]),
        isFalse,
      );
      expect(
        isCovered24x7ByBlockRules([
          makeRule(
            id: 'r1',
            mode: ScheduleMode.blockDuring,
            startH: 0,
            startM: 0,
            endH: 12,
            endM: 0,
          ),
          makeRule(
            id: 'r2',
            mode: ScheduleMode.blockDuring,
            startH: 12,
            startM: 0,
            endH: 23,
            endM: 59,
          ),
        ]),
        isTrue,
      );
      expect(
        isCovered24x7ByBlockRules([
          makeRule(
            id: 'r1',
            mode: ScheduleMode.blockDuring,
            startH: 9,
            startM: 0,
            endH: 21,
            endM: 0,
          ),
          makeRule(
            id: 'r2',
            mode: ScheduleMode.blockDuring,
            startH: 21,
            startM: 0,
            endH: 9,
            endM: 0,
          ),
        ]),
        isTrue,
      );
      expect(
        isCovered24x7ByBlockRules([
          makeRule(
            id: 'r1',
            mode: ScheduleMode.blockDuring,
            startH: 9,
            startM: 0,
            endH: 17,
            endM: 0,
          ),
        ]),
        isFalse,
      );
    });

    test('savedRuleSummary labels 7-day allDayBlock as Permanent', () {
      final now = DateTime(2026, 12, 22);
      final permanent = RuleTemplate(
        id: 't_perm',
        name: 'Always Block',
        mode: ScheduleMode.allDayBlock,
        startTime: const TimeOfDayValue(hour: 0, minute: 0),
        endTime: const TimeOfDayValue(hour: 0, minute: 0),
        daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
        createdAt: now,
      );
      expect(
        savedRuleSummary(repository, permanent),
        'Permanent · All day, every day',
      );
    });

    for (final scenario in [
      (size: const Size(390, 844), mode: ThemeMode.light),
      (size: const Size(390, 844), mode: ThemeMode.dark),
      (size: const Size(1024, 1100), mode: ThemeMode.light),
      (size: const Size(1024, 1100), mode: ThemeMode.dark),
    ]) {
      testWidgets(
        'ScheduleEditorScreen Permanent toggle hides pickers, saves allDayBlock, and handles 00:00-00:00 ($scenario)',
        (tester) async {
          tester.view.physicalSize = scenario.size;
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final now = DateTime.now();
          final app = ManagedApp(
            id: 'app_perm_editor',
            packageName: 'com.example.noisy',
            displayName: 'Noisy App',
            createdAt: now,
            updatedAt: now,
          );
          await repository.addApp(app);

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: scenario.mode,
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: TextButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute<bool>(
                          builder: (_) => ScheduleEditorScreen(
                            repository: repository,
                            targetApp: app,
                          ),
                        ),
                      );
                    },
                    child: const Text('Open editor'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open editor'));
          await flushFontsAndSettle(tester);

          expect(find.text('All day, every day (Permanent)'), findsOneWidget);
          expect(find.text('TIME WINDOW · DAILY SCHEDULE'), findsOneWidget);
          expect(find.text('RECURRENCE DAYS'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('schedule-permanent-info-note')),
            findsNothing,
          );

          final permSwitch = find.byKey(
            const ValueKey('schedule-permanent-switch'),
          );
          await tester.ensureVisible(permSwitch);
          await tester.tap(permSwitch);
          await flushFontsAndSettle(tester);

          expect(find.text('TIME WINDOW · DAILY SCHEDULE'), findsNothing);
          expect(find.text('RECURRENCE DAYS'), findsNothing);
          expect(
            find.byKey(const ValueKey('schedule-permanent-info-note')),
            findsOneWidget,
          );
          expect(
            find.textContaining('recorded in Activity (All & Silenced)'),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const ValueKey('schedule-save-fab')));
          await tester.pump();
          await tester.runAsync(() => GoogleFonts.pendingFonts());
          await pumpFor(tester, const Duration(milliseconds: 600));

          final savedRules = repository.getRulesForApp(app.id);
          expect(savedRules, hasLength(1));
          expect(savedRules.first.mode, ScheduleMode.allDayBlock);
          expect(
            savedRules.first.startTime,
            const TimeOfDayValue(hour: 0, minute: 0),
          );
          expect(
            savedRules.first.endTime,
            const TimeOfDayValue(hour: 0, minute: 0),
          );
          expect(savedRules.first.daysOfWeek, const {1, 2, 3, 4, 5, 6, 7});
          await pumpFor(tester, const Duration(seconds: 4));

          // Re-opening existing allDayBlock rule initializes Permanent toggle ON
          // and toggling OFF restores blockDuring with pickers visible.
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: scenario.mode,
              home: ScheduleEditorScreen(
                repository: repository,
                targetApp: app,
                existingRule: savedRules.first,
              ),
            ),
          );
          await flushFontsAndSettle(tester);

          expect(
            tester
                .widget<StitchSwitch>(
                  find.byKey(const ValueKey('schedule-permanent-switch')),
                )
                .value,
            isTrue,
          );
          expect(
            find.byKey(const ValueKey('schedule-permanent-info-note')),
            findsOneWidget,
          );

          await tester.ensureVisible(permSwitch);
          await tester.tap(permSwitch);
          await flushFontsAndSettle(tester);

          expect(find.text('TIME WINDOW · DAILY SCHEDULE'), findsOneWidget);
          expect(find.text('RECURRENCE DAYS'), findsOneWidget);

          // Existing 00:00 - 00:00 blockDuring rule shows inline hint and switches to Permanent.
          final midnightRule = ScheduleRule(
            id: 'rule_midnight',
            appId: app.id,
            name: 'Midnight Window',
            mode: ScheduleMode.blockDuring,
            startTime: const TimeOfDayValue(hour: 0, minute: 0),
            endTime: const TimeOfDayValue(hour: 0, minute: 0),
            daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
            createdAt: now,
            updatedAt: now,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: scenario.mode,
              home: ScheduleEditorScreen(
                key: const ValueKey('midnight-editor'),
                repository: repository,
                targetApp: app,
                existingRule: midnightRule,
              ),
            ),
          );
          await flushFontsAndSettle(tester);

          final switchBtn = find.byKey(
            const ValueKey('schedule-switch-to-permanent-btn'),
          );
          expect(
            find.byKey(const ValueKey('schedule-midnight-permanent-hint')),
            findsOneWidget,
          );
          tester.widget<TextButton>(switchBtn).onPressed!();
          await flushFontsAndSettle(tester);

          expect(
            find.byKey(const ValueKey('schedule-permanent-info-note')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final scenario in [
      (size: const Size(390, 844), mode: ThemeMode.light),
      (size: const Size(1024, 1100), mode: ThemeMode.dark),
    ]) {
      testWidgets(
        'AppDetailsScreen disables adding rules for combined full-week blocks ($scenario)',
        (tester) async {
          tester.view.physicalSize = scenario.size;
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final now = DateTime.now();
          final app = ManagedApp(
            id: 'app_full_week',
            packageName: 'com.example.social',
            displayName: 'Social Stream',
            createdAt: now,
            updatedAt: now,
          );
          await repository.addApp(app);
          for (final (id, start, end) in [
            ('morning', 0, 12),
            ('evening', 11, 23),
          ]) {
            await repository.saveRule(
              ScheduleRule(
                id: id,
                appId: app.id,
                mode: ScheduleMode.blockDuring,
                startTime: TimeOfDayValue(hour: start, minute: 0),
                endTime: TimeOfDayValue(
                  hour: end,
                  minute: end == 23 ? 59 : 0,
                ),
                daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
                createdAt: now,
                updatedAt: now,
              ),
            );
          }

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: scenario.mode,
              home: AppDetailsScreen(repository: repository, app: app),
            ),
          );
          await flushFontsAndSettle(tester);

          final addRule = find.byKey(const ValueKey('add-schedule-rule'));
          final semantics = find.ancestor(
            of: addRule,
            matching: find.byType(Semantics),
          ).first;
          final card = find.descendant(
            of: addRule,
            matching: find.byType(Container),
          ).first;
          final disabledBackground =
              (tester.widget<Container>(card).decoration! as BoxDecoration)
                  .color;
          expect(tester.widget<GestureDetector>(addRule).onTap, isNull);
          expect(tester.widget<Semantics>(semantics).properties.enabled, isFalse);
          expect(
            find.text('Disable Permanent Block to add a rule'),
            findsNothing,
          );

          await repository.toggleRuleEnabled('evening', false);
          await flushFontsAndSettle(tester);
          expect(tester.widget<GestureDetector>(addRule).onTap, isNotNull);
          expect(tester.widget<Semantics>(semantics).properties.enabled, isTrue);
          expect(
            (tester.widget<Container>(card).decoration! as BoxDecoration).color,
            isNot(disabledBackground),
          );
          expect(repository.getRulesForApp(app.id), hasLength(2));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'AppDetailsScreen shows PERMANENT label and 24/7 info note ($scenario)',
        (tester) async {
          tester.view.physicalSize = scenario.size;
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final now = DateTime.now();
          final app = ManagedApp(
            id: 'app_perm_details',
            packageName: 'com.example.social',
            displayName: 'Social Stream',
            createdAt: now,
            updatedAt: now,
          );
          await repository.addApp(app);
          await repository.saveRule(
            ScheduleRule(
              id: 'rule_perm_1',
              appId: app.id,
              name: 'Always Silenced',
              mode: ScheduleMode.allDayBlock,
              startTime: const TimeOfDayValue(hour: 0, minute: 0),
              endTime: const TimeOfDayValue(hour: 0, minute: 0),
              daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
              createdAt: now,
              updatedAt: now,
            ),
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: scenario.mode,
              home: AppDetailsScreen(repository: repository, app: app),
            ),
          );
          await flushFontsAndSettle(tester);

          expect(find.text('PERMANENT'), findsOneWidget);
          expect(find.text('All day · Every day'), findsOneWidget);
          expect(find.text('12:00 AM → 12:00 AM'), findsNothing);
          expect(
            find.byKey(const ValueKey('app-details-24-7-info-note')),
            findsOneWidget,
          );
          expect(
            find.textContaining('saved to Activity rather than held for Catch-up Digest'),
            findsOneWidget,
          );
          final addRule = find.byKey(const ValueKey('add-schedule-rule'));
          expect(tester.widget<GestureDetector>(addRule).onTap, isNull);
          final disabledTextColor = tester
              .widget<Text>(find.text('Add Schedule Rule'))
              .style!
              .color;
          expect(
            find.text('Disable Permanent Block to add a rule'),
            findsNothing,
          );
          expect(find.text('Define custom quiet hours & focus'), findsOneWidget);
          await repository.toggleRuleEnabled('rule_perm_1', false);
          await flushFontsAndSettle(tester);
          expect(tester.widget<GestureDetector>(addRule).onTap, isNotNull);
          expect(
            tester.widget<Text>(find.text('Add Schedule Rule')).style!.color,
            isNot(disabledTextColor),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'AppPageRoute and AppHeroIcon animate when enabled and skip when reduced',
      (tester) async {
        final animationsEnabled = ValueNotifier<bool>(true);
        addTearDown(animationsEnabled.dispose);

        await tester.pumpWidget(
          PresentationMotion(
            notifier: animationsEnabled,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Column(
                    children: [
                      const AppHeroIcon(
                        tag: 'test-app-hero',
                        child: SizedBox(width: 40, height: 40),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            AppPageRoute<void>(
                              builder: (_) => const Scaffold(
                                body: Center(
                                  child: AppHeroIcon(
                                    tag: 'test-app-hero',
                                    child: SizedBox(width: 52, height: 52),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                        child: const Text('Push Route'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(
          tester.widget<HeroMode>(find.byType(HeroMode)).enabled,
          isTrue,
        );

        await tester.tap(find.text('Push Route'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(SlideTransition), findsWidgets);
        await tester.pumpAndSettle();
        expect(find.byType(Hero), findsOneWidget);

        animationsEnabled.value = false;
        await tester.pump();
        expect(
          tester.widget<HeroMode>(find.byType(HeroMode)).enabled,
          isFalse,
        );
      },
    );

    testWidgets(
      'ScheduleEditorScreen time picker obeys app 12h/24h format regardless of OS clock format',
      (tester) async {
        addTearDown(
          tester.platformDispatcher.clearAlwaysUse24HourTestValue,
        );

        final now = DateTime.now();
        final app = ManagedApp(
          id: 'app_time_picker_format',
          packageName: 'com.example.clocktest',
          displayName: 'Clock Test App',
          createdAt: now,
          updatedAt: now,
        );
        await repository.addApp(app);

        // Case 1: Phone is 24h, app is 12h -> picker must show AM/PM.
        tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
        await repository.setUse24HourFormat(false);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ScheduleEditorScreen(
              key: const ValueKey('picker-12h-editor'),
              repository: repository,
              targetApp: app,
            ),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.text('6 PM'), findsOneWidget);
        expect(find.text('18:00'), findsNothing);

        await tester.ensureVisible(find.text('STARTS AT'));
        await tester.tap(find.text('STARTS AT'));
        await tester.pumpAndSettle();

        expect(find.text('AM'), findsOneWidget);
        expect(find.text('PM'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Case 2: Phone is 12h, app is 24h -> picker must hide AM/PM.
        tester.platformDispatcher.alwaysUse24HourFormatTestValue = false;
        await repository.setUse24HourFormat(true);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ScheduleEditorScreen(
              key: const ValueKey('picker-24h-editor'),
              repository: repository,
              targetApp: app,
            ),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.text('18:00'), findsOneWidget);
        expect(find.text('6 PM'), findsNothing);

        await tester.ensureVisible(find.text('STARTS AT'));
        await tester.tap(find.text('STARTS AT'));
        await tester.pumpAndSettle();

        expect(find.text('AM'), findsNothing);
        expect(find.text('PM'), findsNothing);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
