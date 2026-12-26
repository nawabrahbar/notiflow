import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/backup_codec.dart';
import 'package:notification_handler/data/services/backup_inspection.dart';
import 'package:notification_handler/domain/models/global_vip.dart';
import 'package:notification_handler/presentation/screens/import_rules_screen.dart';
import 'package:notification_handler/presentation/widgets/selective_backup_dialogs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/schedule_repository_test.dart' show MockPlatformService;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  const vip = GlobalVip(id: 'central', name: 'Alice', aliases: ['Mom']);
  const channel = MethodChannel('com.notificationhandler/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getAppIcons') return <String, dynamic>{};
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets(
    'selective export includes central VIPs and privacy confirmation',
    (tester) async {
      final platform = MockPlatformService();
      final repository = ScheduleRepository(platformService: platform);
      addTearDown(repository.dispose);
      await repository.initialize();
      await repository.saveGlobalVip(vip);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  final selected = await showBackupExportDialog(context);
                  if (selected != null) {
                    await repository.exportSelectiveBackupToFile(selected);
                  }
                },
                child: const Text('Export'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text('Export'));
      expect(
        find.text('Rules, apps, saved rules and global VIPs'),
        findsOneWidget,
      );
      await tap(tester, find.text('Choose file'));
      expect(
        find.textContaining('VIP names and aliases', findRichText: true),
        findsOneWidget,
      );
      await tap(tester, find.text('Continue'));
      final payload = await tester.runAsync(
        () => BackupCodec.decode(platform.lastExportedContent!),
      );
      expect(payload!['globalVips'], [vip.toJson()]);
    },
  );

  for (final scenario in [
    (
      name: 'light phone',
      size: const Size(430, 932),
      brightness: Brightness.light,
    ),
    (
      name: 'dark tablet scaled',
      size: const Size(1024, 1366),
      brightness: Brightness.dark,
    ),
  ]) {
    testWidgets(
      'explicit VIP-only restore review Back and result: ${scenario.name}',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = ScheduleRepository(
          platformService: MockPlatformService(),
        );
        addTearDown(repository.dispose);
        await repository.initialize();
        await repository.saveGlobalVip(vip.copyWith(name: 'Local'));
        final payload =
            jsonDecode(repository.exportRulesJson()) as Map<String, dynamic>;
        payload['globalVips'] = [vip.toJson()];
        final encoded = BackupCodec.encode(payload);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: scenario.brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.2)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      importSelectiveBackupWithUi(context, repository, encoded),
                  child: const Text('Import'),
                ),
              ),
            ),
          ),
        );
        await tap(tester, find.text('Import'));
        expect(
          find.textContaining(
            'Merge updates matching IDs. Replace replaces the central list.',
          ),
          findsOneWidget,
        );
        final choice = find.byKey(const ValueKey('backup-import-global-vips'));
        expect(tester.widget<CheckboxListTile>(choice).value, isFalse);
        await tap(tester, choice);
        await tap(tester, find.text('Review import'));
        expect(find.text('Review restore'), findsOneWidget);
        final review = find.byKey(const ValueKey('import-review-GLOBAL VIPS'));
        expect(
          find.descendant(
            of: review,
            matching: find.text('Alice · Aliases: Mom'),
          ),
          findsOneWidget,
        );
        expect(repository.globalVips.single.name, 'Local');
        await tap(tester, find.text('Back'));
        expect(tester.widget<CheckboxListTile>(choice).value, isTrue);
        await tap(tester, find.text('Replace'));
        await tap(tester, find.text('Review import'));
        expect(
          find.textContaining('Replaces the entire global VIP list'),
          findsOneWidget,
        );
        await tap(tester, find.text('Restore selected'));
        expect(find.text('Import complete'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('import-summary-global-vips')),
          findsOneWidget,
        );
        expect(repository.globalVips.single.name, 'Alice');
        final restarted = ScheduleRepository(
          platformService: MockPlatformService(),
        );
        addTearDown(restarted.dispose);
        await restarted.initialize();
        expect(restarted.globalVips.single.aliases, ['Mom']);
        await tap(tester, find.byKey(const ValueKey('import-summary-done')));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('older and malformed backups do not offer central VIP restore', (
    tester,
  ) async {
    final base = {
      'app': 'Notiflow',
      'format': 'notiflow-backup-v2',
      'managedApps': [],
      'schedules': [],
      'ruleTemplates': [],
    };
    for (final payload in [
      base,
      {...base, 'globalVips': 'invalid'},
    ]) {
      final backup = await tester.runAsync(
        () => inspectBackup(BackupCodec.encode(payload)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showBackupImportDialog(context, backup!),
                child: const Text('Choose'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text('Choose'));
      expect(
        find.byKey(const ValueKey('backup-import-global-vips')),
        findsNothing,
      );
      if (payload.containsKey('globalVips')) {
        final unavailable = find.ancestor(
          of: find.text('Global VIPs'),
          matching: find.byType(CheckboxListTile),
        );
        expect(tester.widget<CheckboxListTile>(unavailable).onChanged, isNull);
      }
      await tap(tester, find.text('Cancel'));
    }
  });
}
