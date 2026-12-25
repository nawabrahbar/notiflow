import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/platform/platform_factory.dart';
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
  var sensitiveProtectionEnabled = true;
  var failGetSensitive = false;
  var failSetSensitive = false;
  var resetCalled = false;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    sensitiveProtectionEnabled = true;
    failGetSensitive = false;
    failSetSensitive = false;
    resetCalled = false;
    final platform = MockPlatformService();
    PlatformFactory.mockPlatformService = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getSensitiveContentProtectionEnabled':
              if (failGetSensitive) {
                throw PlatformException(code: 'PRIVACY_SETTINGS_ERROR');
              }
              return sensitiveProtectionEnabled;
            case 'setSensitiveContentProtectionEnabled':
              if (failSetSensitive) {
                throw PlatformException(code: 'PRIVACY_SETTINGS_ERROR');
              }
              sensitiveProtectionEnabled =
                  (call.arguments as Map)['enabled'] as bool;
              return null;
            case 'resetAllData':
              resetCalled = true;
              sensitiveProtectionEnabled = true;
              return null;
            case 'getInsights':
              return jsonEncode({
                'enabled': true,
                'buckets': [],
                'coverage': [],
              });
            case 'getDigestSettings':
              return {
                'enabled': true,
                'permissionGranted': true,
                'morningMinutes': 420,
                'eveningMinutes': 1140,
                'weeklyInsightsEnabled': true,
              };
            case 'getAppVersion':
              return {'version': '1.6.10', 'buildNumber': '97'};
            default:
              return null;
          }
        });
    repository = ScheduleRepository(platformService: platform);
    await repository.initialize();
  });

  tearDown(() {
    repository.dispose();
    AppToast.hide();
    PlatformFactory.mockPlatformService = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> pumpPrivacySettings(
    WidgetTester tester, {
    Size size = const Size(1024, 1100),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: SettingsScreen(
          repository: repository,
          initialCategory: SettingsCategory.privacy,
        ),
      ),
    );
    await flushFontsAndSettle(tester);
  }

  StitchSwitch readToggle(WidgetTester tester) => tester.widget<StitchSwitch>(
    find.byKey(const ValueKey('settings-sensitive-content-toggle')),
  );

  testWidgets(
    'Sensitive-content toggle defaults On, confirms Off, cancels Off, turns On, and resets on Reset All',
    (tester) async {
      await pumpPrivacySettings(tester);

      final toggleFinder = find.byKey(
        const ValueKey('settings-sensitive-content-toggle'),
      );
      await tester.ensureVisible(toggleFinder);
      await tester.pumpAndSettle();
      expect(readToggle(tester).value, isTrue);

      // Tapping Off shows confirmation dialog; Cancel leaves it On.
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(find.text('Turn off sensitive-content protection?'), findsOneWidget);
      expect(
        find.textContaining('Future OTPs, passwords, and payment details'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(readToggle(tester).value, isTrue);
      expect(sensitiveProtectionEnabled, isTrue);

      // Tapping Off and confirming saves Off.
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn Off'));
      await tester.pumpAndSettle();
      expect(readToggle(tester).value, isFalse);
      expect(sensitiveProtectionEnabled, isFalse);
      expect(
        find.textContaining('Sensitive-content protection is off.'),
        findsOneWidget,
      );

      // Turning back On saves immediately without confirmation.
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(find.text('Turn off sensitive-content protection?'), findsNothing);
      expect(readToggle(tester).value, isTrue);
      expect(sensitiveProtectionEnabled, isTrue);

      // Turn Off again, then Reset All restores it to On.
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn Off'));
      await tester.pumpAndSettle();
      expect(readToggle(tester).value, isFalse);

      await tester.tap(find.byKey(const ValueKey('settings-category-backup-data')));
      await flushFontsAndSettle(tester);
      final resetBtn = find.byKey(const ValueKey('settings-reset'));
      await tester.ensureVisible(resetBtn);
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset All').last);
      await flushFontsAndSettle(tester);
      expect(resetCalled, isTrue);
      expect(sensitiveProtectionEnabled, isTrue);

      await tester.tap(find.byKey(const ValueKey('settings-category-privacy')));
      await flushFontsAndSettle(tester);
      await tester.ensureVisible(toggleFinder);
      expect(readToggle(tester).value, isTrue);
    },
  );

  testWidgets(
    'Sensitive-content toggle handles unavailable load and save errors cleanly',
    (tester) async {
      failGetSensitive = true;
      await pumpPrivacySettings(tester);

      expect(
        find.byKey(const ValueKey('settings-sensitive-content-toggle')),
        findsNothing,
      );
      final retryBtn = find.byKey(
        const ValueKey('settings-sensitive-content-retry'),
      );
      await tester.ensureVisible(retryBtn);
      expect(retryBtn, findsOneWidget);

      // Recover on retry.
      failGetSensitive = false;
      await tester.tap(retryBtn);
      await flushFontsAndSettle(tester);
      expect(readToggle(tester).value, isTrue);

      // Save failure keeps previous value and shows warning toast.
      failSetSensitive = true;
      await tester.tap(
        find.byKey(const ValueKey('settings-sensitive-content-toggle')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn Off'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(readToggle(tester).value, isTrue);
      expect(
        find.text('Could not update sensitive-content protection.'),
        findsOneWidget,
      );
    },
  );
}
