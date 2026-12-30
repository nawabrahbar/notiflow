import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/activity_screen.dart';
import 'package:notification_handler/presentation/screens/main_navigation_shell.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Batch7Platform extends Fake implements NotificationPlatformInterface {
  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<void> syncSchedulesToNative(String jsonPayload) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const channel = MethodChannel('com.notificationhandler/bridge');
  late ScheduleRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'pref_onboarding_completed': true,
    });
    PlatformFactory.instance = _Batch7Platform();
    repository = ScheduleRepository();
    await repository.init();
  });

  tearDown(() {
    PlatformFactory.instance = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'Hidden tabs defer refreshes during bursts and Dashboard uses aggregate metrics (AUD-PERF-001)',
    (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var metricsCalls = 0;
      var logCalls = 0;
      var digestCalls = 0;
      var latestTitle = 'Initial ping';

      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getDashboardMetrics':
            metricsCalls++;
            return {
              'silencedCount': 4,
              'allowedCount': 2,
              'unreviewedDigestCount': 1,
            };
          case 'getActivityLog':
            logCalls++;
            return jsonEncode([
              {
                'id': 'ev-1',
                'packageName': 'com.example.chat',
                'appName': 'Chat',
                'timestampMs': now,
                'isBlocked': true,
                'title': latestTitle,
                'message': 'Body',
              },
            ]);
          case 'getDigest':
            digestCalls++;
            return '[]';
          case 'getInsights':
            return {
              'enabled': true,
              'firstRecordedAtMs': now,
              'buckets': <Map<String, dynamic>>[],
            };
          case 'consumePendingDigestOpen':
            return false;
          case 'consumePendingInsightsOpen':
            return false;
        }
        return null;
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
      await tester.pumpAndSettle();

      expect(logCalls, 0);
      expect(digestCalls, 0);
      expect(metricsCalls, 0);

      latestTitle = 'Latest burst ping';
      for (var i = 0; i < 5; i++) {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onActivityUpdated'),
          ),
          (_) {},
        );
      }
      await tester.pumpAndSettle();

      expect(logCalls, 0);
      expect(digestCalls, 0);
      expect(metricsCalls, 0);

      shellKey.currentState!.switchTab(MainNavigationShell.activityTab);
      await tester.pumpAndSettle();
      expect(logCalls, 1);
      expect(digestCalls, 1);
      expect(find.textContaining('Latest burst ping'), findsOneWidget);

      shellKey.currentState!.switchTab(MainNavigationShell.dashboardTab);
      await tester.pumpAndSettle();
      expect(metricsCalls, 1);
      expect(logCalls, 1);
      expect(digestCalls, 1);

      final intercepted = find.byKey(const ValueKey('dashboard-intercepted'));
      final permitted = find.byKey(const ValueKey('dashboard-permitted'));
      expect(
        find.descendant(of: intercepted, matching: find.text('4')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: permitted, matching: find.text('2')),
        findsOneWidget,
      );
      expect(find.text('1 silenced notification'), findsOneWidget);
    },
  );

  testWidgets(
    'Activity coalesces burst updates to at most one in flight and one trailing refresh (AUD-PERF-001)',
    (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var logCalls = 0;
      final firstLoadCompleter = Completer<String>();

      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getActivityLog':
            logCalls++;
            if (logCalls == 1) {
              return firstLoadCompleter.future;
            }
            return jsonEncode([
              {
                'id': 'ev-2',
                'packageName': 'com.example.chat',
                'appName': 'Chat',
                'timestampMs': now,
                'isBlocked': true,
                'title': 'Trailing refresh ping',
                'message': 'Updated body',
              },
            ]);
          case 'getDigest':
            return '[]';
        }
        return null;
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: ActivityScreen(repository: repository)),
        ),
      );
      await tester.pump();
      expect(logCalls, 1);

      for (var i = 0; i < 5; i++) {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onActivityUpdated'),
          ),
          (_) {},
        );
      }
      await tester.pump();
      expect(logCalls, 1);

      firstLoadCompleter.complete(
        jsonEncode([
          {
            'id': 'ev-1',
            'packageName': 'com.example.chat',
            'appName': 'Chat',
            'timestampMs': now - 1000,
            'isBlocked': true,
            'title': 'Initial ping',
            'message': 'Old body',
          },
        ]),
      );
      await tester.pumpAndSettle();

      expect(logCalls, 2);
      expect(find.textContaining('Trailing refresh ping'), findsOneWidget);
    },
  );
}
