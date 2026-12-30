import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/global_vip.dart';
import 'package:notification_handler/presentation/widgets/global_vip_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AUD-FEAT-001: VIP overlap detection and non-blocking notice', () {
    test(
      'findOverlappingVips matches name/alias overlaps across case, spaces, and disabled entries while excluding self',
      () {
        const alice = GlobalVip(
          id: 'vip_1',
          name: 'Alice',
          aliases: ['Al', 'Mom'],
          enabled: true,
        );
        const bob = GlobalVip(
          id: 'vip_2',
          name: 'Bob',
          aliases: ['Robert'],
          enabled: false,
        );

        // Name-to-alias overlap with whitespace and case differences
        expect(
          findOverlappingVips(
            existing: const [alice, bob],
            name: '  mom ',
          ).map((v) => v.id),
          ['vip_1'],
        );

        // Alias-to-alias overlap with a disabled entry
        expect(
          findOverlappingVips(
            existing: const [alice, bob],
            name: 'Charlie',
            aliases: const ['ROBERT'],
          ).map((v) => v.id),
          ['vip_2'],
        );

        // Editing the same entry excludes itself
        expect(
          findOverlappingVips(
            existing: const [alice, bob],
            name: 'Alice',
            aliases: const ['Al'],
            excludingId: 'vip_1',
          ),
          isEmpty,
        );
      },
    );

    testWidgets(
      'GlobalVipEditor shows a non-blocking warning on overlap and cancels without writing',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final repo = ScheduleRepository();
        await repo.init();
        await repo.saveGlobalVip(
          const GlobalVip(
            id: 'vip_existing',
            name: 'Alex',
            aliases: ['Lex'],
            enabled: false,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () =>
                      showGlobalVipEditor(context, repository: repo),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('global-vip-overlap-warning')),
          findsNothing,
        );

        await tester.enterText(
          find.byKey(const ValueKey('global-vip-name')),
          '  lex ',
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('global-vip-overlap-warning')),
          findsOneWidget,
        );
        expect(find.textContaining('Alex (disabled)'), findsOneWidget);

        // Cancel leaves repository unchanged
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(repo.globalVips.length, 1);
      },
    );
  });

  group('AUD-FEAT-002: Category manual assignment impact counts', () {
    test(
      'counts manual assignments for delete and restore defaults independently of installed status',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repo = ScheduleRepository();
        await repo.init();

        final custom = await repo.createAppCategory(
          name: 'Focus',
          iconId: 'work',
        );
        expect(repo.manualAssignmentCountForCategory(custom.id), 0);
        expect(repo.manualAssignmentCountRemovedOnRestoreDefaults(), 0);

        await repo.moveAppsToCategory({
          'com.example.one',
          'com.example.uninstalled',
        }, custom.id);
        await repo.moveAppsToCategory({'com.example.social'}, 'social');

        expect(repo.manualAssignmentCountForCategory(custom.id), 2);
        expect(repo.manualAssignmentCountForCategory('social'), 1);
        expect(repo.manualAssignmentCountRemovedOnRestoreDefaults(), 2);
      },
    );
  });
}
