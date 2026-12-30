import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/insights_screen.dart';
import 'package:notification_handler/presentation/screens/permission_screen.dart';
import 'package:notification_handler/presentation/screens/schedule_editor_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Batch4Platform extends Fake implements NotificationPlatformInterface {
  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => false;

  @override
  Future<void> syncSchedulesToNative(String jsonPayload) async {}

  @override
  Future<void> openNotificationAccessSettings() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const bridgeChannel = MethodChannel('com.notificationhandler/bridge');
  late ScheduleRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PlatformFactory.instance = _Batch4Platform();
    repository = ScheduleRepository();
    await repository.init();
  });

  tearDown(() {
    PlatformFactory.instance = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridgeChannel, null);
  });

  testWidgets(
    'PermissionScreen uses active theme primary/onPrimary pairs and wraps at 2x text (AUD-A11Y-001)',
    (tester) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: theme,
              home: PermissionScreen(
                repository: repository,
                isInitialSetup: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final button = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Open Android Settings'),
        );
        final bg = button.style?.backgroundColor?.resolve({});
        final fg = button.style?.foregroundColor?.resolve({});
        expect(bg, theme.colorScheme.primary);
        expect(fg, theme.colorScheme.onPrimary);
      }
    },
  );

  testWidgets(
    'InsightsScreen preserves valid app names and never shows package identifiers (AUD-UI-001)',
    (tester) async {
      final now = DateTime.now();
      final hour1 = DateTime(now.year, now.month, now.day, 9).millisecondsSinceEpoch;
      final hour2 = DateTime(now.year, now.month, now.day, 10).millisecondsSinceEpoch;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridgeChannel, (call) async {
            if (call.method == 'getInsights') {
              return {
                'enabled': true,
                'firstRecordedAtMs': hour1,
                'buckets': [
                  {
                    'hourMs': hour1,
                    'packageName': 'com.example.chat',
                    'appName': 'Chat',
                    'allowed': 2,
                    'silenced': 3,
                  },
                  {
                    'hourMs': hour2,
                    'packageName': 'com.example.chat',
                    'appName': 'com.example.chat',
                    'allowed': 1,
                    'silenced': 1,
                  },
                  {
                    'hourMs': hour1,
                    'packageName': 'com.example.unknown',
                    'appName': '   ',
                    'allowed': 0,
                    'silenced': 2,
                  },
                ],
              };
            }
            return null;
          });

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const InsightsScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chat · 7'), findsOneWidget);
      expect(find.text('App name unavailable · 2'), findsOneWidget);
      expect(find.textContaining('com.example.chat'), findsNothing);
      expect(find.textContaining('com.example.unknown'), findsNothing);
    },
  );

  testWidgets(
    'ScheduleEditorScreen wraps weekday buttons without overflow and exposes full day semantics (AUD-SCALE-001)',
    (tester) async {
      const app = ManagedApp(
        id: 'app_chat',
        packageName: 'com.example.chat',
        displayName: 'Chat',
      );
      final sizes = [
        const Size(320, 740),
        const Size(600, 800),
        const Size(800, 800),
      ];

      for (final size in sizes) {
        for (final scale in [1.0, 2.0]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: ScheduleEditorScreen(
                  repository: repository,
                  app: app,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          for (final dayName in const [
            'Monday',
            'Tuesday',
            'Wednesday',
            'Thursday',
            'Friday',
            'Saturday',
            'Sunday',
          ]) {
            expect(find.bySemanticsLabel(dayName), findsOneWidget);
          }
        }
      }
    },
  );
}
