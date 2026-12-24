import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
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
import 'package:notification_handler/presentation/screens/settings_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlatform extends Fake implements NotificationPlatformInterface {
  List<DiscoveredAppInfo> installedApps = const [
    DiscoveredAppInfo(packageName: 'com.whatsapp', displayName: 'WhatsApp'),
    DiscoveredAppInfo(packageName: 'com.instagram', displayName: 'Instagram'),
    DiscoveredAppInfo(packageName: 'com.bank', displayName: 'MyBank'),
  ];

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async => installedApps;

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async =>
      installedApps;

  @override
  Future<Map<String, Uint8List>> getAppIcons(List<String> packageNames) async =>
      {};

  @override
  Future<Map<String, bool>> getInstalledStatus(
    List<String> packageNames,
  ) async => {for (final pkg in packageNames) pkg: true};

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

Future<void> _flushFontsAndSettle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await GoogleFonts.pendingFonts();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pumpAndSettle();
}

void main() {
  late _FakePlatform platform;
  late ScheduleRepository repository;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    platform = _FakePlatform();
    PlatformFactory.mockPlatformService = platform;
    InstalledAppsCache.instance.resetForTest();
    repository = ScheduleRepository(platformService: platform);
    await repository.initialize();
  });

  tearDown(() {
    repository.dispose();
    PlatformFactory.mockPlatformService = null;
    InstalledAppsCache.instance.resetForTest();
  });

  group('ScheduleRepository app categories (NF-018)', () {
    test('creates, updates, deletes custom and built-in categories', () async {
      final created = await repository.createAppCategory(
        name: 'Study',
        iconId: 'study',
      );
      expect(created.label, 'Study');
      expect(created.iconId, 'study');
      expect(repository.appCategoryName(created.id), 'Study');

      await repository.moveAppsToCategory({'com.whatsapp'}, created.id);
      expect(
        repository.categoryForApp(
          const DiscoveredAppInfo(
            packageName: 'com.whatsapp',
            displayName: 'WhatsApp',
          ),
        ),
        created.id,
      );

      // Update custom category name and icon while preserving assignments.
      await repository.updateAppCategory(
        id: created.id,
        name: 'Focus Study',
        iconId: 'star',
      );
      expect(repository.appCategoryName(created.id), 'Focus Study');
      expect(repository.appCategoryIconId(created.id), 'star');
      expect(repository.assignedCategoryForPackage('com.whatsapp'), created.id);

      // Edit and delete a built-in category (except All apps).
      await repository.updateAppCategory(
        id: 'social',
        name: 'Community',
        iconId: 'star',
      );
      expect(repository.appCategoryName('social'), 'Community');
      await repository.deleteAppCategory('social');
      expect(repository.isAssignableCategory('social'), isFalse);
      expect(
        repository.categoryForApp(
          const DiscoveredAppInfo(
            packageName: 'com.instagram',
            displayName: 'Instagram',
          ),
        ),
        'uncategorized',
      );

      // Delete custom category removes its overrides.
      await repository.deleteAppCategory(created.id);
      expect(repository.assignedCategoryForPackage('com.whatsapp'), isNull);

      // Restore defaults brings built-ins back.
      await repository.restoreDefaultAppCategories();
      expect(repository.isAssignableCategory('social'), isTrue);
      expect(repository.appCategoryName('social'), 'Social');
      expect(repository.hasModifiedDefaultCategories, isFalse);
    });

    test('validates names, drops orphaned assignments on init, and resets', () async {
      await expectLater(
        () => repository.createAppCategory(name: '   ', iconId: 'study'),
        throwsArgumentError,
      );
      await expectLater(
        () => repository.createAppCategory(name: 'All apps', iconId: 'study'),
        throwsArgumentError,
      );
      await expectLater(
        () => repository.createAppCategory(name: 'messaging', iconId: 'study'),
        throwsArgumentError,
      );
      await expectLater(
        () => repository.deleteAppCategory('all'),
        throwsArgumentError,
      );

      // Orphaned category ID in pref_app_categories does not throw on initialize().
      SharedPreferences.setMockInitialValues({
        'pref_app_categories': jsonEncode({'com.bank': 'deleted_custom_id'}),
      });
      final repo2 = ScheduleRepository(platformService: platform);
      addTearDown(repo2.dispose);
      await repo2.initialize();
      expect(repo2.assignedCategoryForPackage('com.bank'), isNull);

      // Reset All restores default categories.
      await repo2.createAppCategory(name: 'Reading', iconId: 'study');
      expect(repo2.hasModifiedDefaultCategories, isTrue);
      await repo2.resetAllData();
      expect(repo2.hasModifiedDefaultCategories, isFalse);
      expect(repo2.editableAppCategories.length, 9);
    });
  });

  group('App Categories UI & Settings (NF-018)', () {
    testWidgets('More sheet opens grid, creates + New, and Manage opens Settings', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AddAppsScreen(repository: repository),
        ),
      );
      await _flushFontsAndSettle(tester);

      // Open More categories bottom sheet.
      await tester.tap(find.byKey(const ValueKey('app-category-more')));
      await _flushFontsAndSettle(tester);
      expect(
        find.byKey(const ValueKey('all-categories-bottom-sheet')),
        findsOneWidget,
      );
      expect(find.text('All Categories'), findsOneWidget);

      // Create a custom category via + New.
      await tester.tap(find.byKey(const ValueKey('categories-sheet-new-btn')));
      await _flushFontsAndSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('category-editor-name-field')),
        'Study',
      );
      await tester.tap(find.byKey(const ValueKey('category-icon-study')));
      await tester.tap(find.byKey(const ValueKey('category-editor-save-btn')));
      await _flushFontsAndSettle(tester);

      // Newly created category is selected and surfaced on the top row.
      expect(find.byKey(const ValueKey('all-categories-bottom-sheet')), findsNothing);
      expect(find.text('Study'), findsWidgets);

      // Re-open More sheet and tap Manage -> navigates to Settings App Categories.
      await tester.tap(find.byKey(const ValueKey('app-category-more')));
      await _flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('categories-sheet-manage-btn')));
      await _flushFontsAndSettle(tester);

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('App Categories'), findsWidgets);
      final addCategoryTile = find.byKey(
        const ValueKey('settings-add-app-category'),
      );
      await tester.ensureVisible(addCategoryTile);
      expect(addCategoryTile, findsOneWidget);
      expect(find.text('Study'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Settings App Categories supports edit, delete, and restore defaults', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1024, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: SettingsScreen(
            repository: repository,
            initialCategory: SettingsCategory.appCategories,
          ),
        ),
      );
      await _flushFontsAndSettle(tester);

      // Edit built-in Social category.
      final editSocial = find.byKey(const ValueKey('edit-app-category-social'));
      await tester.ensureVisible(editSocial);
      await tester.tap(editSocial);
      await _flushFontsAndSettle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('category-editor-name-field')),
        'Socials',
      );
      await tester.tap(find.byKey(const ValueKey('category-editor-save-btn')));
      await _flushFontsAndSettle(tester);
      expect(find.text('Socials'), findsOneWidget);

      // Delete Socials category.
      final deleteSocial = find.byKey(
        const ValueKey('delete-app-category-social'),
      );
      await tester.ensureVisible(deleteSocial);
      await tester.tap(deleteSocial);
      await _flushFontsAndSettle(tester);
      await tester.tap(find.text('Delete'));
      await _flushFontsAndSettle(tester);
      expect(repository.isAssignableCategory('social'), isFalse);

      // Restore defaults.
      final restoreBtn = find.byKey(
        const ValueKey('settings-restore-categories-btn'),
      );
      await tester.ensureVisible(restoreBtn);
      await tester.tap(restoreBtn);
      await _flushFontsAndSettle(tester);
      await tester.tap(find.text('Restore'));
      await _flushFontsAndSettle(tester);
      expect(repository.isAssignableCategory('social'), isTrue);
      expect(repository.appCategoryName('social'), 'Social');
      expect(tester.takeException(), isNull);
    });
  });
}
