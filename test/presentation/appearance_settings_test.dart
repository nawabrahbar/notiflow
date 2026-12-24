import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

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
import 'package:notification_handler/presentation/theme/presentation_motion.dart';
import 'package:notification_handler/presentation/widgets/app_toast.dart';
import 'package:notification_handler/presentation/widgets/stitch_header.dart';
import 'package:notification_handler/presentation/widgets/stitch_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The fake exercises the backend used by shared_preferences without a device.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'new_screens_test.dart' show MockPlatformService, flushFontsAndSettle;

class _ControlledPreferencesStore extends InMemorySharedPreferencesStore {
  _ControlledPreferencesStore(super.data) : super.withData();

  bool failAnimationWrite = false;
  bool failAnimationRemoval = false;
  Completer<void>? animationWriteGate;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.$presentationAnimationsPreferenceKey') {
      await animationWriteGate?.future;
      if (failAnimationWrite) return false;
    }
    return super.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) async {
    if (key == 'flutter.$presentationAnimationsPreferenceKey' &&
        failAnimationRemoval) {
      return false;
    }
    return super.remove(key);
  }
}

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
    presentationAnimationsEnabled.value = true;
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
    presentationAnimationsEnabled.value = true;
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
            child: PresentationMotion(
              notifier: presentationAnimationsEnabled,
              child: AppToastHost(child: child!),
            ),
          ),
          home: SettingsScreen(repository: repository, showBackButton: true),
        ),
      ),
    );
    await flushFontsAndSettle(tester);
  }

  Future<void> openAppearance(WidgetTester tester) async {
    final entry = find.byKey(const ValueKey('settings-category-appearance'));
    if (tester.getSize(find.byType(SettingsScreen)).width < 900) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await flushFontsAndSettle(tester);
  }

  for (final scenario in [
    (size: const Size(390, 844), mode: ThemeMode.light, scale: 1.0),
    (size: const Size(800, 1200), mode: ThemeMode.light, scale: 1.3),
    (size: const Size(800, 1200), mode: ThemeMode.dark, scale: 1.3),
    (size: const Size(1024, 1100), mode: ThemeMode.light, scale: 1.3),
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
      for (final (row, icon) in [
        (system, Icons.brightness_auto_outlined),
        (light, Icons.light_mode_outlined),
        (dark, Icons.dark_mode_outlined),
      ]) {
        final iconFinder = find.descendant(
          of: row,
          matching: find.byIcon(icon),
        );
        expect(iconFinder, findsOneWidget);
        expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
        final radio = find.descendant(
          of: row,
          matching: find.byType(Radio<ThemeMode>),
        );
        expect(radio, findsOneWidget);
        expect(
          tester.getTopLeft(radio).dx,
          greaterThan(tester.getTopLeft(iconFinder).dx),
        );
      }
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
      final animationRow = find.byKey(
        const ValueKey('settings-presentation-animations'),
      );
      await tester.ensureVisible(animationRow);
      final toggle = find.descendant(
        of: animationRow,
        matching: find.byType(StitchSwitch),
      );
      expect(tester.widget<StitchSwitch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await flushFontsAndSettle(tester);
      expect(tester.widget<StitchSwitch>(toggle).value, isFalse);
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

  testWidgets('Appearance radio selection exposes the current choice', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await showSettings(tester, size: const Size(390, 844));
    await openAppearance(tester);
    final system = find.byKey(const ValueKey('appearance-theme-system'));
    final light = find.byKey(const ValueKey('appearance-theme-light'));
    bool isChecked(Finder row) => tester
        .getSemantics(row)
        .getSemanticsData()
        .flagsCollection
        .isChecked == ui.CheckedState.isTrue;
    expect(isChecked(system), isTrue);
    expect(isChecked(light), isFalse);
    await tester.tap(find.text('Light'));
    await flushFontsAndSettle(tester);
    expect(isChecked(system), isFalse);
    expect(isChecked(light), isTrue);
    semantics.dispose();
  });

  for (final size in [const Size(390, 844), const Size(1024, 1100)]) {
    testWidgets('Appearance rows align with other Settings rows at $size', (
      tester,
    ) async {
      await showSettings(tester, size: size);
      final notifications = find.byKey(
        const ValueKey('settings-category-notifications'),
      );
      await tester.ensureVisible(notifications);
      await tester.tap(notifications);
      await flushFontsAndSettle(tester);

      final row = find.byKey(const ValueKey('toggle-24h'));
      await tester.ensureVisible(row);
      final referenceIcon = find.descendant(
        of: row,
        matching: find.byIcon(Icons.schedule_rounded),
      );
      final referenceText = find.text('24-Hour Time Format');
      final referenceGap =
          tester.getTopLeft(referenceText).dx -
          tester.getTopLeft(referenceIcon).dx;

      if (size.width < 900) {
        await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
        await flushFontsAndSettle(tester);
      }
      await openAppearance(tester);
      final themeIcon = find.byIcon(Icons.brightness_auto_outlined);
      final themeText = find.text('System');
      final themeGap =
          tester.getTopLeft(themeText).dx - tester.getTopLeft(themeIcon).dx;
      expect(themeGap, closeTo(referenceGap, 0.1));
      expect(tester.takeException(), isNull);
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

  testWidgets('Animations preference updates immediately and survives reload', (
    tester,
  ) async {
    await showSettings(tester, size: const Size(390, 844));
    await openAppearance(tester);
    final row = find.byKey(const ValueKey('settings-presentation-animations'));
    await tester.ensureVisible(row);
    final toggle = find.descendant(of: row, matching: find.byType(StitchSwitch));
    expect(tester.widget<StitchSwitch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pump();
    expect(presentationAnimationsEnabled.value, isFalse);
    await flushFontsAndSettle(tester);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(presentationAnimationsPreferenceKey), isFalse);
    presentationAnimationsEnabled.value = true;
    loadPresentationAnimations(prefs);
    await tester.pump();
    expect(tester.widget<StitchSwitch>(toggle).value, isFalse);
    await tester.tap(toggle);
    await flushFontsAndSettle(tester);
    expect(prefs.getBool(presentationAnimationsPreferenceKey), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Animations save failure restores value and supports retry', (
    tester,
  ) async {
    final oldStore = SharedPreferencesStorePlatform.instance;
    final store = _ControlledPreferencesStore(await oldStore.getAll());
    SharedPreferencesStorePlatform.instance = store;
    addTearDown(() => SharedPreferencesStorePlatform.instance = oldStore);
    await showSettings(tester, size: const Size(390, 844));
    await openAppearance(tester);
    final row = find.byKey(const ValueKey('settings-presentation-animations'));
    await tester.ensureVisible(row);
    store.failAnimationWrite = true;
    await tester.tap(find.descendant(of: row, matching: find.byType(StitchSwitch)));
    await flushFontsAndSettle(tester);
    expect(presentationAnimationsEnabled.value, isTrue);
    expect((await SharedPreferences.getInstance())
        .containsKey(presentationAnimationsPreferenceKey), isFalse);
    expect(find.text('Could not save animation setting. Please try again.'), findsOneWidget);
    store.failAnimationWrite = false;
    final retry = find.byKey(const ValueKey('animations-retry'));
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await flushFontsAndSettle(tester);
    expect(presentationAnimationsEnabled.value, isFalse);
    expect((await SharedPreferences.getInstance())
        .getBool(presentationAnimationsPreferenceKey), isFalse);
    expect(retry, findsNothing);
  });

  testWidgets('Reset All waits for an in-flight animation preference save', (
    tester,
  ) async {
    final oldStore = SharedPreferencesStorePlatform.instance;
    final store = _ControlledPreferencesStore(await oldStore.getAll());
    SharedPreferencesStorePlatform.instance = store;
    addTearDown(() => SharedPreferencesStorePlatform.instance = oldStore);
    await showSettings(tester, size: const Size(390, 844));
    await openAppearance(tester);
    final row = find.byKey(const ValueKey('settings-presentation-animations'));
    await tester.ensureVisible(row);
    store.animationWriteGate = Completer<void>();
    await tester.tap(find.descendant(of: row, matching: find.byType(StitchSwitch)));
    await tester.pump();
    expect(presentationAnimationsEnabled.value, isFalse);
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
    await tester.pump();
    expect(presentationAnimationsEnabled.value, isFalse);
    store.animationWriteGate!.complete();
    await flushFontsAndSettle(tester);
    expect(presentationAnimationsEnabled.value, isTrue);
    expect((await SharedPreferences.getInstance())
        .containsKey(presentationAnimationsPreferenceKey), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reset failure reloads animation preference and permits retry', (
    tester,
  ) async {
    final oldStore = SharedPreferencesStorePlatform.instance;
    final store = _ControlledPreferencesStore(await oldStore.getAll());
    SharedPreferencesStorePlatform.instance = store;
    addTearDown(() => SharedPreferencesStorePlatform.instance = oldStore);
    await updatePresentationAnimations(false);
    store.failAnimationRemoval = true;
    await showSettings(tester, size: const Size(390, 844));
    final backup = find.byKey(const ValueKey('settings-category-backup-data'));
    await tester.ensureVisible(backup);
    await tester.tap(backup);
    await flushFontsAndSettle(tester);
    final reset = find.byKey(const ValueKey('settings-reset'));
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await flushFontsAndSettle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Reset All'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(presentationAnimationsEnabled.value, isFalse);
    expect((await SharedPreferences.getInstance())
        .getBool(presentationAnimationsPreferenceKey), isFalse);
    expect(
      find.text('Reset could not finish. Some data may already be cleared. Please try again.'),
      findsOneWidget,
    );
    AppToast.hide();
    await flushFontsAndSettle(tester);
    store.failAnimationRemoval = false;
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await flushFontsAndSettle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Reset All'));
    await flushFontsAndSettle(tester);
    expect(presentationAnimationsEnabled.value, isTrue);
    expect((await SharedPreferences.getInstance())
        .containsKey(presentationAnimationsPreferenceKey), isFalse);
    expect(tester.takeException(), isNull);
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
    final animationRow = find.byKey(
      const ValueKey('settings-presentation-animations'),
    );
    await tester.ensureVisible(animationRow);
    await tester.tap(find.descendant(
      of: animationRow,
      matching: find.byType(StitchSwitch),
    ));
    await flushFontsAndSettle(tester);
    expect(presentationAnimationsEnabled.value, isFalse);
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
    expect(presentationAnimationsEnabled.value, isTrue);
    expect(activityFilters.value.hasActiveFor(isDigest: true), isFalse);
    expect(
      (await SharedPreferences.getInstance()).containsKey('pref_theme_mode'),
      isFalse,
    );
    expect(
      (await SharedPreferences.getInstance())
          .containsKey(presentationAnimationsPreferenceKey),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });
}
