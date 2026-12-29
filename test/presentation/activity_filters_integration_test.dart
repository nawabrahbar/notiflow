import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/activity_screen.dart';
import 'package:notification_handler/presentation/screens/main_navigation_shell.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/theme/presentation_motion.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:notification_handler/presentation/widgets/stitch_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'new_screens_test.dart' show MockPlatformService, flushFontsAndSettle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');
  late ScheduleRepository repository;
  late List<Map<String, dynamic>> events;
  late List<Map<String, dynamic>> deletes;
  late List<Map<String, dynamic>> reviews;
  late bool failReconciliation;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    activityFilters.value = ActivityFilters();
    final platform = MockPlatformService();
    PlatformFactory.mockPlatformService = platform;
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1, 12);
    events = [
      {
        'id': '1',
        'packageName': 'example.chat',
        'appName': 'Chat',
        'userId': 0,
        'title': 'Today message',
        'message': 'One',
        'timestampMs': now.millisecondsSinceEpoch,
        'isBlocked': true,
        'windowId': 7,
        'digestRead': false,
        'digestRevision': 1,
        'activityRevision': 11,
        'hiddenSummaryVersions': [],
      },
      {
        'id': '2',
        'packageName': 'example.chat',
        'appName': 'Chat',
        'userId': 0,
        'title': 'Yesterday message',
        'message': 'Two',
        'timestampMs': yesterday.millisecondsSinceEpoch,
        'isBlocked': true,
        'windowId': 7,
        'digestRead': false,
        'digestRevision': 1,
        'activityRevision': 12,
        'hiddenSummaryVersions': [],
      },
      {
        'id': '3',
        'packageName': 'example.chat',
        'appName': 'Chat',
        'userId': 10,
        'title': 'Cloned message',
        'message': 'Three',
        'timestampMs': now
            .subtract(const Duration(minutes: 1))
            .millisecondsSinceEpoch,
        'isBlocked': true,
        'windowId': 8,
        'digestRead': false,
        'digestRevision': 1,
        'activityRevision': 13,
        'hiddenSummaryVersions': [],
      },
      {
        'id': '4',
        'packageName': 'example.mail',
        'appName': 'Mail',
        'userId': 0,
        'title': 'Allowed message',
        'message': 'Four',
        'timestampMs': now
            .subtract(const Duration(minutes: 2))
            .millisecondsSinceEpoch,
        'isBlocked': false,
        'activityRevision': 14,
        'hiddenSummaryVersions': [],
      },
    ];
    deletes = [];
    reviews = [];
    failReconciliation = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getActivityLog':
              return jsonEncode(events);
            case 'getDigest':
              return jsonEncode([
                for (final id in [7, 8])
                  if (events.any((event) => event['windowId'] == id))
                    {
                      'id': id,
                      'packageName': 'example.chat',
                      'appName': 'Chat',
                      'startMs': yesterday.millisecondsSinceEpoch,
                      'endMs': now.millisecondsSinceEpoch,
                      'reviewed': events
                          .where((event) => event['windowId'] == id)
                          .every((event) => event['digestRead'] == true),
                      'isPriority': false,
                      'events': events
                          .where((event) => event['windowId'] == id)
                          .toList(),
                    },
              ]);
            case 'markDigestReviewed':
              final args = Map<String, dynamic>.from(call.arguments as Map);
              reviews.add(args);
              for (final version in args['events'] as List) {
                final id = (version as Map)['id'].toString();
                final event = events.firstWhere((event) => event['id'] == id);
                if (event['digestRevision'] == version['revision']) {
                  event['digestRead'] = true;
                  event['activityRevision'] =
                      (event['activityRevision'] as int) + 1;
                }
              }
              return null;
            case 'deleteActivityEventVersions':
              final args = Map<String, dynamic>.from(call.arguments as Map);
              deletes.add(args);
              final removed = <String>[];
              final stale = <String>[];
              for (final value in args['events'] as List) {
                final version = value as Map;
                final id = version['id'].toString();
                final matches = events.where((event) => event['id'] == id);
                if (matches.isNotEmpty &&
                    matches.first['activityRevision'] == version['revision']) {
                  events.remove(matches.first);
                  removed.add(id);
                } else {
                  stale.add(id);
                }
              }
              final result = {'deletedIds': removed, 'staleIds': stale};
              if (failReconciliation) {
                throw PlatformException(
                  code: 'ACTIVITY_RECONCILIATION_ERROR',
                  details: result,
                );
              }
              return result;
          }
          return null;
        });
    repository = ScheduleRepository(platformService: platform);
    await repository.initialize();
  });

  tearDown(() {
    repository.dispose();
    activityFilters.value = ActivityFilters();
    AppToast.hide();
    PlatformFactory.mockPlatformService = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> showActivity(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    bool embedded = false,
    bool dark = false,
    double scale = 1,
    bool disableAnimations = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: disableAnimations,
              ),
          child: AppToastHost(child: child!),
        ),
        home: embedded
            ? MainNavigationShell(
                repository: repository,
                initialIndex: MainNavigationShell.activityTab,
              )
            : ActivityScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
  }

  testWidgets(
    'Activity search animates and composes with filters across tabs',
    (tester) async {
      await showActivity(tester);
      final search = find.byKey(const ValueKey('activity-open-search'));
      final filter = find.byKey(const ValueKey('activity-open-filters'));
      final initialX = tester.getCenter(search).dx;
      expect(
        tester.getCenter(search).dx,
        lessThan(tester.getCenter(filter).dx),
      );
      await tester.tap(search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final capsule = find.byKey(const ValueKey('activity-search-capsule'));
      final initialWidth = tester.getSize(capsule).width;
      final filterX = tester.getCenter(filter).dx;
      expect(tester.widget<Opacity>(
        find.byKey(const ValueKey('activity-search-field-opacity')),
      ).opacity, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getSize(capsule).width, greaterThan(initialWidth));
      expect(tester.getCenter(search).dx, lessThan(initialX));
      expect(tester.getCenter(filter).dx, filterX);
      await tester.pumpAndSettle();
      expect(find.text('Activity Log'), findsNothing);
      final field = find.byKey(const ValueKey('activity-search-field'));
      await tester.enterText(field, 'TODAY');
      await tester.pumpAndSettle();
      expect(find.text('Today message'), findsOneWidget);
      expect(find.text('Yesterday message'), findsNothing);

      activityFilters.value = ActivityFilters(
        datePreset: ActivityDatePreset.today,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-clear-filters')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('activity-clear-filters')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, 'TODAY');
      expect(find.text('Today message'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('activity-filter-allowed')));
      await tester.tap(find.byKey(const ValueKey('activity-filter-allowed')));
      await tester.pumpAndSettle();
      expect(find.text('No search results'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('activity-filter-digest')));
      await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
      await tester.pumpAndSettle();
      expect(find.text('No search results'), findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, 'TODAY');
      await tester.tap(find.byKey(const ValueKey('clear-visible')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('activity-search-field')), findsNothing);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('activity-search-field')), findsNothing);
    },
  );

  testWidgets('Activity search capsule reverses open and interrupted states', (
    tester,
  ) async {
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    final openedField = tester.widget<TextField>(
      find.byKey(const ValueKey('activity-search-field')),
    );
    expect(openedField.focusNode!.hasFocus, isTrue);
    openedField.focusNode!.unfocus();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final capsule = find.byKey(const ValueKey('activity-search-capsule'));
    final wideWidth = tester.getSize(capsule).width;
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(capsule).width, lessThan(wideWidth));
    await tester.pumpAndSettle();
    expect(find.text('Activity Log'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final expandedWidth = tester.getSize(capsule).width;
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('activity-search-field')),
    );
    field.focusNode!.unfocus();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getSize(capsule).width, lessThan(expandedWidth));
    await tester.pumpAndSettle();
    expect(capsule, findsNothing);
    expect(find.text('Activity Log'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-open-search')), findsOneWidget);
  });

  testWidgets('Embedded Activity search persists when changing tabs', (
    tester,
  ) async {
    await showActivity(tester, embedded: true, size: const Size(1024, 1100));
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('activity-search-field'));
    await tester.enterText(field, 'Mail');
    await tester.pumpAndSettle();
    expect(find.textContaining('Allowed message'), findsOneWidget);
    expect(find.textContaining('Today message'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('activity-filter-silenced')));
    await tester.pumpAndSettle();
    expect(find.text('No search results'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-filter-allowed')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Allowed message'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, 'Mail');
  });

  testWidgets('Activity search honors reduced motion and empty focus loss', (
    tester,
  ) async {
    await showActivity(tester, disableAnimations: true, dark: true, scale: 1.3);
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-search-capsule')), findsNothing);
    expect(find.byKey(const ValueKey('activity-search-field')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-open-filters')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-search-field')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Search waits for the latest text and guards stale results', (
    tester,
  ) async {
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('activity-search-field'));
    await tester.enterText(field, 'yesterday');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.enterText(field, 'today');
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Today message'), findsOneWidget);
    expect(find.text('Yesterday message'), findsOneWidget);
    await tester.tap(find.text('Clear Log'));
    await tester.pump();
    expect(find.byType(BottomSheet), findsNothing);
    await tester.pump(const Duration(milliseconds: 51));
    await tester.pumpAndSettle();
    expect(find.text('Yesterday message'), findsNothing);
    expect(find.text('Today message'), findsOneWidget);
    await tester.enterText(field, 'no match');
    await tester.pump();
    await tester.enterText(field, '');
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Yesterday message'), findsOneWidget);
    expect(find.text('No search results'), findsNothing);
  });

  testWidgets('Search limits Clear Log to matching records', (tester) async {
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('activity-search-field')),
      'Today',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear Log'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Only search results are included.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('clear-activity-all-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Only search results are included.'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('confirm-clear-all-activity')));
    await tester.pumpAndSettle();
    expect(deletes.single['events'], hasLength(1));
    expect((deletes.single['events'] as List).single['id'].toString(), '1');
  });

  testWidgets('Applying filter through the sheet keeps the search query', (
    tester,
  ) async {
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('activity-search-field'));
    await tester.enterText(field, 'message');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-open-filters')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Apply filters'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'message');
    expect(find.text('Yesterday message'), findsNothing);
    expect(find.text('Today message'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-clear-filters')), findsOneWidget);
  });

  testWidgets('Search applies to History and matches sender and subtext', (
    tester,
  ) async {
    events[2]['isHistoryOnly'] = true;
    events[2]['senderName'] = 'Samantha';
    events[2]['subText'] = 'Project notes';
    await showActivity(tester, size: const Size(800, 1200));
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('activity-search-field'));
    await tester.enterText(field, 'samantha');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-filter-history')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cloned message'), findsOneWidget);
    await tester.enterText(field, 'project notes');
    await tester.pumpAndSettle();
    expect(find.textContaining('Cloned message'), findsOneWidget);
  });

  for (final config in [
    (size: const Size(390, 844), dark: false, scale: 1.0),
    (size: const Size(360, 800), dark: false, scale: 2.0),
    (size: const Size(800, 1200), dark: true, scale: 1.3),
    (size: const Size(1024, 1100), dark: false, scale: 1.3),
  ]) {
    testWidgets('Search header fits with active filters at $config', (
      tester,
    ) async {
      activityFilters.value = ActivityFilters(datePreset: ActivityDatePreset.today);
      await showActivity(
        tester,
        size: config.size,
        dark: config.dark,
        scale: config.scale,
      );
      await tester.tap(find.byKey(const ValueKey('activity-open-search')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('activity-search-field')), findsOneWidget);
      expect(find.byKey(const ValueKey('activity-clear-filters')), findsOneWidget);
      final surface = find.byKey(const ValueKey('frosted-search-compact-surface'));
      final filterOutline = find.byKey(const ValueKey('activity-filter-outline'));
      expect(tester.getSize(surface).height, tester.getSize(filterOutline).height);
      expect(tester.getCenter(surface).dy, tester.getCenter(filterOutline).dy);
      expect(
        tester.getCenter(find.text('Search Activity')).dy,
        closeTo(tester.getCenter(surface).dy, 1),
      );
      expect(
        tester.getCenter(find.byIcon(Icons.search_rounded)).dy,
        closeTo(tester.getCenter(surface).dy, 1),
      );
      await tester.enterText(
        find.byKey(const ValueKey('activity-search-field')),
        'mail',
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(surface).height, tester.getSize(filterOutline).height);
      expect(
        tester.getCenter(find.byType(EditableText)).dy,
        closeTo(tester.getCenter(surface).dy, 1),
      );
      expect(tester.getSize(find.byKey(const ValueKey('clear-visible'))).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });
  }

  for (final blocked in [false, true]) {
    testWidgets(
      'Activity ${blocked ? 'Silenced' : 'Allowed'} groups respect intervening activity',
      (tester) async {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        events = [
          for (var i = 0; i < 4; i++)
            {
              'id': '$i',
              'packageName': i == 2 ? 'example.other' : 'example.chat',
              'appName': i == 2 ? 'Other app' : 'Chat',
              'title': 'Conversation',
              'message': 'Message $i',
              'timestampMs': timestamp - i * 60000,
              'isBlocked': i == 2 ? !blocked : blocked,
              'activityRevision': i,
            },
        ];
        await showActivity(tester, size: const Size(800, 1200), dark: blocked);
        final tab = find.byKey(
          ValueKey('activity-filter-${blocked ? 'silenced' : 'allowed'}'),
        );
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await flushFontsAndSettle(tester);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Dismissible &&
                widget.key == ValueKey('log-example.chat|${timestamp - 60000}'),
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Dismissible &&
                widget.key ==
                    ValueKey('log-example.chat|${timestamp - 3 * 60000}'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('2 messages'), findsOneWidget);
        expect(find.text('Other app'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('App filters exclude nonmatching events before grouping', (
    tester,
  ) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    events = [
      for (var i = 0; i < 3; i++)
        {
          'id': '$i',
          'packageName': i == 1 ? 'example.other' : 'example.chat',
          'appName': i == 1 ? 'Other app' : 'Chat',
          'title': 'Conversation',
          'message': 'Message $i',
          'timestampMs': timestamp - i * 60000,
          'isBlocked': false,
          'activityRevision': i,
        },
    ];
    activityFilters.value = ActivityFilters(
      apps: {const ActivityAppKey(packageName: 'example.chat')},
    );
    await showActivity(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('activity-filter-allowed')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-filter-allowed')));
    await flushFontsAndSettle(tester);
    expect(find.textContaining('2 messages'), findsOneWidget);
    expect(find.text('Other app'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (
      name: 'standalone phone',
      size: const Size(390, 844),
      embedded: false,
      dark: false,
      scale: 1.0,
    ),
    (
      name: 'embedded dark phone',
      size: const Size(360, 800),
      embedded: true,
      dark: true,
      scale: 1.0,
    ),
    (
      name: 'embedded tablet',
      size: const Size(800, 1200),
      embedded: true,
      dark: false,
      scale: 1.0,
    ),
  ]) {
    testWidgets('Header clears filters on ${scenario.name}', (tester) async {
      await showActivity(
        tester,
        size: scenario.size,
        embedded: scenario.embedded,
        dark: scenario.dark,
        scale: scenario.scale,
      );
      final filter = find.byKey(const ValueKey('activity-open-filters'));
      final clear = find.byKey(const ValueKey('activity-clear-filters'));
      final group = find.byKey(const ValueKey('activity-filter-actions'));
      final outline = find.byKey(const ValueKey('activity-filter-outline'));
      final originalFilter = tester.getRect(filter);
      expect(clear, findsNothing);
      expect(outline, findsNothing);

      activityFilters.value = ActivityFilters(
        apps: {const ActivityAppKey(packageName: 'example.chat')},
        datePreset: ActivityDatePreset.today,
        unreadOnly: true,
      );
      await tester.pumpAndSettle();
      expect(group, findsOneWidget);
      expect(clear, findsOneWidget);
      expect(find.byTooltip('Clear activity filters'), findsOneWidget);
      expect(tester.getRect(clear).right, originalFilter.right);
      expect(tester.getRect(filter).right, tester.getRect(clear).left);
      expect(tester.getSize(clear).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(clear).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(filter).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(outline), const Size(88, 40));
      final recorder = ui.PictureRecorder();
      tester
          .widget<CustomPaint>(outline)
          .painter!
          .paint(Canvas(recorder), const Size(88, 40));
      final pixels = (await tester.runAsync(() async {
        final image = await recorder.endRecording().toImage(88, 40);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data;
      }))!;
      int alphaAt(int x, int y) => pixels.getUint8((y * 88 + x) * 4 + 3);
      expect(alphaAt(44, 2), 0);
      expect(alphaAt(44, 20), greaterThan(0));

      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.text('Filter activity'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(activityFilters.value.apps, isEmpty);
      expect(activityFilters.value.datePreset, ActivityDatePreset.all);
      expect(activityFilters.value.unreadOnly, isFalse);
      expect(events, hasLength(4));
      expect(deletes, isEmpty);
      expect(clear, findsNothing);
      expect(outline, findsNothing);
      expect(tester.getRect(filter), originalFilter);
      expect(tester.takeException(), isNull);
    });
  }

  for (final embedded in [false, true]) {
    testWidgets(
      'Applying filters animates after sheet closes (embedded: $embedded)',
      (tester) async {
        await showActivity(tester, embedded: embedded);
        final filter = find.byKey(const ValueKey('activity-open-filters'));
        final clear = find.byKey(const ValueKey('activity-clear-filters'));
        final initial = tester.getTopLeft(filter);
        await tester.tap(filter);
        await tester.pumpAndSettle();
        final route = ModalRoute.of<ActivityFilters>(
          tester.element(find.text('Filter activity')),
        )!;
        final routeAnimation = route.animation!;
        await tester.ensureVisible(find.text('Today'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Today'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Apply filters'));
        await tester.pump();
        expect(activityFilters.value.datePreset, ActivityDatePreset.today);
        expect(tester.getTopLeft(filter), initial);
        expect(clear, findsNothing);
        for (var i = 0;
            i < 50 && routeAnimation.status != AnimationStatus.dismissed;
            i++) {
          await tester.pump(const Duration(milliseconds: 20));
          if (routeAnimation.status != AnimationStatus.dismissed) {
            expect(tester.getTopLeft(filter), initial);
          }
        }
        expect(routeAnimation.status, AnimationStatus.dismissed);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.getTopLeft(filter).dx, lessThan(initial.dx));
        expect(tester.getTopLeft(filter).dx, greaterThan(initial.dx - 48));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(filter).dx, initial.dx - 48);
        expect(clear, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Applying filters updates the header immediately with reduced motion',
    (tester) async {
    await showActivity(tester, disableAnimations: true);
    final filter = find.byKey(const ValueKey('activity-open-filters'));
    final initial = tester.getTopLeft(filter);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Apply filters'));
    await tester.pump();
    expect(activityFilters.value.datePreset, ActivityDatePreset.today);
    expect(tester.getTopLeft(filter).dx, initial.dx - 48);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Header animates filter and clear in stages and reverses', (
    tester,
  ) async {
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          appBar: StitchHeader(
            title: 'Activity',
            actions: [
              ActivityFilterButton(
                active: active,
                onPressed: () {},
                onClear: () => active.value = false,
              ),
            ],
          ),
        ),
      ),
    );
    final filter = find.byKey(const ValueKey('activity-open-filters'));
    final clear = find.byKey(const ValueKey('activity-clear-filters'));
    bool hasClearSemantics(SemanticsNode node) {
      if (node.getSemanticsData().tooltip == 'Clear activity filters') {
        return true;
      }
      var found = false;
      node.visitChildren((child) {
        found = hasClearSemantics(child);
        return !found;
      });
      return found;
    }

    bool clearIsExposed() => hasClearSemantics(
      tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!,
    );

    final initial = tester.getTopLeft(filter);
    active.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final moving = tester.getTopLeft(filter);
    expect(moving.dx, lessThan(initial.dx));
    expect(moving.dx, greaterThan(initial.dx - 48));
    expect(clearIsExposed(), isFalse);
    expect(clear.hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    final expanded = tester.getTopLeft(filter);
    expect(expanded.dx, initial.dx - 48);
    expect(clearIsExposed(), isTrue);

    await tester.tap(clear);
    expect(active.value, isFalse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getTopLeft(filter), expanded);
    expect(clearIsExposed(), isFalse);
    expect(clear.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(filter).dx, greaterThan(expanded.dx));
    expect(tester.getTopLeft(filter).dx, lessThan(initial.dx));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(filter), initial);
    expect(clear, findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('Header transition handles interruption and reduced motion', (
    tester,
  ) async {
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    final reducedMotion = ValueNotifier(false);
    addTearDown(reducedMotion.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => ValueListenableBuilder<bool>(
          valueListenable: reducedMotion,
          builder: (context, disabled, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: disabled),
            child: child!,
          ),
        ),
        home: Scaffold(
          appBar: StitchHeader(
            title: 'Activity',
            actions: [
              ActivityFilterButton(
                active: active,
                onPressed: () {},
                onClear: () => active.value = false,
              ),
            ],
          ),
        ),
      ),
    );
    final group = find.byKey(const ValueKey('activity-filter-actions'));
    final clear = find.byKey(const ValueKey('activity-clear-filters'));
    active.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    active.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    active.value = true;
    await tester.pumpAndSettle();
    expect(tester.getSize(group).width, 96);
    expect(clear.hitTestable(), findsOneWidget);
    reducedMotion.value = true;
    await tester.pump();
    active.value = false;
    await tester.pump();
    expect(tester.getSize(group).width, 48);
    expect(clear, findsNothing);
    active.value = true;
    await tester.pump();
    expect(tester.getSize(group).width, 96);
    expect(clear.hitTestable(), findsOneWidget);
    await flushFontsAndSettle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Animation preference snaps an interrupted header transition', (
    tester,
  ) async {
    final active = ValueNotifier(false);
    final enabled = ValueNotifier(true);
    addTearDown(active.dispose);
    addTearDown(enabled.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            PresentationMotion(notifier: enabled, child: child!),
        home: Scaffold(
          appBar: StitchHeader(
            title: 'Activity',
            actions: [
              ActivityFilterButton(
                active: active,
                onPressed: () {},
                onClear: () => active.value = false,
              ),
            ],
          ),
        ),
      ),
    );
    final group = find.byKey(const ValueKey('activity-filter-actions'));
    active.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(group).width, lessThan(96));
    enabled.value = false;
    await tester.pump();
    expect(tester.getSize(group).width, 96);
    active.value = false;
    await tester.pump();
    expect(tester.getSize(group).width, 48);
    enabled.value = true;
    await tester.pump();
    active.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(group).width, lessThan(96));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Header actions remain usable with enlarged text', (
    tester,
  ) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    var cleared = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          appBar: StitchHeader(
            title: 'Activity',
            actions: [
              ActivityFilterButton(
                active: active,
                onPressed: () {},
                onClear: () {
                  cleared = true;
                  active.value = false;
                },
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final clear = find.byKey(const ValueKey('activity-clear-filters'));
    expect(tester.getSize(clear).height, greaterThanOrEqualTo(48));
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(cleared, isTrue);
    expect(clear, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Unread-only clear action follows Digest visibility', (
    tester,
  ) async {
    activityFilters.value = ActivityFilters(unreadOnly: true);
    await showActivity(tester);
    final clear = find.byKey(const ValueKey('activity-clear-filters'));
    expect(clear, findsNothing);
    await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
    await flushFontsAndSettle(tester);
    expect(clear, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-filter-all')));
    await flushFontsAndSettle(tester);
    expect(clear, findsNothing);
    expect(activityFilters.value.unreadOnly, isTrue);
    await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
    await flushFontsAndSettle(tester);
    expect(clear, findsOneWidget);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(activityFilters.value.unreadOnly, isFalse);
    expect(clear, findsNothing);
  });

  testWidgets('Filter sheet labels a cloned app but not the original', (
    tester,
  ) async {
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-open-filters')));
    await tester.pumpAndSettle();
    expect(find.text('Original'), findsNothing);
    expect(find.text('Primary profile'), findsNothing);
    expect(find.text('Cloned'), findsOneWidget);
    final label = tester.widget<Text>(find.text('Cloned'));
    expect(
      label.style?.fontSize,
      AppTheme.lightTheme.textTheme.bodySmall?.fontSize,
    );
  });

  testWidgets('Unread review is limited to displayed versions and stays open', (
    tester,
  ) async {
    activityFilters.value = ActivityFilters(
      apps: {const ActivityAppKey(packageName: 'example.chat')},
      datePreset: ActivityDatePreset.today,
      unreadOnly: true,
    );
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('digest_window_7')), findsOneWidget);
    expect(find.byKey(const ValueKey('digest_window_8')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('digest_window_7')));
    await flushFontsAndSettle(tester);
    expect(reviews.single['events'], [
      {'id': 1, 'revision': 1},
    ]);
    expect(find.textContaining('Today message'), findsOneWidget);
    expect(find.textContaining('Yesterday message'), findsNothing);
    expect(find.textContaining('Read items stay visible'), findsOneWidget);
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey('digest_window_7')),
            matching: find.byType(InkWell),
          )
          .first,
    );
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('digest_window_7')), findsNothing);
    expect(
      events.firstWhere((event) => event['id'] == '2')['digestRead'],
      false,
    );
  });

  testWidgets('Clearing search does not revive a closed read Digest window', (
    tester,
  ) async {
    activityFilters.value = ActivityFilters(unreadOnly: true);
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
    await flushFontsAndSettle(tester);
    final window = find.byKey(const ValueKey('digest_window_7'));
    await tester.tap(window);
    await flushFontsAndSettle(tester);
    expect(window, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-open-search')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('activity-search-field'));
    await tester.enterText(field, 'cloned');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(window, findsNothing);
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    expect(window, findsNothing);
    expect(find.byKey(const ValueKey('digest_window_8')), findsOneWidget);
  });

  testWidgets('Filtered Digest swipe deletes only matching Activity records', (
    tester,
  ) async {
    activityFilters.value = ActivityFilters(
      apps: {const ActivityAppKey(packageName: 'example.chat')},
      datePreset: ActivityDatePreset.today,
    );
    await showActivity(tester);
    await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
    await flushFontsAndSettle(tester);
    await tester.fling(
      find.byKey(const ValueKey('digest_window_7')),
      const Offset(600, 0),
      2000,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 5));
    await flushFontsAndSettle(tester);
    expect(deletes.single['events'], [
      {'id': 1, 'revision': 11, 'hiddenSummaries': []},
    ]);
    expect(events.map((event) => event['id']), containsAll(['2', '3', '4']));
    await tester.tap(find.byKey(const ValueKey('activity-filter-all')));
    await flushFontsAndSettle(tester);
    expect(find.textContaining('Today message'), findsNothing);
    expect(find.textContaining('Yesterday message'), findsNothing);
  });

  testWidgets('Clear Log preserves records changed after opening the sheet', (
    tester,
  ) async {
    activityFilters.value = ActivityFilters(
      apps: {const ActivityAppKey(packageName: 'example.chat')},
      datePreset: ActivityDatePreset.today,
    );
    await showActivity(tester);
    await tester.tap(find.text('Clear Log'));
    await tester.pumpAndSettle();
    events.first['activityRevision'] = 99;
    await tester.tap(find.byKey(const ValueKey('clear-activity-example.chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear selected (1)'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      events.map((event) => event['id']),
      containsAll(['1', '2', '3', '4']),
    );
    expect(
      find.textContaining('changed or were already removed'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(find.textContaining('changed or were already removed'))
          .data,
      isNot(contains(';')),
    );
  });

  testWidgets('Clear Log reports reconciliation failure after deletion', (
    tester,
  ) async {
    failReconciliation = true;
    activityFilters.value = ActivityFilters(
      apps: {const ActivityAppKey(packageName: 'example.chat')},
      datePreset: ActivityDatePreset.today,
    );
    await showActivity(tester);
    await tester.tap(find.text('Clear Log'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('clear-activity-example.chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear selected (1)'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(events.map((event) => event['id']), isNot(contains('1')));
    expect(
      find.textContaining('Deletion finished, but notification updates failed'),
      findsOneWidget,
    );
  });
}
