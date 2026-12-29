import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';
import 'package:notification_handler/domain/models/global_vip.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/activity_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'new_screens_test.dart' show MockPlatformService, flushFontsAndSettle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');

  late ScheduleRepository repository;
  late List<Map<String, dynamic>> events;
  late List<Map<String, dynamic>> importanceCalls;
  late List<Map<String, dynamic>> openCalls;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    activityFilters.value = ActivityFilters();
    PlatformFactory.mockPlatformService = MockPlatformService();
    final now = DateTime.now();
    events = [
      {
        'id': '101',
        'packageName': 'com.whatsapp',
        'appName': 'WhatsApp',
        'userId': 0,
        'title': 'Mom',
        'message': 'Call me back',
        'notificationKey': 'original-notification',
        'timestampMs': now.millisecondsSinceEpoch,
        'isBlocked': true,
        'reason': 'Blocked by rule',
        'windowId': 11,
        'digestRead': false,
        'digestRevision': 1,
        'activityRevision': 1,
        'hiddenSummaryVersions': [],
        'isImportant': true,
        'importanceReason': 'VIP sender',
      },
    ];
    importanceCalls = [];
    openCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getActivityLog':
              return jsonEncode(events);
            case 'getDigest':
              return jsonEncode([
                {
                  'id': 11,
                  'packageName': 'com.whatsapp',
                  'appName': 'WhatsApp',
                  'startMs': now
                      .subtract(const Duration(hours: 1))
                      .millisecondsSinceEpoch,
                  'endMs': now.millisecondsSinceEpoch,
                  'reviewed': false,
                  'isPriority': true,
                  'importantCount': events
                      .where((event) => event['isImportant'] == true)
                      .length,
                  'events': events,
                },
              ]);
            case 'markDigestReviewed':
              return null;
            case 'openNotification':
              openCalls.add(Map<String, dynamic>.from(call.arguments as Map));
              return true;
            case 'setEventImportance':
              final args = Map<String, dynamic>.from(call.arguments as Map);
              importanceCalls.add(args);
              final event = events.singleWhere(
                (event) => event['id'] == args['id'].toString(),
              );
              event['isImportant'] = args['isImportant'];
              event['importanceReason'] = args['reason'];
              return null;
          }
          return null;
        });
    repository = ScheduleRepository(
      platformService: PlatformFactory.mockPlatformService,
    );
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

  testWidgets('Activity VIP pill creates and edits the exact sender', (
    tester,
  ) async {
    events.single['title'] = 'Dr. Sahibah ❤️';
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ActivityScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);

    final pill = find.byKey(const ValueKey('activity-vip-pill'));
    expect(tester.getSize(pill).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(pill);
    await flushFontsAndSettle(tester);
    expect(find.text('Add VIP'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('global-vip-name')))
          .controller!
          .text,
      'Dr. Sahibah ❤️',
    );
    await tester.tap(find.byKey(const ValueKey('global-vip-save')));
    await flushFontsAndSettle(tester);
    expect(repository.globalVips.single.name, 'Dr. Sahibah ❤️');
    expect(find.text('VIP'), findsWidgets);

    await tester.tap(find.text('Call me back'));
    await flushFontsAndSettle(tester);
    final detail = find.byKey(const ValueKey('activity-detail-scroll'));
    final detailVip = find.byKey(const ValueKey('activity-detail-vip-button'));
    expect(find.descendant(of: detail, matching: pill), findsNothing);
    expect(tester.widget<OutlinedButton>(detailVip), isNotNull);
    expect(find.text('Edit VIP'), findsOneWidget);
    await tester.ensureVisible(detailVip);
    await tester.tap(detailVip);
    await flushFontsAndSettle(tester);
    expect(find.text('Edit VIP'), findsNWidgets(2));
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-aliases')),
      'Sahibah',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('global-vip-save')));
    await tester.tap(find.byKey(const ValueKey('global-vip-save')));
    await flushFontsAndSettle(tester);
    expect(repository.globalVips.single.aliases, ['Sahibah']);
    expect(detail, findsOneWidget);
    await repository.resetAllData();
    expect(repository.globalVips, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'disabled VIP aliases edit the existing entry and stay disabled',
    (tester) async {
      await repository.saveGlobalVip(
        const GlobalVip(
          id: 'existing',
          name: 'Family',
          aliases: ['Mom'],
          enabled: false,
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: ActivityScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('activity-vip-pill')));
      await flushFontsAndSettle(tester);
      expect(find.text('Edit VIP'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('global-vip-name')))
            .controller!
            .text,
        'Family',
      );
      await tester.tap(find.byKey(const ValueKey('global-vip-save')));
      await flushFontsAndSettle(tester);
      expect(repository.globalVips.single.id, 'existing');
      expect(repository.globalVips.single.enabled, isFalse);
    },
  );

  testWidgets('protected notification content cannot be added as a VIP', (
    tester,
  ) async {
    events.single['message'] = 'Sensitive content hidden';
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: ActivityScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('activity-vip-pill')), findsNothing);
    await tester.tap(find.text('Sensitive content hidden'));
    await flushFontsAndSettle(tester);
    expect(
      find.byKey(const ValueKey('activity-detail-vip-button')),
      findsNothing,
    );
  });

  for (final scenario in [
    (size: const Size(390, 844), dark: false),
    (size: const Size(1024, 1100), dark: true),
  ]) {
    testWidgets('Hidden notification identifies an unavailable sender $scenario', (
      tester,
    ) async {
      events.single.addAll({
        'appName': 'Gmail',
        'title': 'Gmail',
        'senderName': 'Gmail',
        'message': 'Sensitive notification content hidden',
      });
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: scenario.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: ActivityScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      expect(find.textContaining('Sender unavailable'), findsOneWidget);
      expect(find.byKey(const ValueKey('activity-vip-pill')), findsNothing);
      await tester.tap(find.textContaining('Sender unavailable'));
      await flushFontsAndSettle(tester);
      expect(find.text('Sender unavailable'), findsWidgets);
      final open = find.byKey(const ValueKey('activity-detail-open-button'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await flushFontsAndSettle(tester);
      expect(openCalls.single['notificationKey'], 'original-notification');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Hidden notification shows an available sender', (tester) async {
    events.single.addAll({
      'appName': 'Gmail',
      'title': 'Gmail',
      'senderName': 'alice@example.com',
      'message': 'Sensitive content hidden',
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: ActivityScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);
    expect(find.text('alice@example.com'), findsOneWidget);
    expect(find.text('Sender unavailable'), findsNothing);
    expect(find.byKey(const ValueKey('activity-vip-pill')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final isDark in [false, true]) {
    testWidgets('Activity record surfaces stay distinct (dark: $isDark)', (
      tester,
    ) async {
      events.add({
        ...events.single,
        'id': '102',
        'timestampMs': (events.single['timestampMs'] as int) - 1000,
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: isDark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: ActivityScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      BoxDecoration decoration(String key) =>
          tester
                  .widget<Container>(find.byKey(ValueKey(key)))
                  .decoration!
              as BoxDecoration;
      final card = decoration('activity-record-card');
      final panel = decoration('activity-message-panel');
      final count = decoration('activity-group-count-pill');
      if (isDark) {
        expect(card.color, const Color(0xFF1A211D));
        expect(panel.color, const Color(0xFF222B25));
        expect(count.color, const Color(0xFF2D3831));
      } else {
        expect(card.color, AppTheme.lightSurfaceContainer);
        expect(panel.color, AppTheme.lightSurfaceContainerHigh);
        expect(count.color, AppTheme.lightSurfaceContainerHighest);
        expect(
          AppTheme.lightBackground.computeLuminance(),
          greaterThan(card.color!.computeLuminance()),
        );
        expect(
          card.color!.computeLuminance(),
          greaterThan(panel.color!.computeLuminance()),
        );
        expect(panel.color!.computeLuminance(), greaterThan(0.75));
        expect(card.border!.top.color, Colors.transparent);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Digest surfaces match Activity (dark: $isDark)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: isDark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: ActivityScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
      await flushFontsAndSettle(tester);
      final window = find.byKey(const ValueKey('digest_window_11'));
      final card = tester.widget<Container>(window).decoration! as BoxDecoration;
      expect(
        card.color,
        isDark ? const Color(0xFF1A211D) : AppTheme.lightSurfaceContainer,
      );
      expect(find.byKey(const ValueKey('digest_unreviewed_11')), findsOneWidget);
      await tester.tap(window);
      await flushFontsAndSettle(tester);
      final panel = find.byKey(const ValueKey('digest-message-panel-11'));
      if (isDark) {
        expect(panel, findsNothing);
      } else {
        final decoration = tester.widget<DecoratedBox>(panel).decoration
            as BoxDecoration;
        expect(decoration.color, AppTheme.lightSurfaceContainerHigh);
        expect(
          card.color!.computeLuminance(),
          greaterThan(decoration.color!.computeLuminance()),
        );
      }
      expect(find.text('Call me back'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('grouped Activity places the VIP pill below the expand arrow', (
    tester,
  ) async {
    events.add({
      ...events.single,
      'id': '102',
      'timestampMs': (events.single['timestampMs'] as int) - 1000,
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: ActivityScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);
    final pill = find.byKey(const ValueKey('activity-vip-pill'));
    final face = find.byKey(const ValueKey('activity-vip-pill-face'));
    final arrow = find.byIcon(Icons.expand_more_rounded);
    expect(tester.getRect(pill).top, greaterThan(tester.getRect(arrow).top));
    expect(
      tester.getRect(face).center.dy,
      closeTo(tester.getRect(find.text('Call me back')).center.dy, 3),
    );
    expect(tester.getSize(pill).shortestSide, greaterThanOrEqualTo(48));
    expect(
      tester
              .getRect(find.byKey(const ValueKey('activity-message-panel')))
              .bottom -
          tester.getRect(face).bottom,
      closeTo(11, 0.1),
    );
    final groupedGap =
        tester.getRect(find.text('Call me back')).top -
        tester.getRect(find.text('Mom')).bottom;
    expect(groupedGap, inInclusiveRange(0, 12));
    await tester.tap(find.text('Call me back'));
    await flushFontsAndSettle(tester);
    final detailVip = find.byKey(const ValueKey('activity-detail-vip-button'));
    expect(find.text('Add to VIP'), findsOneWidget);
    await tester.ensureVisible(detailVip);
    await tester.tap(detailVip);
    await flushFontsAndSettle(tester);
    expect(find.text('Add VIP'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('global-vip-name')))
          .controller!
          .text,
      'Mom',
    );
    Navigator.of(tester.element(find.text('Add VIP'))).pop();
    await flushFontsAndSettle(tester);
    Navigator.of(tester.element(detailVip)).pop();
    await flushFontsAndSettle(tester);
    await tester.tap(face);
    await flushFontsAndSettle(tester);
    expect(find.text('Add VIP'), findsOneWidget);
    Navigator.of(tester.element(find.text('Add VIP'))).pop();
    await flushFontsAndSettle(tester);
    await tester.tap(arrow);
    await flushFontsAndSettle(tester);
    final expandedMessages = find.text('Call me back');
    expect(expandedMessages, findsNWidgets(2));
    expect(
      tester.getRect(expandedMessages.last).top -
          tester.getRect(expandedMessages.first).bottom,
      closeTo(6, 0.1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Activity message preview is one line and details retain it', (
    tester,
  ) async {
    const message =
        'A long notification message that needs to be truncated '
        'rather than wrapped across multiple lines on the Activity card.';
    events.single['message'] = message;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: ActivityScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);
    final preview = find.text(message);
    expect(tester.widget<Text>(preview).maxLines, 1);
    expect(tester.widget<Text>(preview).overflow, TextOverflow.ellipsis);
    expect(
      (tester.renderObject(preview) as RenderParagraph).didExceedMaxLines,
      isTrue,
    );
    expect(
      tester.getRect(preview).center.dy,
      closeTo(
        tester
            .getRect(find.byKey(const ValueKey('activity-vip-pill-face')))
            .center
            .dy,
        3,
      ),
    );
    final singleGap =
        tester.getRect(preview).top - tester.getRect(find.text('Mom')).bottom;
    expect(singleGap, inInclusiveRange(0, 6));
    expect(
      tester
              .getRect(find.byKey(const ValueKey('activity-message-panel')))
              .bottom -
          tester
              .getRect(find.byKey(const ValueKey('activity-vip-pill-face')))
              .bottom,
      closeTo(11, 0.1),
    );
    await tester.tap(preview);
    await flushFontsAndSettle(tester);
    final detail = find.byKey(const ValueKey('activity-detail-scroll'));
    expect(
      find.descendant(of: detail, matching: find.text(message)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Activity hides old trailing padding without changing the record',
    (tester) async {
      const text = 'First line\n\nLast sentence.';
      final stored = '$text\n${'\u200c\u2003 ' * 200}\u200c';
      events.single['message'] = stored;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(home: ActivityScreen(repository: repository)),
      );
      await flushFontsAndSettle(tester);
      expect(find.text(text), findsOneWidget);
      await tester.tap(find.text(text));
      await flushFontsAndSettle(tester);
      final detail = find.byKey(const ValueKey('activity-detail-scroll'));
      expect(
        find.descendant(of: detail, matching: find.text(text)),
        findsOneWidget,
      );
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey('activity-detail-message-scroll')),
            )
            .height,
        lessThan(150),
      );
      expect(events.single['message'], stored);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Activity keeps joiners and text after similar sequences', (
    tester,
  ) async {
    final text = 'فارسی\u200c\n${'\u200c\u2003 ' * 4}visible 👩\u200d💻';
    events.single['message'] = text;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: ActivityScreen(repository: repository)),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.text(text));
    await flushFontsAndSettle(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-detail-scroll')),
        matching: find.text(text),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final use24Hour in [false, true]) {
    testWidgets(
      'Digest time sits under the app icon without shifting the sender'
      '${use24Hour ? ' in 24-hour format' : ''}',
      (tester) async {
        await repository.setUse24HourFormat(use24Hour);
        events.single['timestampMs'] =
            DateTime(2026, 1, 1, 11, 45).millisecondsSinceEpoch;
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(home: ActivityScreen(repository: repository)),
        );
        await flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
        await flushFontsAndSettle(tester);
        await tester.tap(find.byKey(const ValueKey('digest_window_11')));
        await flushFontsAndSettle(tester);
        final window = find.byKey(const ValueKey('digest_window_11'));
        final timeFinder = find.byKey(const ValueKey('digest-event-time'));
        expect(
          tester.widget<Text>(timeFinder).data,
          use24Hour ? '11:45' : '11:45 AM',
        );
        final time = tester.getRect(timeFinder);
        final icon = tester.getRect(
          find.byKey(const ValueKey('digest-app-icon-11')),
        );
        final sender = tester.getRect(
          find.descendant(of: window, matching: find.text('Mom')),
        );
        final appName = tester.getRect(
          find.descendant(of: window, matching: find.text('WhatsApp')),
        );
        expect(time.center.dx, closeTo(icon.center.dx, 0.1));
        expect(time.top, greaterThan(icon.bottom));
        expect(sender.left, closeTo(appName.left, 0.1));
        expect(time.right, lessThanOrEqualTo(sender.left));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scenario in [
    (size: const Size(360, 800), dark: true, scale: 2.0),
    (size: const Size(800, 1200), dark: false, scale: 1.3),
    (size: const Size(1024, 1100), dark: true, scale: 1.3),
  ]) {
    testWidgets('Activity VIP pill remains usable at $scenario', (
      tester,
    ) async {
      events.single['title'] = 'A very long sender name including ❤️';
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: scenario.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scenario.scale)),
            child: child!,
          ),
          home: ActivityScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.textContaining('Call me back').first);
      await flushFontsAndSettle(tester);
      final detailVip = find.byKey(
        const ValueKey('activity-detail-vip-button'),
      );
      await tester.ensureVisible(detailVip);
      expect(find.text('Add to VIP'), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(detailVip)).pop();
      await flushFontsAndSettle(tester);
      final pill = find.byKey(const ValueKey('activity-vip-pill'));
      await tester.ensureVisible(pill);
      await tester.tap(pill);
      await flushFontsAndSettle(tester);
      expect(find.text('Add VIP'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Digest retains notification actions without importance UI', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => AppToastHost(child: child!),
        home: ActivityScreen(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Digest'));
    await flushFontsAndSettle(tester);
    expect(
      find.byKey(const ValueKey('digest-only-important-section')),
      findsNothing,
    );
    expect(find.text('VIP sender'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('digest_window_11')));
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Call me back'));
    await flushFontsAndSettle(tester);
    expect(openCalls.single['notificationKey'], 'original-notification');
    final details = find.byTooltip('Notification details');
    await tester.ensureVisible(details);
    await tester.tap(details);
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('activity-detail-scroll')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('activity-detail-importance-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('activity-detail-vip-button')),
      findsOneWidget,
    );
    expect(importanceCalls, isEmpty);
  });

  for (final id in ['', 'invalid', '0']) {
    testWidgets('Digest details remain readable without valid id "$id"', (
      tester,
    ) async {
      events.single['id'] = id;
      events.single['digestRead'] = true;
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) =>
              AppToastHost(child: child ?? const SizedBox.shrink()),
          home: ActivityScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.text('Digest'));
      await flushFontsAndSettle(tester);

      for (final section in [
        const ValueKey('digest_window_11'),
      ]) {
        if (section.value == 'digest_window_11') {
          await tester.tap(find.byKey(section));
          await flushFontsAndSettle(tester);
        }
        final details = find.descendant(
          of: find.byKey(section),
          matching: find.byTooltip('Notification details'),
        );
        await tester.ensureVisible(details);
        await tester.tap(details);
        await flushFontsAndSettle(tester);
        expect(
          find.byKey(const ValueKey('activity-detail-scroll')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('activity-detail-importance-button')),
          findsNothing,
        );
        expect(openCalls, isEmpty);
        final sheet = find.byKey(const ValueKey('activity-detail-scroll'));
        Navigator.of(tester.element(sheet)).pop();
        await flushFontsAndSettle(tester);
      }
      expect(importanceCalls, isEmpty);
    });
  }

  for (final scenario in [
    (size: const Size(360, 800), dark: true, scale: 2.0),
    (size: const Size(800, 1200), dark: true, scale: 1.3),
    (size: const Size(1024, 1100), dark: false, scale: 1.3),
  ]) {
    testWidgets('Digest details controls remain usable at $scenario', (
      tester,
    ) async {
      await repository.setUse24HourFormat(false);
      events.single['timestampMs'] =
          DateTime(2026, 1, 1, 11, 45).millisecondsSinceEpoch;
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: scenario.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scenario.scale)),
            child: AppToastHost(child: child!),
          ),
          home: ActivityScreen(repository: repository),
        ),
      );
      await flushFontsAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('activity-filter-digest')));
      await flushFontsAndSettle(tester);
      for (final section in [
        const ValueKey('digest_window_11'),
      ]) {
        if (section.value == 'digest_window_11') {
          final window = find.byKey(section);
          await tester.ensureVisible(window);
          await tester.pumpAndSettle();
          await tester.tap(window);
          await flushFontsAndSettle(tester);
          final time = tester.getRect(
            find.descendant(
              of: window,
              matching: find.byKey(const ValueKey('digest-event-time')),
            ),
          );
          final sender = tester.getRect(
            find.descendant(of: window, matching: find.text('Mom')),
          );
          expect(time.right, lessThanOrEqualTo(sender.left - 4));
        }
        final details = find.descendant(
          of: find.byKey(section),
          matching: find.byTooltip('Notification details'),
        );
        await tester.ensureVisible(details);
        await tester.pumpAndSettle();
        await tester.tap(details);
        await flushFontsAndSettle(tester);
        expect(
          find.byKey(const ValueKey('activity-detail-importance-button')),
          findsNothing,
        );
        Navigator.of(tester.element(details), rootNavigator: true).pop();
        await flushFontsAndSettle(tester);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
