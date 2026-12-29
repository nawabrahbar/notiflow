import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/installed_apps_cache.dart';
import 'package:notification_handler/domain/engine/app_category.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/add_apps_screen.dart';
import 'package:notification_handler/presentation/screens/bulk_apply_screen.dart';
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
    test(
      'count and name sorts update without changing definitions or assignments',
      () async {
        await InstalledAppsCache.instance.ensureLoaded();
        List<String> labels() =>
            repository.editableAppCategories.map((item) => item.label).toList();
        final original = labels();
        final alphabetical = [...original]..sort();
        await repository.setCategorySort(AppCategorySort.nameAscending);
        expect(labels(), alphabetical);
        await repository.setCategorySort(AppCategorySort.nameDescending);
        expect(labels(), alphabetical.reversed);
        await repository.setCategorySort(AppCategorySort.mostApps);
        expect(labels().take(3), ['Finance', 'Messaging', 'Social']);
        await repository.moveAppsToCategory({'com.whatsapp'}, 'social');
        expect(labels().take(2), ['Social', 'Finance']);
        await repository.setCategorySort(AppCategorySort.fewestApps);
        expect(labels().last, 'Social');
        expect(repository.allAppCategories.first.id, 'all');
        await repository.setCategorySort(AppCategorySort.defaultOrder);
        expect(labels(), original);
        expect(repository.assignedCategoryForPackage('com.whatsapp'), 'social');
        expect(repository.hasModifiedDefaultCategories, isFalse);
      },
    );

    test(
      'custom order survives edits and restart, but not Reset All',
      () async {
        final ids = repository.editableAppCategories.map((c) => c.id).toList();
        await expectLater(
          repository.setCategorySort(
            AppCategorySort.custom,
            order: ['all', ...ids.skip(1)],
          ),
          throwsArgumentError,
        );
        await repository.setCategorySort(
          AppCategorySort.custom,
          order: ids.reversed.toList(),
        );
        await repository.updateAppCategory(
          id: 'system',
          name: 'Device',
          iconId: 'apps',
        );
        await repository.deleteAppCategory('games');
        final newItem = await repository.createAppCategory(
          name: 'Study',
          iconId: 'study',
        );
        final restarted = ScheduleRepository(platformService: platform);
        addTearDown(restarted.dispose);
        await restarted.initialize();
        expect(restarted.categorySort, AppCategorySort.custom);
        expect(restarted.allAppCategories.map((c) => c.id), [
          'all',
          ...ids.reversed.where((id) => id != 'games'),
          newItem.id,
        ]);
        await restarted.setCategorySort(AppCategorySort.nameAscending);
        expect(restarted.customAppCategories.first.label, 'Device');
        await restarted.resetAllData();
        expect(restarted.categorySort, AppCategorySort.defaultOrder);
        expect(restarted.customAppCategories.map((c) => c.id), ids);
        expect(
          (await SharedPreferences.getInstance()).containsKey(
            'pref_app_category_sort',
          ),
          isFalse,
        );
        final afterReset = ScheduleRepository(platformService: platform);
        addTearDown(afterReset.dispose);
        await afterReset.initialize();
        expect(afterReset.categorySort, AppCategorySort.defaultOrder);
        expect(afterReset.editableAppCategories.map((c) => c.id), ids);
      },
    );

    test(
      'count ranking uses unique installed apps and restores the saved sort',
      () async {
        platform.installedApps = [
          ...platform.installedApps,
          const DiscoveredAppInfo(
            packageName: 'com.instagram',
            displayName: 'Instagram (Dual)',
            userId: 10,
          ),
        ];
        await InstalledAppsCache.instance.ensureLoaded();
        expect(repository.installedCategoryCounts['social'], 1);
        await repository.setCategorySort(AppCategorySort.mostApps);
        await repository.moveAppsToCategory({'com.bank'}, 'social');
        final restarted = ScheduleRepository(platformService: platform);
        addTearDown(restarted.dispose);
        await restarted.initialize();
        expect(restarted.categorySort, AppCategorySort.mostApps);
        expect(restarted.editableAppCategories.first.id, 'social');
        expect(restarted.installedCategoryCounts['social'], 2);
        await restarted.restoreDefaultAppCategories();
        expect(restarted.categorySort, AppCategorySort.defaultOrder);
        expect(restarted.editableAppCategories.first.id, 'messaging');
        expect(restarted.installedCategoryCounts['social'], 2);
      },
    );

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
    for (final size in [const Size(390, 844), const Size(1024, 900)]) {
      testWidgets('Custom order retains the page and edge-scrolls at $size', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (var i = 0; i < 10; i++) {
          await repository.createAppCategory(name: 'Extra $i', iconId: 'apps');
        }
        await tester.pumpWidget(
          MaterialApp(
            theme: size.width < 900 ? AppTheme.lightTheme : AppTheme.darkTheme,
            home: SettingsScreen(
              repository: repository,
              initialCategory: SettingsCategory.appCategories,
              openInitialCategory: true,
            ),
          ),
        );
        await _flushFontsAndSettle(tester);
        final card = find.byKey(const ValueKey('app-category-card'));
        final first = find.byKey(
          const ValueKey('settings-app-category-messaging'),
        );
        final second = find.byKey(
          const ValueKey('settings-app-category-social'),
        );
        final page = Scrollable.of(tester.element(first));
        page.position.jumpTo(10);
        await tester.pumpAndSettle();
        double height() =>
            tester.renderObject<RenderSliver>(card).geometry!.scrollExtent;
        final originalHeight = height();
        final firstRect = tester.getRect(first);
        final secondRect = tester.getRect(second);
        expect(originalHeight, greaterThan(page.position.viewportDimension));

        await tester.tap(
          find.byKey(const ValueKey('settings-sort-categories')),
        );
        await _flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('category-sort-custom')));
        await _flushFontsAndSettle(tester);
        expect(Scrollable.of(tester.element(first)), same(page));
        expect(page.position.pixels, 10);
        expect(height(), closeTo(originalHeight, 1));
        expect(tester.getRect(first), firstRect);
        expect(tester.getRect(second), secondRect);

        final handle = find.byKey(const ValueKey('drag-category-social'));
        final start = tester.getCenter(handle);
        final drag = await tester.startGesture(start);
        await tester.pump();
        await drag.moveBy(const Offset(0, 30));
        await tester.pump();
        await drag.moveTo(Offset(start.dx, size.height - 2));
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(page.position.pixels, greaterThan(10));
        await drag.up();
        await tester.pumpAndSettle();
        page.position.jumpTo(10);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await _flushFontsAndSettle(tester);
        expect(page.position.pixels, 10);
        expect(tester.getRect(first), firstRect);
        expect(tester.getRect(second), secondRect);
      });
    }

    testWidgets('Sort and reorder fit a narrow phone at double text scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: SettingsScreen(
            repository: repository,
            initialCategory: SettingsCategory.appCategories,
            openInitialCategory: true,
          ),
        ),
      );
      await _flushFontsAndSettle(tester);
      final firstCategory = find.byKey(
        const ValueKey('settings-app-category-messaging'),
      );
      final originalRow = tester.getRect(firstCategory);
      await tester.tap(find.byKey(const ValueKey('settings-sort-categories')));
      await _flushFontsAndSettle(tester);
      expect(find.byType(BottomSheet), findsNothing);
      final current = find.byKey(const ValueKey('category-sort-defaultOrder'));
      expect(
        tester.widget<CheckedPopupMenuItem<AppCategorySort>>(current).checked,
        isTrue,
      );
      final custom = find.byKey(const ValueKey('category-sort-custom'));
      await tester.ensureVisible(custom);
      await tester.pumpAndSettle();
      await tester.tap(custom);
      await _flushFontsAndSettle(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        find.byKey(const ValueKey('settings-add-app-category')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('category-actions-messaging')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('drag-category-messaging')),
        findsOneWidget,
      );
      expect(tester.getRect(firstCategory), originalRow);
      await tester.tap(find.text('Cancel'));
      await _flushFontsAndSettle(tester);
      expect(
        find.byKey(const ValueKey('category-actions-messaging')),
        findsOneWidget,
      );
      expect(repository.categorySort, AppCategorySort.defaultOrder);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Settings Move In changes counts and reorders categories immediately',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: SettingsScreen(
              repository: repository,
              initialCategory: SettingsCategory.appCategories,
              openInitialCategory: true,
            ),
          ),
        );
        await _flushFontsAndSettle(tester);
        Finder tile(String id) =>
            find.byKey(ValueKey('settings-app-category-$id'));
        final add = find.byKey(const ValueKey('settings-add-app-category'));
        final heading = find.text('APP CATEGORIES');
        final badge = find.byKey(const ValueKey('app-category-count'));
        expect(
          tester.getRect(badge).left - tester.getRect(heading).right,
          closeTo(8, 0.1),
        );
        expect(find.text('Move In'), findsNothing);
        expect(
          tester.getTopLeft(add).dy,
          lessThan(tester.getTopLeft(tile('messaging')).dy),
        );
        await tester.tap(
          find.byKey(const ValueKey('settings-sort-categories')),
        );
        await _flushFontsAndSettle(tester);
        expect(
          tester.getTopLeft(find.text('Default')).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(find.text('Sort')).dy),
        );
        await tester.tap(find.byKey(const ValueKey('category-sort-mostApps')));
        await _flushFontsAndSettle(tester);
        expect(
          tester.getTopLeft(tile('finance')).dy,
          lessThan(tester.getTopLeft(tile('social')).dy),
        );
        await tester.tap(find.byKey(const ValueKey('category-actions-social')));
        await _flushFontsAndSettle(tester);
        for (final entry in {
          'Move In': Icons.drive_file_move_outline,
          'Edit': Icons.edit_outlined,
          'Delete': Icons.delete_outline_rounded,
        }.entries) {
          final icon = find.byIcon(entry.value);
          final text = find.text(entry.key);
          expect(
            tester.getRect(icon).right,
            lessThan(tester.getRect(text).left),
          );
          expect(
            tester.getCenter(icon).dy,
            closeTo(tester.getCenter(text).dy, 1),
          );
        }
        await tester.tap(find.text('Move In'));
        await _flushFontsAndSettle(tester);
        expect(find.text('Instagram'), findsNothing);
        await tester.tap(find.text('WhatsApp'));
        await tester.pump();
        await tester.tap(find.text('MyBank'));
        await tester.pump();
        await tester.ensureVisible(find.text('Move In (2)'));
        await tester.tap(find.text('Move In (2)'));
        await _flushFontsAndSettle(tester);
        expect(
          find.descendant(of: tile('social'), matching: find.text('3 apps')),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(tile('social')).dy,
          lessThan(tester.getTopLeft(tile('finance')).dy),
        );
        expect(
          tester.getTopLeft(add).dy,
          lessThan(tester.getTopLeft(tile('social')).dy),
        );
        expect(repository.schedules, isEmpty);
        expect(repository.historyApps, isEmpty);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('Custom order cancels drafts and saves shared quick chips', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1024, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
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
      Future<void> reorder() async {
        await tester.tap(
          find.byKey(const ValueKey('settings-sort-categories')),
        );
        await _flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('category-sort-custom')));
        await _flushFontsAndSettle(tester);
        expect(find.byKey(const ValueKey('drag-category-all')), findsNothing);
        final handle = find.byKey(const ValueKey('drag-category-productivity'));
        final first = find.byKey(const ValueKey('drag-category-messaging'));
        await tester.timedDrag(
          handle,
          tester.getCenter(first) -
              tester.getCenter(handle) -
              const Offset(0, 12),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(handle).dy,
          lessThan(tester.getTopLeft(first).dy),
        );
      }

      await reorder();
      await tester.tap(find.text('Cancel'));
      await _flushFontsAndSettle(tester);
      expect(repository.editableAppCategories.first.id, 'messaging');
      await reorder();
      await tester.tap(find.text('Save'));
      await _flushFontsAndSettle(tester);
      expect(repository.editableAppCategories.first.id, 'productivity');
      expect(
        find.byKey(const ValueKey('category-actions-productivity')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('drag-category-productivity')),
        findsNothing,
      );
      for (final screen in [
        AddAppsScreen(repository: repository),
        AddAppsScreen(repository: repository, historyManagement: true),
        BulkApplyScreen(repository: repository),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            key: ObjectKey(screen),
            theme: AppTheme.darkTheme,
            home: screen,
          ),
        );
        await _flushFontsAndSettle(tester);
        double left(String id) =>
            tester.getTopLeft(find.byKey(ValueKey('app-category-$id'))).dx;
        expect(left('all'), lessThan(left('productivity')));
        expect(left('productivity'), lessThan(left('messaging')));
        expect(find.byKey(const ValueKey('app-category-social')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('app-category-more')));
        await _flushFontsAndSettle(tester);
        expect(find.text('Social'), findsOneWidget);
        await tester.tap(find.text('Social'));
        await _flushFontsAndSettle(tester);
        expect(left('productivity'), lessThan(left('social')));
        expect(
          find.byKey(const ValueKey('app-category-messaging')),
          findsNothing,
        );
      }
    });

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
        final socialMenu = find.byKey(
          const ValueKey('category-actions-social'),
        );
        await tester.ensureVisible(socialMenu);
        await tester.tap(socialMenu);
        await _flushFontsAndSettle(tester);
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
        await tester.tap(socialMenu);
        await _flushFontsAndSettle(tester);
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
