import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:notification_handler/presentation/widgets/quick_mute_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/schedule_repository_test.dart' show NativeMutePlatform;
import 'new_screens_test.dart' show flushFontsAndSettle, pumpFor;

class SetupMutePlatform extends NativeMutePlatform {
  int setupCalls = 0;
  @override
  Future<void> openNotificationAccessSettings() async {
    ++setupCalls;
  }
}

class ExpiringMuteRepository extends ScheduleRepository {
  ExpiringMuteRepository({required super.platformService});
  bool expired = false;
  @override
  TemporaryOverride? get activeGlobalMute =>
      expired ? null : super.activeGlobalMute;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> flushToastFonts(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
    });
    await tester.pump();
  }

  Future<void> showCard(
    WidgetTester tester,
    ScheduleRepository repo, {
    ThemeData? theme,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: QuickMuteAllCard(repository: repo),
          ),
        ),
      ),
    );
    await flushFontsAndSettle(tester);
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    AppToast.hide();
    PlatformFactory.mockPlatformService = null;
  });

  testWidgets(
    'missing Notification Access offers setup without displaying a successful mute',
    (tester) async {
      final platform = SetupMutePlatform()
        ..mutationError = PlatformException(
          code: 'NOTIFICATION_ACCESS_REQUIRED',
        );
      PlatformFactory.mockPlatformService = platform;
      final repo = ScheduleRepository(platformService: platform);
      addTearDown(repo.dispose);
      await repo.initialize();
      await showCard(tester, repo);
      await tester.tap(find.byKey(const Key('quick_mute_all_15')));
      await flushToastFonts(tester);
      await pumpFor(tester, const Duration(milliseconds: 400));
      expect(
        find.text('Enable Notification Access to use Quick Mute.'),
        findsOneWidget,
      );
      expect(find.text('All apps muted'), findsNothing);
      await tester.tap(find.text('Set up'));
      await pumpFor(tester, const Duration(milliseconds: 400));
      expect(platform.setupCalls, 1);
      expect(repo.activeGlobalMute, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('failed native commit is visible and a later tap can retry', (
    tester,
  ) async {
    final platform = NativeMutePlatform()..failMutation = true;
    final repo = ScheduleRepository(platformService: platform);
    addTearDown(repo.dispose);
    await repo.initialize();
    await showCard(tester, repo);
    await tester.tap(find.byKey(const Key('quick_mute_all_15')));
    await flushToastFonts(tester);
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(
      find.text('Could not update Quick Mute. Please try again.'),
      findsOneWidget,
    );
    expect(repo.activeGlobalMute, isNull);
    AppToast.hide();
    await pumpFor(tester, const Duration(milliseconds: 300));
    platform.failMutation = false;
    await tester.tap(find.byKey(const Key('quick_mute_all_15')));
    await flushFontsAndSettle(tester);
    expect(find.text('All apps muted'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
    'countdown returns to presets on expiry without a repository notification',
    (tester) async {
      final platform = NativeMutePlatform();
      final repo = ExpiringMuteRepository(platformService: platform);
      addTearDown(repo.dispose);
      await repo.initialize();
      await repo.setTemporaryMute(
        appId: 'global_mute',
        duration: const Duration(minutes: 15),
      );
      await showCard(tester, repo);
      expect(find.text('All apps muted'), findsOneWidget);
      repo.expired = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('quick_mute_all_15')), findsOneWidget);
      expect(find.text('All apps muted'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
