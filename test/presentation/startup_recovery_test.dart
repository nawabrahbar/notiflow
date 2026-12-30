import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/main.dart' show resolveStartupHome;
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/onboarding_screen.dart';
import 'package:notification_handler/presentation/screens/startup_recovery_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StartupRecoveryPlatform extends Fake
    implements NotificationPlatformInterface {
  int syncCalls = 0;

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<void> syncSchedulesToNative(String jsonPayload) async {
    syncCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late _StartupRecoveryPlatform platform;

  setUp(() {
    platform = _StartupRecoveryPlatform();
    PlatformFactory.instance = platform;
  });

  tearDown(() {
    PlatformFactory.instance = null;
  });

  testWidgets(
    'resolveStartupHome surfaces StartupRecoveryScreen on corrupt VIP data without overwriting it (AUD-TECH-001)',
    (tester) async {
      const corruptVip = '{not-valid-json';
      SharedPreferences.setMockInitialValues({
        'notiflow_global_vips_v1': corruptVip,
      });
      final prefs = await SharedPreferences.getInstance();
      final repository = ScheduleRepository();

      final home = await resolveStartupHome(repository, prefs);
      expect(home, isA<StartupRecoveryScreen>());
      // Stored data must be preserved untouched and nothing empty synced to native.
      expect(prefs.getString('notiflow_global_vips_v1'), corruptVip);
      expect(platform.syncCalls, 0);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: home),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not load saved settings'), findsOneWidget);

      // Retrying while still corrupt keeps the recovery screen and shows error feedback.
      await tester.tap(find.byKey(const ValueKey('startup-recovery-retry')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Stored settings still could not be read'),
        findsOneWidget,
      );
      expect(prefs.getString('notiflow_global_vips_v1'), corruptVip);

      // Repairing the corrupt key allows Retry Startup to proceed normally.
      await prefs.remove('notiflow_global_vips_v1');
      await tester.tap(find.byKey(const ValueKey('startup-recovery-retry')));
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
    },
  );
}
