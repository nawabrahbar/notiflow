import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/activity_screen.dart';
import 'package:notification_handler/presentation/screens/app_details_screen.dart';
import 'package:notification_handler/presentation/screens/settings_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'new_screens_test.dart' show MockPlatformService, flushFontsAndSettle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');

  late ScheduleRepository repository;
  late ManagedApp testApp;

  Widget wrapWithApp(Widget child) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, inner) =>
          AppToastHost(child: inner ?? const SizedBox.shrink()),
      home: child,
    );
  }

  group('AppDetailsScreen schedules', () {
    setUp(() async {
      GoogleFonts.config.allowRuntimeFetching = false;
      SharedPreferences.setMockInitialValues({});
      PlatformFactory.mockPlatformService = MockPlatformService();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getGlobalOverrides':
              case 'changeGlobalOverride':
                return jsonEncode({'initialized': true, 'overrides': []});
              default:
                return null;
            }
          });
      repository = ScheduleRepository(
        platformService: PlatformFactory.mockPlatformService,
      );
      await repository.initialize();
      final now = DateTime.utc(2026, 12, 20);
      testApp = ManagedApp(
        id: 'app_1',
        packageName: 'com.whatsapp',
        displayName: 'WhatsApp',
        enabled: true,
        createdAt: now,
        updatedAt: now,
      );
      await repository.addApp(testApp);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    testWidgets('keeps schedule controls without per-app sender rules', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithApp(AppDetailsScreen(repository: repository, app: testApp)),
      );
      await flushFontsAndSettle(tester);
      expect(find.text('Add Schedule Rule'), findsOneWidget);
      expect(find.text('Contact & Group Rules'), findsNothing);
      expect(find.byKey(const ValueKey('add-sender-rule')), findsNothing);
    });
  });

  group('ActivityScreen Signal Digest & VIP badge', () {
    late List<Map<String, dynamic>> importanceCalls;
    late List<Map<String, dynamic>> events;

    setUp(() async {
      GoogleFonts.config.allowRuntimeFetching = false;
      SharedPreferences.setMockInitialValues({});
      activityFilters.value = ActivityFilters();
      PlatformFactory.mockPlatformService = MockPlatformService();
      importanceCalls = [];
      final now = DateTime.now();
      events = [
        {
          'id': '101',
          'packageName': 'com.whatsapp',
          'appName': 'WhatsApp',
          'userId': 0,
          'title': 'Mom',
          'message': 'Call me back',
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
          'senderName': 'Mom',
        },
        {
          'id': '102',
          'packageName': 'com.bank',
          'appName': 'MyBank',
          'userId': 0,
          'title': 'OTP Alert',
          'message': 'Your OTP is 482910',
          'timestampMs': now
              .subtract(const Duration(minutes: 1))
              .millisecondsSinceEpoch,
          'isBlocked': true,
          'reason': 'Blocked by rule',
          'windowId': 11,
          'digestRead': false,
          'digestRevision': 1,
          'activityRevision': 2,
          'hiddenSummaryVersions': [],
          'isImportant': true,
          'importanceReason': 'OTP detected',
          'senderName': 'MyBank',
        },
        {
          'id': '103',
          'packageName': 'com.shop',
          'appName': 'ShopApp',
          'userId': 0,
          'title': 'Weekly Deals',
          'message': '20% off today',
          'timestampMs': now
              .subtract(const Duration(minutes: 2))
              .millisecondsSinceEpoch,
          'isBlocked': true,
          'reason': 'Blocked by rule',
          'windowId': 11,
          'digestRead': false,
          'digestRevision': 1,
          'activityRevision': 3,
          'hiddenSummaryVersions': [],
          'isImportant': false,
          'importanceReason': '',
          'senderName': 'ShopApp',
        },
        {
          'id': '104',
          'packageName': 'com.whatsapp',
          'appName': 'WhatsApp',
          'userId': 0,
          'title': 'Mom',
          'message': 'Reached safely',
          'timestampMs': now
              .add(const Duration(seconds: 1))
              .millisecondsSinceEpoch,
          'isBlocked': false,
          'reason': 'Allowed: VIP breakthrough',
          'windowId': null,
          'digestRead': true,
          'digestRevision': 1,
          'activityRevision': 4,
          'hiddenSummaryVersions': [],
          'isImportant': true,
          'importanceReason': 'VIP sender',
          'senderName': 'Mom',
        },
      ];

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
                        .where(
                          (e) =>
                              e['windowId'] == 11 && e['isImportant'] == true,
                        )
                        .length,
                    'events': events.where((e) => e['windowId'] == 11).toList(),
                  },
                ]);
              case 'setEventImportance':
                final args = Map<String, dynamic>.from(call.arguments as Map);
                importanceCalls.add(args);
                final targetId = args['id'].toString();
                for (final e in events) {
                  if (e['id'] == targetId) {
                    e['isImportant'] = args['isImportant'];
                    e['importanceReason'] = args['reason'];
                  }
                }
                return null;
              default:
                return null;
            }
          });

      repository = ScheduleRepository(
        platformService: PlatformFactory.mockPlatformService,
      );
      await repository.initialize();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    testWidgets('shows VIP badge and ordinary Digest without importance', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final activityKey = GlobalKey<ActivityScreenState>();
      await tester.pumpWidget(
        wrapWithApp(ActivityScreen(key: activityKey, repository: repository)),
      );
      await flushFontsAndSettle(tester);

      // VIP badge shown on Allowed: VIP breakthrough event
      expect(find.text('VIP'), findsWidgets);

      // Switch to Digest tab
      await tester.tap(find.text('Digest'));
      await flushFontsAndSettle(tester);

      expect(find.text('ONLY IMPORTANT (2)'), findsNothing);
      expect(find.text('EVERYTHING ELSE'), findsNothing);
      expect(find.text('VIP sender'), findsNothing);
      expect(find.text('OTP detected'), findsNothing);

      expect(find.text('Not important'), findsNothing);
      expect(find.text('This was important'), findsNothing);
      expect(importanceCalls, isEmpty);
    });
  });

  group('SettingsScreen Digest', () {
    setUp(() async {
      GoogleFonts.config.allowRuntimeFetching = false;
      SharedPreferences.setMockInitialValues({});
      PlatformFactory.mockPlatformService = MockPlatformService();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getDigestSettings') {
              return {
                'enabled': true,
                'morningMinutes': 420,
                'eveningMinutes': 1140,
                'onlyIfImportant': true,
              };
            }
            return null;
          });
      repository = ScheduleRepository(
        platformService: PlatformFactory.mockPlatformService,
      );
      await repository.initialize();
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      repository.dispose();
    });
    testWidgets('keeps Digest and VIP settings without importance controls', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        wrapWithApp(
          SettingsScreen(
            repository: repository,
            initialCategory: SettingsCategory.notifications,
            openInitialCategory: true,
          ),
        ),
      );
      await flushFontsAndSettle(tester);
      expect(
        find.byKey(const ValueKey('settings-global-vip-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-signal-importance-card')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings-digest-only-important')),
        findsNothing,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-digest-card')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.byKey(const ValueKey('settings-digest-card')), findsOneWidget);
    });
  });
}
