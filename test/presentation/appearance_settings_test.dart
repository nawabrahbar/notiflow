import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/activity_filters.dart';
import 'package:notification_handler/main.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/settings_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:notification_handler/presentation/widgets/stitch_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'new_screens_test.dart' show MockPlatformService, flushFontsAndSettle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');
  late ScheduleRepository repository;
  late List<String> nativeModes;
  var failThemeSync = false;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    themeModeNotifier.value = ThemeMode.system;
    nativeModes = [];
    failThemeSync = false;
    final platform = MockPlatformService();
    PlatformFactory.mockPlatformService = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'setAppThemeMode':
              nativeModes.add((call.arguments as Map)['mode'] as String);
              if (failThemeSync) throw PlatformException(code: 'THEME_ERROR');
              return null;
            case 'getInsights':
              return jsonEncode({
                'enabled': true,
                'buckets': [],
                'coverage': [],
              });
            case 'getDigestSettings':
              return {'enabled': true, 'permissionGranted': true};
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
    themeModeNotifier.value = ThemeMode.system;
  });

  Future<void> showSettings(
    WidgetTester tester, {
    required Size size,
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      ValueListenableBuilder<ThemeMode>(
        valueListenable: themeModeNotifier,
        builder: (_, mode, _) => MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: AppToastHost(child: child!),
          ),
          home: SettingsScreen(repository: repository, showBackButton: true),
        ),
      ),
    );
    await flushFontsAndSettle(tester);
  }

  Future<void> openAppearance(WidgetTester tester) async {
    final entry = find.byKey(const ValueKey('settings-category-appearance'));
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await flushFontsAndSettle(tester);
  }

  for (final scenario in [
    (size: const Size(390, 844), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(800, 1200), mode: ThemeMode.dark, scale: 1.3),
    (size: const Size(1024, 1100), mode: ThemeMode.dark, scale: 1.3),
    (size: const Size(390, 844), mode: ThemeMode.dark, scale: 2.0),
  ]) {
    testWidgets('Appearance selection at $scenario', (tester) async {
      themeModeNotifier.value = scenario.mode;
      await showSettings(tester, size: scenario.size, scale: scenario.scale);
      expect(find.byType(StitchThemeSwitch), findsNothing);
      await openAppearance(tester);
      expect(find.byType(StitchThemeSwitch), findsNothing);
      expect(
        tester
            .widget<RadioGroup<ThemeMode>>(find.byType(RadioGroup<ThemeMode>))
            .groupValue,
        scenario.mode,
      );
      final dark = find.byKey(const ValueKey('appearance-theme-dark'));
      final system = find.byKey(const ValueKey('appearance-theme-system'));
      final light = find.byKey(const ValueKey('appearance-theme-light'));
      if (scenario.mode == ThemeMode.dark) {
        await tester.ensureVisible(light);
        await tester.tap(light);
        await flushFontsAndSettle(tester);
      }
      for (final entry in [dark, system, light]) {
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await flushFontsAndSettle(tester);
      }
      expect(themeModeNotifier.value, ThemeMode.light);
      expect(
        (await SharedPreferences.getInstance()).getString('pref_theme_mode'),
        'light',
      );
      expect(nativeModes, [
        if (scenario.mode == ThemeMode.dark) 'light',
        'dark',
        'system',
        'light',
      ]);
      expect(tester.takeException(), isNull);
      if (scenario.size.width < 900) {
        await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
        await flushFontsAndSettle(tester);
        expect(
          find.byKey(const ValueKey('settings-subpage-back')),
          findsNothing,
        );
      } else {
        expect(
          find.byKey(const ValueKey('settings-detail-appearance')),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('native failure is shown and retry synchronizes selection', (
    tester,
  ) async {
    await showSettings(tester, size: const Size(390, 844));
    await openAppearance(tester);
    failThemeSync = true;
    await tester.tap(find.byKey(const ValueKey('appearance-theme-dark')));
    await flushFontsAndSettle(tester);
    expect(themeModeNotifier.value, ThemeMode.dark);
    expect(
      find.text('Could not fully update appearance. Please try again.'),
      findsOneWidget,
    );
    failThemeSync = false;
    await tester.tap(find.byKey(const ValueKey('appearance-theme-retry')));
    await flushFontsAndSettle(tester);
    expect(nativeModes, ['dark', 'dark']);
    expect(find.byKey(const ValueKey('appearance-theme-retry')), findsNothing);
  });

  testWidgets('Reset All clears selected theme and returns to System', (
    tester,
  ) async {
    activityFilters.value = ActivityFilters(
      datePreset: ActivityDatePreset.today,
      unreadOnly: true,
    );
    addTearDown(() => activityFilters.value = ActivityFilters());
    await showSettings(tester, size: const Size(390, 844));
    await openAppearance(tester);
    await tester.tap(find.byKey(const ValueKey('appearance-theme-dark')));
    await flushFontsAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
    await flushFontsAndSettle(tester);
    final backup = find.byKey(const ValueKey('settings-category-backup-data'));
    await tester.ensureVisible(backup);
    await tester.tap(backup);
    await flushFontsAndSettle(tester);
    final reset = find.byKey(const ValueKey('settings-reset'));
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await flushFontsAndSettle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Reset All'));
    await flushFontsAndSettle(tester);
    expect(themeModeNotifier.value, ThemeMode.system);
    expect(activityFilters.value.hasActiveFor(isDigest: true), isFalse);
    expect(
      (await SharedPreferences.getInstance()).containsKey('pref_theme_mode'),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });
}
