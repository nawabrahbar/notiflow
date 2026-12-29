import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/main_navigation_shell.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/theme/presentation_motion.dart';
import 'package:notification_handler/presentation/widgets/animated_metric_count.dart';
import 'package:notification_handler/presentation/widgets/tactile_press.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'new_screens_test.dart' show MockPlatformService, flushFontsAndSettle;

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('TactilePress scales on press, springs back, and honors reduced motion', (
    tester,
  ) async {
    final animations = ValueNotifier(true);
    addTearDown(animations.dispose);
    var tapped = 0;

    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            PresentationMotion(notifier: animations, child: child!),
        home: Scaffold(
          body: Center(
            child: TactilePress(
              pressedScale: 0.95,
              child: InkWell(
                key: const ValueKey('tactile-target'),
                onTap: () => tapped++,
                child: const SizedBox(width: 120, height: 48),
              ),
            ),
          ),
        ),
      ),
    );

    final target = find.byKey(const ValueKey('tactile-target'));
    double currentScale() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

    expect(currentScale(), 1.0);
    final gesture = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    expect(currentScale(), 0.95);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(currentScale(), 1.0);
    expect(tapped, 1);

    // Reduced motion keeps scale fixed at 1.0 while preserving taps.
    animations.value = false;
    await tester.pump();
    final reducedGesture = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    expect(currentScale(), 1.0);
    await reducedGesture.up();
    await tester.pump();
    expect(tapped, 2);
  });

  testWidgets('MainNavigationShell tab switch animates and respects reduced motion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final platform = MockPlatformService();
    PlatformFactory.mockPlatformService = platform;
    addTearDown(() => PlatformFactory.mockPlatformService = null);
    final repository = ScheduleRepository(platformService: platform);
    addTearDown(repository.dispose);
    await repository.initialize();

    final animations = ValueNotifier(true);
    addTearDown(animations.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) =>
            PresentationMotion(notifier: animations, child: child!),
        home: MainNavigationShell(repository: repository),
      ),
    );
    await flushFontsAndSettle(tester);

    final navBar = find.byKey(const ValueKey('phone-floating-nav-bar'));
    final transition = find.byKey(const ValueKey('main-shell-tab-transition'));
    expect(transition, findsNothing);

    await tester.tap(
      find.descendant(of: navBar, matching: find.text('Settings')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(transition, findsOneWidget);
    await flushFontsAndSettle(tester);
    expect(transition, findsNothing);

    // Reduced motion omits the tab transition transform immediately.
    animations.value = false;
    await tester.pump();
    await tester.tap(
      find.descendant(of: navBar, matching: find.text('Dashboard')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(transition, findsNothing);
  });

  testWidgets('AnimatedMetricCount rolls with single accessible text and settles', (
    tester,
  ) async {
    final animations = ValueNotifier(true);
    addTearDown(animations.dispose);

    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            PresentationMotion(notifier: animations, child: child!),
        home: const Scaffold(
          body: Center(
            child: AnimatedMetricCount(
              count: 25,
              style: TextStyle(fontSize: 28),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final textWidget = tester.widget<Text>(find.byType(Text));
    expect(textWidget.semanticsLabel, '25');
    expect(int.parse(textWidget.data!), inExclusiveRange(0, 25));

    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byType(Text)).data, '25');
  });
}
