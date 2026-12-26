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
import 'package:notification_handler/presentation/widgets/app_category_editor_sheet.dart';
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

    test(
      'validates names, drops orphaned assignments on init, and resets',
      () async {
        await expectLater(
          () => repository.createAppCategory(name: '   ', iconId: 'study'),
          throwsArgumentError,
        );
        await expectLater(
          () => repository.createAppCategory(name: 'All apps', iconId: 'study'),
          throwsArgumentError,
        );
        await expectLater(
          () =>
              repository.createAppCategory(name: 'messaging', iconId: 'study'),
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
      },
    );
  });

  group('App Categories UI & Settings (NF-018)', () {
    for (final scenario in [
      (size: const Size(390, 844), dark: false, scale: 1.0),
      (size: const Size(360, 800), dark: true, scale: 2.0),
      (size: const Size(800, 1200), dark: false, scale: 1.3),
      (size: const Size(1024, 1100), dark: true, scale: 2.0),
    ]) {
      testWidgets('Category editor sheet validates and cancels at $scenario', (
        tester,
      ) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final initialCategories = repository.editableAppCategories.length;
        await tester.pumpWidget(
          MaterialApp(
            theme: scenario.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scenario.scale),
                viewInsets: const EdgeInsets.only(bottom: 260),
              ),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showAppCategoryEditorSheet(
                    context,
                    repository: repository,
                  ),
                  child: const Text('Open editor'),
                ),
              ),
            ),
          ),
        );
        await _flushFontsAndSettle(tester);
        final sheet = find.byKey(
          const ValueKey('category-editor-bottom-sheet'),
        );
        final name = find.byKey(const ValueKey('category-editor-name-field'));
        final save = find.byKey(const ValueKey('category-editor-save-btn'));
        await tester.tap(find.text('Open editor'));
        await _flushFontsAndSettle(tester);
        expect(sheet, findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        final nameField = tester.widget<TextField>(name);
        expect(nameField.style!.fontSize, 15);
        expect(nameField.decoration!.isDense, isTrue);
        expect(nameField.maxLength, 30);
        expect(
          tester.getRect(save).right,
          closeTo(tester.getRect(sheet).right - 20, 0.1),
        );
        final saveButton = tester.widget<OutlinedButton>(save);
        final cancelButton = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Cancel'),
        );
        final buttonContext = tester.element(save);
        const states = <WidgetState>{};
        final buttonTheme = OutlinedButtonTheme.of(buttonContext).style!;
        expect(
          saveButton.style?.shape?.resolve(states) ??
              buttonTheme.shape?.resolve(states),
          cancelButton.style?.shape?.resolve(states) ??
              buttonTheme.shape?.resolve(states),
        );
        expect(
          saveButton.style!.backgroundColor!.resolve(states),
          AppTheme.lightPrimary,
        );
        expect(
          saveButton.style!.foregroundColor!.resolve(states),
          Colors.white,
        );
        expect(
          tester.getRect(name).top -
              tester.getRect(find.text('New category')).bottom,
          greaterThanOrEqualTo(20),
        );
        expect(tester.testTextInput.isVisible, isFalse);
        await tester.tap(name);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue);
        expect(
          tester.getSize(sheet).height,
          lessThanOrEqualTo(scenario.size.height * 0.85),
        );
        expect(
          tester.getRect(save).bottom,
          lessThanOrEqualTo(scenario.size.height - 260),
        );
        await tester.tap(save);
        await _flushFontsAndSettle(tester);
        expect(find.text('Enter a category name.'), findsOneWidget);
        await tester.enterText(name, 'Messaging');
        await tester.tap(save);
        await _flushFontsAndSettle(tester);
        expect(sheet, findsOneWidget);
        expect(repository.editableAppCategories.length, initialCategories);
        await tester.enterText(name, 'Unsaved category');
        await tester.tap(find.text('Cancel'));
        await _flushFontsAndSettle(tester);
        expect(sheet, findsNothing);
        expect(repository.editableAppCategories.length, initialCategories);
        await tester.tap(find.text('Open editor'));
        await _flushFontsAndSettle(tester);
        await tester.enterText(name, 'Back cancelled');
        Navigator.of(tester.element(sheet)).pop();
        await _flushFontsAndSettle(tester);
        expect(repository.editableAppCategories.length, initialCategories);
        await tester.tap(find.text('Open editor'));
        await _flushFontsAndSettle(tester);
        await tester.tapAt(const Offset(5, 5));
        await _flushFontsAndSettle(tester);
        expect(sheet, findsNothing);
        expect(repository.editableAppCategories.length, initialCategories);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'More sheet only selects categories and Manage opens the Settings category page',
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
            home: AddAppsScreen(repository: repository),
          ),
        );
        await _flushFontsAndSettle(tester);

        // Open More categories bottom sheet.
        await tester.ensureVisible(
          find.byKey(const ValueKey('app-category-more')),
        );
        await tester.tap(find.byKey(const ValueKey('app-category-more')));
        await _flushFontsAndSettle(tester);
        expect(
          find.byKey(const ValueKey('all-categories-bottom-sheet')),
          findsOneWidget,
        );
        expect(find.text('All Categories'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('categories-sheet-new-btn')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey('categories-sheet-manage-btn')),
        );
        await _flushFontsAndSettle(tester);
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-subpage-back')),
          findsOneWidget,
        );
        final directHeader = tester
            .widget<Text>(find.text('App Categories'))
            .style;
        final addCategoryTile = find.byKey(
          const ValueKey('settings-add-app-category'),
        );
        await tester.ensureVisible(addCategoryTile);
        await tester.tap(addCategoryTile);
        await _flushFontsAndSettle(tester);
        expect(
          find.byKey(const ValueKey('category-editor-bottom-sheet')),
          findsOneWidget,
        );
        expect(find.byType(AlertDialog), findsNothing);
        await tester.enterText(
          find.byKey(const ValueKey('category-editor-name-field')),
          'Study',
        );
        await tester.tap(find.byKey(const ValueKey('category-icon-study')));
        await tester.tap(
          find.byKey(const ValueKey('category-editor-save-btn')),
        );
        await _flushFontsAndSettle(tester);

        expect(find.text('Study'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
        await _flushFontsAndSettle(tester);
        expect(find.byType(AddAppsScreen), findsOneWidget);
        expect(find.byType(SettingsScreen), findsNothing);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: SettingsScreen(repository: repository),
          ),
        );
        await _flushFontsAndSettle(tester);
        final category = find.byKey(
          const ValueKey('settings-category-app-categories'),
        );
        await tester.ensureVisible(category);
        await tester.tap(category);
        await _flushFontsAndSettle(tester);
        expect(
          tester.widget<Text>(find.text('App Categories')).style,
          directHeader,
        );
        await tester.ensureVisible(addCategoryTile);
        expect(find.text('Study'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Settings App Categories supports edit, delete, and restore defaults',
      (tester) async {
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
        final editSocial = find.byKey(
          const ValueKey('edit-app-category-social'),
        );
        await tester.ensureVisible(editSocial);
        await tester.tap(editSocial);
        await _flushFontsAndSettle(tester);
        expect(
          find.byKey(const ValueKey('category-editor-bottom-sheet')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey('category-editor-name-field')),
          'Socials',
        );
        await tester.tap(
          find.byKey(const ValueKey('category-editor-save-btn')),
        );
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
      },
    );
  });
}
