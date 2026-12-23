import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/domain/models/dual_app_detection.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/dual_app_sheet.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  final now = DateTime(2026, 6, 15, 10, 30);

  ManagedApp buildOriginalApp({bool isHistoryOnly = false}) => ManagedApp(
    id: 'app-whatsapp',
    packageName: 'com.whatsapp',
    displayName: 'WhatsApp',
    createdAt: now,
    updatedAt: now,
    isHistoryOnly: isHistoryOnly,
  );

  DetectedDualApp buildDualApp() => DetectedDualApp(
    packageName: 'com.whatsapp',
    userId: 999,
    displayName: 'WhatsApp (Dual)',
    detectedAt: now,
  );

  List<ScheduleRule> buildSampleRules() => [
    ScheduleRule(
      id: 'rule-overnight',
      appId: 'app-whatsapp',
      name: 'Night Quiet',
      mode: ScheduleMode.blockDuring,
      startTime: const TimeOfDayValue(hour: 22, minute: 0),
      endTime: const TimeOfDayValue(hour: 7, minute: 0),
      daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
      createdAt: now,
      updatedAt: now,
    ),
    ScheduleRule(
      id: 'rule-allow',
      appId: 'app-whatsapp',
      name: 'Work Window',
      mode: ScheduleMode.allowDuring,
      startTime: const TimeOfDayValue(hour: 9, minute: 30),
      endTime: const TimeOfDayValue(hour: 17, minute: 15),
      daysOfWeek: const {1, 2, 3, 4, 5},
      createdAt: now,
      updatedAt: now,
    ),
    ScheduleRule(
      id: 'rule-permanent',
      appId: 'app-whatsapp',
      name: 'Always Silent',
      mode: ScheduleMode.allDayBlock,
      startTime: const TimeOfDayValue(hour: 0, minute: 0),
      endTime: const TimeOfDayValue(hour: 23, minute: 59),
      daysOfWeek: const {1, 2, 3, 4, 5, 6, 7},
      createdAt: now,
      updatedAt: now,
    ),
  ];

  group('ManagedApp dual-profile support', () {
    test('defaults userId to 0 with backwards-compatible JSON', () {
      final app = buildOriginalApp();
      expect(app.userId, 0);
      expect(app.isDualCopy, isFalse);
      expect(app.appKey, 'com.whatsapp');

      final json = app.toJson();
      expect(json.containsKey('userId'), isFalse);

      final restored = ManagedApp.fromJson(json);
      expect(restored.userId, 0);
      expect(restored.isDualCopy, isFalse);
      expect(restored.appKey, 'com.whatsapp');
      expect(restored, equals(app));
      expect(restored.hashCode, equals(app.hashCode));
    });

    test('serializes and compares non-zero userId correctly', () {
      final base = buildOriginalApp();
      final dual = base.copyWith(
        id: 'app-whatsapp-dual',
        displayName: 'WhatsApp (Dual)',
        userId: 999,
      );
      expect(dual.userId, 999);
      expect(dual.isDualCopy, isTrue);
      expect(dual.appKey, 'com.whatsapp#999');
      expect(dual, isNot(equals(base)));

      final json = dual.toJson();
      expect(json['userId'], 999);

      final restored = ManagedApp.fromJson(json);
      expect(restored, equals(dual));
      expect(restored.hashCode, equals(dual.hashCode));
      expect(restored.appKey, 'com.whatsapp#999');
    });
  });

  group('DetectedDualApp model', () {
    test('supports ISO-8601 and epoch-ms JSON parsing and equality', () {
      final dual = buildDualApp();
      expect(dual.appKey, 'com.whatsapp#999');

      final fromIso = DetectedDualApp.fromJson(dual.toJson());
      expect(fromIso, equals(dual));
      expect(fromIso.hashCode, equals(dual.hashCode));

      final fromEpoch = DetectedDualApp.fromJson({
        'packageName': 'com.whatsapp',
        'userId': 999,
        'displayName': 'WhatsApp (Dual)',
        'detectedAt': now.millisecondsSinceEpoch,
      });
      expect(fromEpoch, equals(dual));
    });

    test('throws FormatException for userId 0', () {
      expect(
        () => DetectedDualApp.fromJson({
          'packageName': 'com.whatsapp',
          'userId': 0,
          'displayName': 'WhatsApp',
          'detectedAt': now.toIso8601String(),
        }),
        throwsFormatException,
      );
    });
  });

  group('showDualAppRulesSheet', () {
    Future<void> flushFontsAndSettle(WidgetTester tester) async {
      await tester.pump();
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pumpAndSettle();
    }

    Future<void> pumpSheetHost(
      WidgetTester tester, {
      required Size size,
      required ThemeMode themeMode,
      required ManagedApp originalApp,
      required DetectedDualApp dualApp,
      required List<ScheduleRule> rules,
      required bool use24HourFormat,
      required void Function(bool? result) onResult,
      double textScale = 1.0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const ValueKey('open-dual-sheet'),
                  onPressed: () async {
                    final result = await showDualAppRulesSheet(
                      context,
                      dualApp: dualApp,
                      originalApp: originalApp,
                      originalRules: rules,
                      use24HourFormat: use24HourFormat,
                    );
                    onResult(result);
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await flushFontsAndSettle(tester);
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final size in [const Size(390, 844), const Size(900, 1000)]) {
        testWidgets(
          'renders rules, hides package IDs, respects constraints, and returns action results ($mode, ${size.width.toInt()}x${size.height.toInt()})',
          (tester) async {
            bool? sheetResult = false;
            final originalApp = buildOriginalApp();
            final dualApp = buildDualApp();
            final rules = buildSampleRules();

            await pumpSheetHost(
              tester,
              size: size,
              themeMode: mode,
              originalApp: originalApp,
              dualApp: dualApp,
              rules: rules,
              use24HourFormat: false,
              onResult: (value) => sheetResult = value,
            );

            await tester.tap(find.byKey(const ValueKey('open-dual-sheet')));
            await flushFontsAndSettle(tester);
            expect(tester.takeException(), isNull);

            expect(find.text('Cloned app detected'), findsOneWidget);
            expect(
              find.text(
                'You have a cloned copy of WhatsApp (WhatsApp (Dual)). '
                'Would you like to apply the same rules from WhatsApp?',
              ),
              findsOneWidget,
            );
            expect(find.text('RULES TO APPLY (3)'), findsOneWidget);
            expect(find.text('Night Quiet'), findsOneWidget);
            expect(find.text('Work Window'), findsOneWidget);
            expect(find.text('Always Silent'), findsOneWidget);
            expect(find.text('Block'), findsOneWidget);
            expect(find.text('Allow'), findsOneWidget);
            expect(find.text('Permanent'), findsOneWidget);
            expect(find.text('10:00 PM – 7:00 AM · Every day'), findsOneWidget);
            expect(find.text('9:30 AM – 5:15 PM · Mon–Fri'), findsOneWidget);
            expect(find.text('All day · Every day'), findsOneWidget);
            expect(
              find.text(
                'You can edit or separate rules for WhatsApp (Dual) anytime in Apps.',
              ),
              findsOneWidget,
            );

            // Package identifiers must never appear in user-facing UI.
            expect(find.textContaining('com.whatsapp'), findsNothing);

            // Verify bottom-sheet height <= 85% and tablet width <= 640.
            final outerSheetRect = tester.getRect(find.byType(BottomSheet));
            final innerSheetRect = tester.getRect(
              find.byKey(const ValueKey('dual-app-sheet')),
            );
            expect(outerSheetRect.height, lessThanOrEqualTo(size.height * 0.85 + 0.5));
            if (size.width > 640) {
              expect(innerSheetRect.width, lessThanOrEqualTo(640.5));
            }

            // Tap Apply same rules -> returns true.
            await tester.tap(find.byKey(const ValueKey('dual-app-apply')));
            await flushFontsAndSettle(tester);
            expect(sheetResult, isTrue);
            expect(find.text('Cloned app detected'), findsNothing);

            // Re-open and tap Not now -> returns false.
            await tester.tap(find.byKey(const ValueKey('open-dual-sheet')));
            await flushFontsAndSettle(tester);
            await tester.tap(find.byKey(const ValueKey('dual-app-not-now')));
            await flushFontsAndSettle(tester);
            expect(sheetResult, isFalse);

            // Re-open and dismiss via barrier -> returns null.
            await tester.tap(find.byKey(const ValueKey('open-dual-sheet')));
            await flushFontsAndSettle(tester);
            await tester.tapAt(const Offset(10, 10));
            await flushFontsAndSettle(tester);
            expect(sheetResult, isNull);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('formats times in 24-hour format and handles large text scale', (
      tester,
    ) async {
      await pumpSheetHost(
        tester,
        size: const Size(390, 844),
        themeMode: ThemeMode.light,
        originalApp: buildOriginalApp(),
        dualApp: buildDualApp(),
        rules: buildSampleRules(),
        use24HourFormat: true,
        textScale: 1.4,
        onResult: (_) {},
      );

      await tester.tap(find.byKey(const ValueKey('open-dual-sheet')));
      await flushFontsAndSettle(tester);
      expect(tester.takeException(), isNull);

      expect(find.text('22:00 – 07:00 · Every day'), findsOneWidget);
      expect(find.text('09:30 – 17:15 · Mon–Fri'), findsOneWidget);
      expect(find.text('All day · Every day'), findsOneWidget);
      expect(find.textContaining('com.whatsapp'), findsNothing);
    });

    testWidgets('shows history-only explanation when original app is history-only', (
      tester,
    ) async {
      await pumpSheetHost(
        tester,
        size: const Size(390, 844),
        themeMode: ThemeMode.dark,
        originalApp: buildOriginalApp(isHistoryOnly: true),
        dualApp: buildDualApp(),
        rules: const [],
        use24HourFormat: false,
        onResult: (_) {},
      );

      await tester.tap(find.byKey(const ValueKey('open-dual-sheet')));
      await flushFontsAndSettle(tester);
      expect(tester.takeException(), isNull);

      expect(find.text('History-only recording will be enabled'), findsOneWidget);
      expect(find.textContaining('com.whatsapp'), findsNothing);
    });
  });
}
