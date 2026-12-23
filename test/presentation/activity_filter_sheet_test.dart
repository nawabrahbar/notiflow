// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/activity_filter_sheet.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  const primary = ActivityAppKey(packageName: 'hidden.package');
  const clone = ActivityAppKey(packageName: 'hidden.package', userId: 10);
  const options = [
    ActivityFilterApp(key: primary, displayName: 'Messages'),
    ActivityFilterApp(
      key: clone,
      displayName: 'Messages',
      profileName: 'Cloned',
    ),
  ];

  Future<ActivityFilters?> open(
    WidgetTester tester, {
    required ActivityFilters initial,
    required bool isDigest,
    List<ActivityFilterApp> apps = options,
    Size size = const Size(390, 844),
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ActivityFilters? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: brightness == Brightness.dark
            ? AppTheme.darkTheme
            : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showActivityFilterSheet(
                  context,
                  initial: initial,
                  apps: apps,
                  isDigest: isDigest,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
    return result;
  }

  Future<void> tapVisible(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  for (final scenario in [
    (
      name: 'light phone',
      size: const Size(390, 844),
      scale: 1.0,
      brightness: Brightness.light,
    ),
    (
      name: 'dark phone',
      size: const Size(390, 844),
      scale: 1.0,
      brightness: Brightness.dark,
    ),
    (
      name: 'large text',
      size: const Size(360, 780),
      scale: 2.0,
      brightness: Brightness.light,
    ),
    (
      name: 'tablet',
      size: const Size(800, 1200),
      scale: 1.0,
      brightness: Brightness.light,
    ),
  ]) {
    testWidgets(
      'Activity filter uses shared sheet styling on ${scenario.name}',
      (tester) async {
        await open(
          tester,
          initial: ActivityFilters(),
          isDigest: true,
          size: scenario.size,
          scale: scenario.scale,
          brightness: scenario.brightness,
        );
        final heading = tester.widget<Text>(find.text('APPS'));
        final theme = Theme.of(tester.element(find.text('APPS')));
        expect(heading.style?.fontSize, theme.textTheme.bodySmall?.fontSize);
        expect(heading.style?.fontWeight, FontWeight.w700);
        expect(
          tester.getTopLeft(find.text('Unread only')).dy,
          lessThan(tester.getTopLeft(find.text('APPS')).dy),
        );
        expect(
          tester.getTopLeft(find.text('APPS')).dy,
          lessThan(tester.getTopLeft(find.text('DATE')).dy),
        );
        final appName = tester.widget<Text>(find.text('Messages').first);
        expect(appName.style?.fontSize, theme.textTheme.bodyMedium?.fontSize);
        expect(appName.style?.fontWeight, FontWeight.w400);
        final icon = find.byKey(
          const ValueKey('filter-app-icon-hidden.package-0'),
        );
        expect(tester.getSize(icon), const Size(32, 32));
        final decoration =
            tester.widget<Container>(icon).decoration! as BoxDecoration;
        expect(decoration.borderRadius, BorderRadius.circular(9));
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          lessThanOrEqualTo(scenario.size.height * .85),
        );
        final applyPosition = tester.getTopLeft(find.text('Apply'));
        expect(find.text('Apply').hitTestable(), findsOneWidget);
        await tester.ensureVisible(find.text('Custom range'));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('Apply')), applyPosition);
        expect(find.text('Apply').hitTestable(), findsOneWidget);
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -5000),
        );
        await tester.pumpAndSettle();
        final applyButton = find.byKey(
          const ValueKey('activity-filter-apply-fab'),
        );
        final applySpace = find.byKey(
          const ValueKey('activity-filter-apply-space'),
        );
        expect(tester.getRect(applyButton), tester.getRect(applySpace));
        final clearButton = find.widgetWithText(OutlinedButton, 'Clear');
        final cancelButton = find.widgetWithText(OutlinedButton, 'Cancel');
        expect(
          tester.getSize(applyButton).height,
          tester.getSize(clearButton).height,
        );
        expect(
          tester.getSize(applyButton).height,
          tester.getSize(cancelButton).height,
        );
        expect(tester.getSize(applyButton).height, greaterThanOrEqualTo(48));
        expect(
          tester.getSize(applyButton).width,
          lessThanOrEqualTo(tester.getSize(cancelButton).width),
        );
        expect(find.text('Clear').hitTestable(), findsOneWidget);
        expect(find.text('Cancel').hitTestable(), findsOneWidget);
        expect(find.text('Apply').hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(find.text('Apply')), applyPosition);
        if (scenario.scale == 1) {
          expect(
            tester.getRect(find.widgetWithText(OutlinedButton, 'Clear')).right,
            lessThanOrEqualTo(
              tester
                  .getRect(find.widgetWithText(OutlinedButton, 'Cancel'))
                  .left,
            ),
          );
          expect(
            tester.getRect(find.widgetWithText(OutlinedButton, 'Cancel')).right,
            lessThanOrEqualTo(tester.getRect(applyButton).left),
          );
        }
        expect(find.text('Clear'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Apply'), findsOneWidget);
        final clear = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Clear'),
        );
        final apply = tester.widget<FloatingActionButton>(
          find.byKey(const ValueKey('activity-filter-apply-fab')),
        );
        expect(
          clear.style?.padding?.resolve({}),
          const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        );
        expect(
          apply.extendedPadding,
          const EdgeInsets.symmetric(horizontal: 16),
        );
        expect(
          apply.shape,
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        );
        expect(apply.child, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Apps section collapses without losing selected profiles', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    ActivityFilters? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showActivityFilterSheet(
                  context,
                  initial: ActivityFilters(),
                  apps: options,
                  isDigest: false,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('activity-filter-apps-toggle'));
    expect(
      tester.getSemantics(toggle),
      isSemantics(
        isButton: true,
        hasExpandedState: true,
        isExpanded: true,
        value: 'All apps',
      ),
    );
    expect(find.text('APPS'), findsOneWidget);
    final appsPanel = find.byKey(const ValueKey('activity-filter-apps-panel'));
    expect(appsPanel, findsOneWidget);
    expect(find.text('Select apps'), findsNothing);
    final expandedIcon = find.descendant(
      of: toggle,
      matching: find.byIcon(Icons.keyboard_arrow_up_rounded),
    );
    expect(expandedIcon, findsOneWidget);
    expect(
      tester.getCenter(expandedIcon).dy,
      tester.getCenter(find.text('APPS')).dy,
    );
    expect(
      tester.getTopLeft(expandedIcon).dx,
      greaterThanOrEqualTo(tester.getTopRight(find.text('APPS')).dx),
    );
    expect(tester.getRect(expandedIcon).right, tester.getRect(toggle).right);
    expect(find.text('Cloned'), findsOneWidget);
    expect(find.text('All apps'), findsNothing);
    expect(
      find.text('Select apps, or leave all unselected for all apps.'),
      findsNothing,
    );
    await tester.tap(find.text('Cloned'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(toggle),
      isSemantics(
        isButton: true,
        hasExpandedState: true,
        isExpanded: false,
        value: '1 selected',
      ),
    );
    expect(find.text('Cloned'), findsNothing);
    expect(appsPanel, findsNothing);
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('Select apps'), findsNothing);
    expect(
      find.descendant(
        of: toggle,
        matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(appsPanel, findsOneWidget);
    final cloneTile = find.ancestor(
      of: find.text('Cloned'),
      matching: find.byType(CheckboxListTile),
    );
    expect(tester.widget<CheckboxListTile>(cloneTile).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tapVisible(tester, 'Apply');
    expect(result!.apps, {clone});
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('Apps section communicates when no apps are available', (
    tester,
  ) async {
    await open(tester, initial: ActivityFilters(), isDigest: false, apps: []);
    expect(find.text('No apps available.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-filter-apps-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('No apps available'), findsNothing);
    expect(find.text('No apps available.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final count in [10, 11, 15, 16]) {
    testWidgets('App search threshold with $count profiles', (tester) async {
      final apps = List.generate(
        count,
        (index) => ActivityFilterApp(
          key: ActivityAppKey(packageName: 'example.$index'),
          displayName: 'App ${index.toString().padLeft(2, '0')}',
        ),
      );
      await open(
        tester,
        initial: ActivityFilters(),
        isDigest: false,
        apps: apps,
      );
      final search = find.byKey(const ValueKey('activity-filter-app-search'));
      expect(search, count > 15 ? findsOneWidget : findsNothing);
      expect(find.byType(CheckboxListTile), findsNWidgets(10));
      expect(find.byType(Scrollbar), findsNothing);
      expect(find.text('App 10'), findsNothing);
      if (count > 10) {
        await tapVisible(tester, '+ more');
        expect(find.byType(CheckboxListTile), findsNWidgets(count));
        expect(find.text('+ more'), findsNothing);
      } else {
        expect(find.text('+ more'), findsNothing);
      }
      if (count > 15) {
        await tester.ensureVisible(search);
        await tester.pumpAndSettle();
        await tester.enterText(search, 'not found');
        await tester.pumpAndSettle();
        expect(search, findsOneWidget);
        expect(find.text('No matching apps.'), findsOneWidget);
        await tester.enterText(search, 'app 00');
        await tester.pumpAndSettle();
        expect(search, findsOneWidget);
        expect(find.text('App 00'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('A cloned profile counts as a separate searchable row', (
    tester,
  ) async {
    final apps = [
      ...options,
      ...List.generate(
        14,
        (index) => ActivityFilterApp(
          key: ActivityAppKey(packageName: 'example.$index'),
          displayName: 'App $index',
        ),
      ),
    ];
    await open(tester, initial: ActivityFilters(), isDigest: false, apps: apps);
    final search = find.byKey(const ValueKey('activity-filter-app-search'));
    expect(search, findsOneWidget);
    await tester.enterText(search, 'messages');
    await tester.pumpAndSettle();
    expect(find.text('Messages'), findsNWidgets(2));
    expect(find.text('Cloned'), findsOneWidget);
  });

  testWidgets('Search and batches preserve selections across 100 apps', (
    tester,
  ) async {
    ActivityFilters? result;
    final apps = [
      ...options,
      ...List.generate(
        100,
        (index) => ActivityFilterApp(
          key: ActivityAppKey(packageName: 'example.$index'),
          displayName: 'App ${index.toString().padLeft(3, '0')}',
        ),
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showActivityFilterSheet(
                  context,
                  initial: ActivityFilters(),
                  apps: apps,
                  isDigest: false,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('activity-filter-app-search'));
    await tester.ensureVisible(find.text('DATE'));
    await tester.pumpAndSettle();
    expect(find.text('DATE').hitTestable(), findsOneWidget);
    await tester.ensureVisible(search);
    await tester.pumpAndSettle();
    final appPanel = find.byKey(const ValueKey('activity-filter-apps-panel'));
    final initialHeight = tester.getSize(appPanel).height;
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(10));
    expect(find.text('App 009'), findsOneWidget);
    expect(find.text('App 010'), findsNothing);
    expect(find.text('App 099'), findsNothing);
    await tapVisible(tester, '+ more');
    expect(tester.getSize(appPanel).height, greaterThan(initialHeight));
    expect(find.byType(CheckboxListTile), findsNWidgets(20));
    expect(find.text('App 019'), findsOneWidget);
    expect(find.text('App 020'), findsNothing);
    await tapVisible(tester, 'App 019');
    final expandedHeight = tester.getSize(appPanel).height;
    await tapVisible(tester, '+ more');
    expect(tester.getSize(appPanel).height, greaterThan(expandedHeight));
    expect(find.byType(CheckboxListTile), findsNWidgets(30));
    expect(find.text('App 029'), findsOneWidget);
    expect(find.text('App 030'), findsNothing);
    await tester.ensureVisible(search);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'mEsSaGeS');
    await tester.pumpAndSettle();
    expect(find.text('Messages'), findsNWidgets(2));
    await tester.tap(find.text('Cloned'));
    await tester.pumpAndSettle();
    await tester.enterText(search, 'app 099');
    await tester.pumpAndSettle();
    await tester.tap(find.text('App 099'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(find.byType(CheckboxListTile), findsNWidgets(10));
    await tester.enterText(search, 'messages');
    await tester.pumpAndSettle();
    final cloneTile = find.ancestor(
      of: find.text('Cloned'),
      matching: find.byType(CheckboxListTile),
    );
    expect(tester.widget<CheckboxListTile>(cloneTile).value, isTrue);
    final toggle = find.byKey(const ValueKey('activity-filter-apps-toggle'));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(toggle.hitTestable(), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'messages');
    expect(tester.widget<CheckboxListTile>(cloneTile).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tapVisible(tester, 'Apply');
    expect(result!.apps, {
      clone,
      const ActivityAppKey(packageName: 'example.19'),
      const ActivityAppKey(packageName: 'example.99'),
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('App search stays usable with keyboard and enlarged text', (
    tester,
  ) async {
    final apps = List.generate(
      20,
      (index) => ActivityFilterApp(
        key: ActivityAppKey(packageName: 'example.$index'),
        displayName: 'Long app name $index',
      ),
    );
    await open(
      tester,
      initial: ActivityFilters(),
      isDigest: false,
      apps: apps,
      size: const Size(360, 780),
      scale: 2,
      brightness: Brightness.dark,
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('activity-filter-app-search'));
    await tester.ensureVisible(search);
    await tester.pumpAndSettle();
    expect(tester.getRect(search).bottom, lessThanOrEqualTo(480));
    await tester.enterText(search, 'name 19');
    await tester.pumpAndSettle();
    expect(find.text('Long app name 19'), findsOneWidget);
    await tester.ensureVisible(find.text('Long app name 19'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Long app name 19'));
    await tester.pumpAndSettle();
    expect(find.text('Apply').hitTestable(), findsOneWidget);
    expect(tester.getRect(find.text('Apply')).bottom, lessThanOrEqualTo(480));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Unread only at the top remains selectable on Digest', (
    tester,
  ) async {
    await open(tester, initial: ActivityFilters(), isDigest: true);
    final checkbox = find.widgetWithText(CheckboxListTile, 'Unread only');
    expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
    await tester.tap(find.text('Unread only'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(checkbox).value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Unread can be applied without scrolling through apps', (
    tester,
  ) async {
    ActivityFilters? result;
    final apps = List.generate(
      20,
      (index) => ActivityFilterApp(
        key: ActivityAppKey(packageName: 'app.$index'),
        displayName: 'App $index',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showActivityFilterSheet(
                  context,
                  initial: ActivityFilters(),
                  apps: apps,
                  isDigest: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unread only'));
    await tester.tap(find.text('Apply').hitTestable());
    await tester.pumpAndSettle();
    expect(result?.unreadOnly, isTrue);
    expect(result?.apps, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Activity filter keeps long app names usable at large text', (
    tester,
  ) async {
    const longName = 'A very long application display name that must wrap';
    await open(
      tester,
      initial: ActivityFilters(),
      isDigest: false,
      apps: const [ActivityFilterApp(key: primary, displayName: longName)],
      size: const Size(360, 780),
      scale: 2,
    );
    await tapVisible(tester, longName);
    final checkbox = find.ancestor(
      of: find.text(longName),
      matching: find.byType(CheckboxListTile),
    );
    expect(tester.widget<CheckboxListTile>(checkbox).value, isTrue);
    await tester.ensureVisible(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Date presets use compact accessible rows at ${scale}x', (
      tester,
    ) async {
      await open(
        tester,
        initial: ActivityFilters(),
        isDigest: false,
        scale: scale,
      );
      for (final label in [
        'All',
        'Today',
        'Last 7 days',
        'Last 30 days',
        'Custom range',
      ]) {
        final tile = find.ancestor(
          of: find.text(label),
          matching: find.byType(RadioListTile<ActivityDatePreset>),
        );
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
        if (scale == 1 && label != 'Custom range') {
          expect(tester.getSize(tile).height, 48);
        }
      }
      await tapVisible(tester, 'Last 7 days');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('applies independent selections and preserves hidden unread', (
    tester,
  ) async {
    final initial = ActivityFilters(unreadOnly: true);
    ActivityFilters? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showActivityFilterSheet(
                  context,
                  initial: initial,
                  apps: options,
                  isDigest: false,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('hidden.package'), findsNothing);
    expect(find.text('Primary profile'), findsNothing);
    expect(find.text('Original'), findsNothing);
    final cloneLabel = find.text('Cloned');
    expect(cloneLabel, findsOneWidget);
    expect(
      tester.widget<Text>(cloneLabel).style?.fontSize,
      Theme.of(tester.element(cloneLabel)).textTheme.bodySmall?.fontSize,
    );
    expect(find.text('Unread only'), findsNothing);
    await tester.tap(cloneLabel);
    await tester.pumpAndSettle();
    await tapVisible(tester, 'Last 7 days');
    await tapVisible(tester, 'Apply');
    expect(result!.apps, {clone});
    expect(result!.datePreset, ActivityDatePreset.last7Days);
    expect(result!.unreadOnly, isTrue);
    expect(initial.apps, isEmpty);
  });

  testWidgets('clear resets draft and cancel or back returns null', (
    tester,
  ) async {
    ActivityFilters? result = ActivityFilters();
    final initial = ActivityFilters(apps: {primary}, unreadOnly: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showActivityFilterSheet(
                  context,
                  initial: initial,
                  apps: options,
                  isDigest: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tapVisible(tester, 'Clear');
    expect(initial.apps, {primary});
    await tapVisible(tester, 'Apply');
    expect(result!.hasActiveFor(isDigest: true), isFalse);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tapVisible(tester, 'Cancel');
    expect(result, isNull);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets(
    'missing selected apps remain selectable and sheet respects sizing',
    (tester) async {
      await open(
        tester,
        initial: ActivityFilters(apps: {clone}),
        isDigest: true,
        apps: [],
        size: const Size(800, 1200),
        scale: 2,
        brightness: Brightness.dark,
      );
      expect(find.text('App name unavailable'), findsOneWidget);
      expect(find.text('Profile 10'), findsOneWidget);
      await tester.tap(find.text('Profile 10'));
      await tester.pumpAndSettle();
      expect(find.text('Profile 10'), findsOneWidget);
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        lessThanOrEqualTo(1200 * .85),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('custom range picker applies a localized inclusive range', (
    tester,
  ) async {
    final now = DateTime.now();
    final range = DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month, 2),
    );
    ActivityFilters? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showActivityFilterSheet(
                  context,
                  initial: ActivityFilters(customRange: range),
                  apps: options,
                  isDigest: false,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tapVisible(tester, 'Custom range');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining(' – '), findsOneWidget);
    await tapVisible(tester, 'Apply');
    expect(result!.datePreset, ActivityDatePreset.custom);
    expect(result!.customRange, range);
  });

  testWidgets('barrier dismissal discards draft on an enlarged phone', (
    tester,
  ) async {
    await open(
      tester,
      initial: ActivityFilters(apps: {primary}),
      isDigest: false,
      scale: 2,
    );
    await tester.ensureVisible(find.text('Messages').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Messages').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Filter activity'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
