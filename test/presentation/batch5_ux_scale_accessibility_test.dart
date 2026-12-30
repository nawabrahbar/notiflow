import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/app_details_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:notification_handler/presentation/widgets/stitch_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Batch5Platform extends Fake implements NotificationPlatformInterface {
  bool failSync = false;

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<void> syncSchedulesToNative(String jsonPayload) async {
    if (failSync) {
      throw Exception('Simulated native sync failure');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late _Batch5Platform platform;
  late ScheduleRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    platform = _Batch5Platform();
    PlatformFactory.instance = platform;
    repository = ScheduleRepository();
    await repository.init();
  });

  tearDown(() {
    PlatformFactory.instance = null;
  });

  testWidgets(
    'StitchSwitch provides 48x48 dp interactive bounds and optional semanticsLabel (AUD-A11Y-002)',
    (tester) async {
      var value = false;
      var taps = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) => StitchSwitch(
                  value: value,
                  semanticsLabel: 'Enable quiet shield',
                  onChanged: (next) {
                    taps++;
                    setState(() => value = next);
                  },
                ),
              ),
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byType(StitchSwitch));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel('Enable quiet shield'), findsOneWidget);

      await tester.tap(find.byType(StitchSwitch));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(value, isTrue);
    },
  );

  testWidgets(
    'AppDetailsScreen awaits temporary mute write and shows error toast on failure (AUD-UX-002, AUD-SCALE-003)',
    (tester) async {
      const app = ManagedApp(
        id: 'app_chat',
        packageName: 'com.example.chat',
        displayName: 'Very Long Messaging Application Name',
      );
      await repository.addManagedApp(app);

      platform.failSync = true;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(600, 800),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: AppToastHost(
              child: AppDetailsScreen(repository: repository, app: app),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.bySemanticsLabel('15m Mute'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Could not update temporary mute'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Muted "Very Long Messaging Application Name"'),
        findsNothing,
      );
    },
  );
}
