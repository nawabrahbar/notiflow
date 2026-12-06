import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/app_rating_controller.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_dialog.dart';
import 'package:notification_handler/presentation/widgets/rate_app_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopPlatform extends NotificationPlatformInterface {
  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<void> openNotificationAccessSettings() async {}

  @override
  Future<void> openAppDetailsSettings() async {}

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async => [];

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async => [];

  @override
  Future<Map<String, Uint8List>> getAppIcons(
    List<String> packageNames,
  ) async => {};

  @override
  Future<Map<String, bool>> getInstalledStatus(
    List<String> packageNames,
  ) async => {};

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

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('AppRatingController', () {
    test('recordActiveSession stores first-active timestamp once', () async {
      var now = DateTime(2026, 12, 1, 10, 0);
      final controller = AppRatingController(
        now: () => now,
        openPlayStore: () async {},
      );

      await controller.recordActiveSession();
      final prefs = await SharedPreferences.getInstance();
      final firstMs = prefs.getInt(prefRateFirstActiveMs);
      expect(firstMs, now.millisecondsSinceEpoch);

      now = now.add(const Duration(days: 10));
      await controller.recordActiveSession();
      expect(prefs.getInt(prefRateFirstActiveMs), firstMs);
    });

    test('shouldPrompt enforces access, engagement, tenure, cooldown, cap, and opt-out', () async {
      var now = DateTime(2026, 12, 1, 10, 0);
      final controller = AppRatingController(
        now: () => now,
        openPlayStore: () async {},
      );

      // Missing first-active timestamp.
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );

      await controller.recordActiveSession();

      // Just under 7-day tenure.
      now = now.add(const Duration(days: 6, hours: 23, minutes: 59));
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );

      // Exactly 7-day tenure, gated by access and engagement.
      now = now.add(const Duration(minutes: 1));
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: false,
          hasActiveEngagement: true,
        ),
        isFalse,
      );
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: false,
        ),
        isFalse,
      );
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isTrue,
      );

      // Prompt 1 shown: blocked during 90-day cooldown, eligible at 90 days.
      await controller.markPromptShown();
      now = now.add(const Duration(days: 89, hours: 23, minutes: 59));
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );
      now = now.add(const Duration(minutes: 1));
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isTrue,
      );

      // Prompt 2 and Prompt 3 reach maxAutomaticPrompts (3).
      await controller.markPromptShown();
      now = now.add(AppRatingController.cooldown);
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isTrue,
      );

      await controller.markPromptShown();
      now = now.add(const Duration(days: 365));
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );
    });

    test('markRatedOrOptedOut permanently suppresses automatic prompts', () async {
      var now = DateTime(2026, 12, 1, 10, 0);
      final controller = AppRatingController(
        now: () => now,
        openPlayStore: () async {},
      );

      await controller.recordActiveSession();
      now = now.add(AppRatingController.minTenure);
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isTrue,
      );

      await controller.markRatedOrOptedOut();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(prefRateOptedOut), isTrue);
      expect(prefs.getInt(prefRateLastPromptMs), now.millisecondsSinceEpoch);

      now = now.add(const Duration(days: 365));
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );
    });

    test('openStoreForRating marks opted out on success and preserves state on error', () async {
      var now = DateTime(2026, 12, 1, 10, 0);
      var shouldThrow = true;
      var storeCalls = 0;
      final controller = AppRatingController(
        now: () => now,
        openPlayStore: () async {
          storeCalls++;
          if (shouldThrow) {
            throw PlatformException(code: 'PLAY_STORE_UNAVAILABLE');
          }
        },
      );

      await controller.recordActiveSession();
      now = now.add(AppRatingController.minTenure);

      await expectLater(
        controller.openStoreForRating(),
        throwsA(isA<PlatformException>()),
      );
      expect(storeCalls, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(prefRateOptedOut), isNull);
      expect(prefs.getInt(prefRateLastPromptMs), isNull);
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isTrue,
      );

      shouldThrow = false;
      await controller.openStoreForRating();
      expect(storeCalls, 2);
      expect(prefs.getBool(prefRateOptedOut), isTrue);
      expect(prefs.getInt(prefRateLastPromptMs), now.millisecondsSinceEpoch);
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );
    });

    test('ScheduleRepository.resetAllData clears all pref_rate_* keys', () async {
      var now = DateTime(2026, 12, 1, 10, 0);
      final controller = AppRatingController(
        now: () => now,
        openPlayStore: () async {},
      );
      final repository = ScheduleRepository(platformService: _NoopPlatform());
      await repository.initialize();

      await controller.recordActiveSession();
      now = now.add(AppRatingController.minTenure);
      await controller.markPromptShown();
      await controller.markRatedOrOptedOut();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(prefRateFirstActiveMs), isTrue);
      expect(prefs.containsKey(prefRateLastPromptMs), isTrue);
      expect(prefs.containsKey(prefRatePromptCount), isTrue);
      expect(prefs.containsKey(prefRateOptedOut), isTrue);

      await repository.resetAllData();

      expect(prefs.containsKey(prefRateFirstActiveMs), isFalse);
      expect(prefs.containsKey(prefRateLastPromptMs), isFalse);
      expect(prefs.containsKey(prefRatePromptCount), isFalse);
      expect(prefs.containsKey(prefRateOptedOut), isFalse);

      // Eligibility must be re-earned after Reset All.
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );
      await controller.recordActiveSession();
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isFalse,
      );
      now = now.add(AppRatingController.minTenure);
      expect(
        await controller.shouldPrompt(
          hasNotificationAccess: true,
          hasActiveEngagement: true,
        ),
        isTrue,
      );
    });
  });

  group('showRateAppDialog', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        'renders cleanly on 360px phone at 1.4x text scale and returns choices ($mode)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          RateAppChoice? result;
          var hasOpened = false;

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.4),
                ),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      hasOpened = true;
                      result = await showRateAppDialog(context);
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Open and verify appearance + Rate choice.
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(hasOpened, isTrue);
          expect(tester.takeException(), isNull);
          expect(find.text('Rate Notiflow'), findsOneWidget);
          expect(
            find.text(
              'If Notiflow helps keep your notifications calm, a quick rating on Google Play helps others discover it.',
            ),
            findsOneWidget,
          );
          expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);

          final alert = tester.widget<AlertDialog>(find.byType(AlertDialog));
          final expectedSurface = mode == ThemeMode.dark
              ? AppTheme.darkSurfaceContainerLow
              : AppTheme.lightSurfaceContainerLow;
          expect(alert.backgroundColor, expectedSurface);
          expect(alert.shape, appDialogShape());

          await tester.tap(find.byKey(const ValueKey('rate-app-confirm')));
          await tester.pumpAndSettle();
          expect(result, RateAppChoice.rate);

          // Verify Not now choice.
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('rate-app-later')));
          await tester.pumpAndSettle();
          expect(result, RateAppChoice.later);

          // Verify Don't ask again choice.
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('rate-app-never')));
          await tester.pumpAndSettle();
          expect(result, RateAppChoice.never);

          // Verify barrier dismissal returns null.
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tapAt(const Offset(5, 5));
          await tester.pumpAndSettle();
          expect(result, isNull);
          expect(find.byType(AlertDialog), findsNothing);
          expect(tester.takeException(), isNull);

          await tester.runAsync(() async {
            await GoogleFonts.pendingFonts();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
          await tester.pumpAndSettle();
        },
      );
    }
  });
}
