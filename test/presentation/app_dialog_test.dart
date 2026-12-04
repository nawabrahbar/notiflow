import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/app_dialog.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Confirmation dialog is readable and safe in $mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = null;
                  result = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AppConfirmationDialog(
                      title: 'Delete an app with a very long display name?',
                      message: List.filled(
                        20,
                        'This removes its saved rules and keeps other apps.',
                      ).join(' '),
                      confirmLabel: 'Delete',
                      destructive: true,
                      onCancel: () => Navigator.pop(ctx, false),
                      onConfirm: () => Navigator.pop(ctx, true),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final confirm = tester.widget<FilledButton>(find.byType(FilledButton));
      final colors = mode == ThemeMode.dark
          ? AppTheme.darkTheme.colorScheme
          : AppTheme.lightTheme.colorScheme;
      expect(confirm.style!.backgroundColor!.resolve({}), colors.error);
      expect(confirm.style!.foregroundColor!.resolve({}), colors.onError);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        await GoogleFonts.pendingFonts();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
    });
  }
}
