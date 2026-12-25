import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/activity_screen.dart';
import 'package:notification_handler/presentation/screens/app_details_screen.dart';
import 'package:notification_handler/presentation/screens/settings_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:notification_handler/presentation/widgets/stitch_switch.dart';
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

  group('AppDetailsScreen VIP & Contact Rules', () {
    setUp(() async {
      GoogleFonts.config.allowRuntimeFetching = false;
      SharedPreferences.setMockInitialValues({});
      PlatformFactory.mockPlatformService = MockPlatformService();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getRecentSenders':
                return <String>['Mom', 'Team Standup'];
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

    testWidgets(
      'adds VIP rule from Recent Senders, adds Contact/Group rule, toggles, and deletes',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          wrapWithApp(
            AppDetailsScreen(repository: repository, app: testApp),
          ),
        );
        await flushFontsAndSettle(tester);

        expect(find.byKey(const ValueKey('sender-rules-empty')), findsOneWidget);

        // Open sheet and add VIP rule using Recent Senders chip
        final addButton = find.byKey(const ValueKey('add-sender-rule'));
        await tester.ensureVisible(addButton);
        await tester.tap(addButton);
        await flushFontsAndSettle(tester);

        expect(find.text('Mom'), findsOneWidget);
        await tester.tap(find.widgetWithText(ChoiceChip, 'Mom'));
        await flushFontsAndSettle(tester);

        final saveBtn = find.byKey(const ValueKey('sender-rule-save'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await flushFontsAndSettle(tester);

        expect(repository.senderRules.length, 1);
        final vipRule = repository.senderRules.first;
        expect(vipRule.senderPattern, 'Mom');
        expect(vipRule.isVip, isTrue);
        expect(
          find.byKey(ValueKey('sender-rule-${vipRule.id}')),
          findsOneWidget,
        );

        // Add a Contact / Group rule
        await tester.ensureVisible(addButton);
        await tester.tap(addButton);
        await flushFontsAndSettle(tester);

        await tester.tap(find.byKey(const ValueKey('sender-rule-type-contact')));
        await flushFontsAndSettle(tester);

        await tester.enterText(
          find.byKey(const ValueKey('sender-rule-name-input')),
          'Project Alpha',
        );
        await tester.tap(find.byKey(const ValueKey('sender-rule-is-group')));
        await tester.tap(find.byKey(const ValueKey('sender-rule-mode-block')));
        await flushFontsAndSettle(tester);

        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await flushFontsAndSettle(tester);

        expect(repository.senderRules.length, 2);
        final groupRule = repository.senderRules.last;
        expect(groupRule.senderPattern, 'Project Alpha');
        expect(groupRule.isVip, isFalse);
        expect(groupRule.isGroup, isTrue);
        expect(groupRule.mode, ScheduleMode.allDayBlock);

        // Toggle VIP rule switch off
        final vipCard = find.byKey(ValueKey('sender-rule-${vipRule.id}'));
        final vipSwitch = find.descendant(
          of: vipCard,
          matching: find.byType(StitchSwitch),
        );
        await tester.ensureVisible(vipSwitch);
        await tester.tap(vipSwitch);
        await flushFontsAndSettle(tester);
        expect(
          repository.senderRules.firstWhere((r) => r.id == vipRule.id).enabled,
          isFalse,
        );

        // Delete Group rule via confirmation dialog
        final deleteBtn = find.byKey(
          ValueKey('delete-sender-rule-${groupRule.id}'),
        );
        await tester.ensureVisible(deleteBtn);
        await tester.tap(deleteBtn);
        await flushFontsAndSettle(tester);

        expect(find.text('Delete sender rule?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await flushFontsAndSettle(tester);

        expect(repository.senderRules.map((r) => r.id), [vipRule.id]);
      },
    );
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
                          (e) => e['windowId'] == 11 && e['isImportant'] == true,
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

    testWidgets(
      'shows VIP badge on All tab and ONLY IMPORTANT / EVERYTHING ELSE with feedback on Digest tab',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final activityKey = GlobalKey<ActivityScreenState>();
        await tester.pumpWidget(
          wrapWithApp(
            ActivityScreen(key: activityKey, repository: repository),
          ),
        );
        await flushFontsAndSettle(tester);

        // VIP badge shown on Allowed: VIP breakthrough event
        expect(find.text('VIP'), findsOneWidget);

        // Switch to Digest tab
        await tester.tap(find.text('Digest'));
        await flushFontsAndSettle(tester);

        expect(find.text('ONLY IMPORTANT (2)'), findsOneWidget);
        expect(find.text('EVERYTHING ELSE'), findsOneWidget);
        expect(find.text('VIP sender'), findsWidgets);
        expect(find.text('OTP detected'), findsWidgets);

        // ONLY IMPORTANT appears above EVERYTHING ELSE
        final importantTop =
            tester.getTopLeft(find.text('ONLY IMPORTANT (2)')).dy;
        final everythingElseTop =
            tester.getTopLeft(find.text('EVERYTHING ELSE')).dy;
        expect(importantTop, lessThan(everythingElseTop));

        // Tap "Not important" on first important item
        final notImportantBtn = find.text('Not important').first;
        await tester.ensureVisible(notImportantBtn);
        await tester.tap(notImportantBtn);
        await flushFontsAndSettle(tester);

        expect(
          importanceCalls.any(
            (c) => c['id'] == 101 && c['isImportant'] == false,
          ),
          isTrue,
        );
      },
    );
  });

  group('SettingsScreen Signal Importance & Digest Only If Important', () {
    late List<Map<String, dynamic>> savedDigestCalls;

    setUp(() async {
      GoogleFonts.config.allowRuntimeFetching = false;
      SharedPreferences.setMockInitialValues({});
      PlatformFactory.mockPlatformService = MockPlatformService();
      savedDigestCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getDigestSettings':
                return {
                  'enabled': true,
                  'morningMinutes': 420,
                  'eveningMinutes': 1140,
                  'weeklyInsightsEnabled': true,
                  'onlyIfImportant': false,
                };
              case 'saveDigestSettings':
                savedDigestCalls.add(
                  Map<String, dynamic>.from(call.arguments as Map),
                );
                return null;
              case 'getInsights':
                return jsonEncode({
                  'enabled': true,
                  'buckets': [],
                  'coverage': [],
                });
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

    testWidgets(
      'toggles Only notify if important and manages Signal Importance keywords & gentle alerts',
      (tester) async {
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

        // Toggle "Only notify if important"
        final onlyImportantRow = find.byKey(
          const ValueKey('settings-digest-only-important'),
        );
        final onlyImportantSwitch = find.descendant(
          of: onlyImportantRow,
          matching: find.byType(StitchSwitch),
        );
        await tester.ensureVisible(onlyImportantSwitch);
        await tester.tap(onlyImportantSwitch);
        await flushFontsAndSettle(tester);

        expect(savedDigestCalls, isNotEmpty);
        expect(savedDigestCalls.last['onlyIfImportant'], isTrue);

        // Open Signal Importance sheet
        final signalCard = find.byKey(
          const ValueKey('settings-signal-importance-card'),
        );
        await tester.ensureVisible(signalCard);
        await tester.tap(signalCard);
        await flushFontsAndSettle(tester);

        // Toggle gentle alerts
        await tester.tap(
          find.byKey(const ValueKey('signal-gentle-alert-switch')),
        );
        await flushFontsAndSettle(tester);
        expect(
          repository.signalImportanceConfig.gentleAlertForImportant,
          isTrue,
        );

        // Add important keyword
        await tester.enterText(
          find.byKey(const ValueKey('signal-important-keyword-input')),
          'flight',
        );
        await tester.tap(
          find.byKey(const ValueKey('signal-important-keyword-add')),
        );
        await flushFontsAndSettle(tester);
        expect(repository.signalImportanceConfig.importantKeywords, ['flight']);
        expect(find.widgetWithText(InputChip, 'flight'), findsOneWidget);

        // Remove important keyword
        final chip = find.widgetWithText(InputChip, 'flight');
        final deleteIcon = find.descendant(
          of: chip,
          matching: find.byIcon(Icons.cancel),
        );
        await tester.tap(deleteIcon);
        await flushFontsAndSettle(tester);
        expect(repository.signalImportanceConfig.importantKeywords, isEmpty);
      },
    );
  });
}
