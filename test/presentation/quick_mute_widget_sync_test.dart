import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/temporary_override.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/theme/presentation_motion.dart';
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
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick_mute_all_15')), findsOneWidget);
      expect(find.text('All apps muted'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('active Quick Mute is compact without shrinking its actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final platform = NativeMutePlatform();
    final repo = ScheduleRepository(platformService: platform);
    addTearDown(repo.dispose);
    await repo.initialize();
    await showCard(tester, repo);

    final presetsHeight = tester
        .getSize(find.byKey(const ValueKey('presets')))
        .height;
    await tester.tap(find.byKey(const Key('quick_mute_all_15')));
    await flushFontsAndSettle(tester);
    final activeHeight = tester
        .getSize(find.byKey(const ValueKey('active')))
        .height;
    expect(activeHeight, lessThanOrEqualTo(presetsHeight + 40));
    for (final key in ['quick_mute_all_extend', 'quick_mute_all_end']) {
      expect(
        tester.getSize(find.byKey(Key(key))).height,
        greaterThanOrEqualTo(48),
      );
    }
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    (size: const Size(360, 800), scale: 2.0, theme: AppTheme.lightTheme),
    (size: const Size(800, 1200), scale: 1.0, theme: AppTheme.darkTheme),
    (size: const Size(1024, 1100), scale: 1.0, theme: AppTheme.lightTheme),
  ]) {
    testWidgets(
      'active Quick Mute fits ${scenario.size} at ${scenario.scale}x',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final platform = NativeMutePlatform();
        final repo = ScheduleRepository(platformService: platform);
        addTearDown(repo.dispose);
        await repo.initialize();
        await showCard(
          tester,
          repo,
          theme: scenario.theme,
          textScale: scenario.scale,
        );
        await tester.tap(find.byKey(const Key('quick_mute_all_15')));
        await flushFontsAndSettle(tester);
        expect(find.text('All apps muted'), findsOneWidget);
        expect(
          find.byKey(const Key('quick_mute_all_progress')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('quick_mute_all_extend')), findsOneWidget);
        expect(find.byKey(const Key('quick_mute_all_end')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Quick Mute morphs forward, reverses, pulses sanctuary aura and respects reduced motion',
    (tester) async {
      final platform = NativeMutePlatform();
      final repo = ScheduleRepository(platformService: platform);
      final enabled = ValueNotifier(true);
      addTearDown(repo.dispose);
      addTearDown(enabled.dispose);
      await repo.initialize();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (_, child) =>
              PresentationMotion(notifier: enabled, child: child!),
          home: Scaffold(body: QuickMuteAllCard(repository: repo)),
        ),
      );
      await flushFontsAndSettle(tester);
      final page = find.byKey(const ValueKey('quick-mute-morph-page'));
      double pageScale() =>
          tester.widget<Transform>(page).transform.entry(1, 1);

      await tester.tap(find.byKey(const Key('quick_mute_all_15')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(page, findsOneWidget);
      expect(
        find.descendant(
          of: page,
          matching: find.byKey(const ValueKey('active')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: page,
          matching: find.byKey(const Key('quick_mute_all_15')),
        ),
        findsNothing,
      );
      final early = pageScale();
      expect(early, lessThan(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(pageScale(), greaterThan(early));
      final interrupted = pageScale();
      await repo.clearOverride('global_mute');
      await tester.pump();
      expect(pageScale(), closeTo(interrupted, 0.001));
      await tester.pump(const Duration(milliseconds: 100));
      expect(pageScale(), lessThan(interrupted));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick_mute_all_15')), findsOneWidget);

      await tester.tap(find.byKey(const Key('quick_mute_all_15')));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(page, findsNothing);
      expect(find.text('All apps muted'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('quick-mute-sanctuary-aura')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('quick_mute_all_end')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final reverseEarly = pageScale();
      await tester.pump(const Duration(milliseconds: 100));
      expect(pageScale(), lessThan(reverseEarly));
      enabled.value = false;
      await tester.pump();
      expect(page, findsNothing);
      expect(find.byKey(const Key('quick_mute_all_15')), findsOneWidget);

      await tester.tap(find.byKey(const Key('quick_mute_all_15')));
      await tester.pump();
      expect(page, findsNothing);
      expect(find.text('All apps muted'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Quick Mute progress eases on extension and snaps with motion off',
    (tester) async {
      final platform = NativeMutePlatform();
      final now = DateTime.now();
      platform.canonicalGlobals = [
        TemporaryOverride(
          id: 'mute',
          appId: 'global_mute',
          mode: OverrideMode.block,
          startDateTime: now.subtract(const Duration(minutes: 10)),
          endDateTime: now.add(const Duration(minutes: 5)),
          createdAt: now.subtract(const Duration(minutes: 10)),
        ),
      ];
      final repo = ScheduleRepository(platformService: platform);
      final enabled = ValueNotifier(true);
      addTearDown(repo.dispose);
      addTearDown(enabled.dispose);
      await repo.initialize();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (_, child) =>
              PresentationMotion(notifier: enabled, child: child!),
          home: Scaffold(body: QuickMuteAllCard(repository: repo)),
        ),
      );
      await flushFontsAndSettle(tester);
      double progress() => tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('quick_mute_all_progress')),
          )
          .value!;
      final before = progress();
      await tester.tap(find.byKey(const Key('quick_mute_all_extend')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      final halfway = progress();
      expect(halfway, greaterThan(before));
      final actualMute = repo.activeGlobalMute!;
      final actualProgress =
          actualMute.endDateTime.difference(DateTime.now()).inMilliseconds /
          actualMute.endDateTime
              .difference(actualMute.startDateTime)
              .inMilliseconds;
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('quick_mute_all_progress')),
            )
            .semanticsValue,
        '${(actualProgress * 100).round()}%',
      );
      await tester.pump(const Duration(milliseconds: 125));
      expect(progress(), greaterThan(halfway));

      await tester.tap(find.byKey(const Key('quick_mute_all_extend')));
      await tester.pump();
      enabled.value = false;
      await tester.pump();
      final mute = repo.activeGlobalMute!;
      final expected =
          mute.endDateTime.difference(DateTime.now()).inMilliseconds /
          mute.endDateTime.difference(mute.startDateTime).inMilliseconds;
      expect(progress(), closeTo(expected, 0.001));
      expect(find.text('All apps muted'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
