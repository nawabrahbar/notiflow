import 'dart:convert';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/backup_codec.dart';
import 'package:notification_handler/data/services/backup_inspection.dart';
import 'package:notification_handler/domain/models/global_vip.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/platform/android_notification_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Test-only failure injection for shared_preferences' backing store.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'schedule_repository_test.dart' show MockPlatformService;

class FailingVipStore extends InMemorySharedPreferencesStore {
  FailingVipStore(Map<String, Object> data) : super.withData(data);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.pref_vip_state') return false;
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const vip = GlobalVip(id: 'central', name: 'Alice', aliases: ['Mom']);
  final now = DateTime.utc(2026);
  final legacyRule = {
    'id': 'legacy',
    'appKey': 'com.example',
    'packageName': 'com.example',
    'senderPattern': 'Alice',
    'isVip': true,
    'mode': 'allDayAllow',
    'enabled': true,
  };
  const channel = MethodChannel('com.notificationhandler/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<ScheduleRepository> create() async {
    final repository = ScheduleRepository(
      platformService: MockPlatformService(),
    );
    addTearDown(repository.dispose);
    await repository.initialize();
    return repository;
  }

  test('global VIP CRUD persists and both resets clear central data', () async {
    final repository = await create();
    await repository.saveGlobalVip(vip);
    await repository.saveGlobalVip(vip.copyWith(name: 'Bob', enabled: false));
    expect(repository.globalVips.single.name, 'Bob');
    expect((await create()).globalVips.single.enabled, isFalse);
    await repository.deleteGlobalVip(vip.id);
    expect((await create()).globalVips, isEmpty);
    await repository.saveGlobalVip(vip);
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await repository.resetAllRules();
    expect((await create()).globalVips, isEmpty);
    await repository.saveGlobalVip(vip);
    await repository.resetAllData();
    expect(repository.globalVips, isEmpty);
    expect((await create()).globalVips, isEmpty);
  });

  test(
    'upgrades old VIP state and permanently discards per-app rules',
    () async {
      SharedPreferences.setMockInitialValues({
        'pref_sender_rules': jsonEncode([legacyRule]),
        'pref_vip_state': jsonEncode({
          'globalVips': [vip.toJson()],
          'senderRules': [legacyRule],
        }),
      });
      final repository = await create();
      final prefs = await SharedPreferences.getInstance();
      expect(repository.globalVips.single.toJson(), vip.toJson());
      expect(prefs.getString('pref_sender_rules'), isNull);
      expect(jsonDecode(prefs.getString('pref_vip_state')!), {
        'globalVips': [vip.toJson()],
      });
      expect((await create()).globalVips.single.toJson(), vip.toJson());

      await repository.resetAllRules();
      expect((await create()).globalVips, isEmpty);
      await repository.resetAllData();
      expect((await create()).globalVips, isEmpty);
      expect(prefs.getString('pref_sender_rules'), isNull);
    },
  );

  test('malformed VIP state is not overwritten during migration', () async {
    const invalid = '{"globalVips":[{"id":"central"}],"senderRules":[]}';
    SharedPreferences.setMockInitialValues({'pref_vip_state': invalid});
    await expectLater(create(), throwsFormatException);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pref_vip_state'), invalid);
  });

  test('failed VIP persistence preserves the previous global list', () async {
    final repository = await create();
    await repository.saveGlobalVip(vip);
    final original = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = FailingVipStore({
      'flutter.pref_vip_state': jsonEncode({
        'globalVips': [vip.toJson()],
      }),
    });
    addTearDown(() => SharedPreferencesStorePlatform.instance = original);

    await expectLater(
      repository.saveGlobalVip(vip.copyWith(name: 'Changed')),
      throwsStateError,
    );
    expect(repository.globalVips.single.toJson(), vip.toJson());
  });

  test(
    'native sync sends only global VIPs and rolls failed writes back',
    () async {
      final payloads = <Map<String, dynamic>>[];
      var fail = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'syncSchedules') {
          final payload = jsonDecode(
            call.arguments['payload'] as String,
          ) as Map<String, dynamic>;
          if (fail && (payload['globalVips'] as List).isNotEmpty) {
            fail = false;
            throw PlatformException(code: 'SYNC_ERROR');
          }
          payloads.add(payload);
        }
        if (call.method == 'getGlobalOverrides') {
          return '{"initialized":false,"overrides":[]}';
        }
        return null;
      });
      final repository = ScheduleRepository(
        platformService: AndroidNotificationPlatform(),
      );
      addTearDown(repository.dispose);
      await repository.initialize();
      await repository.saveGlobalVip(vip);
      expect(payloads.last['globalVips'], [vip.toJson()]);
      expect(payloads.last.containsKey('senderRules'), isFalse);
      fail = true;
      await expectLater(
        repository.saveGlobalVip(vip.copyWith(name: 'Changed')),
        throwsA(isA<PlatformException>()),
      );
      expect(repository.globalVips.single.toJson(), vip.toJson());
    },
  );

  test(
    'backup global VIP restore is explicit independent and rollback-safe',
    () async {
      final repository = await create();
      await repository.saveGlobalVip(vip);
      final payload =
          jsonDecode(repository.exportRulesJson()) as Map<String, dynamic>;
      expect(payload['globalVips'], [vip.toJson()]);
      payload['globalVips'] = [vip.copyWith(name: 'Restored').toJson()];
      final encoded = BackupCodec.encode(payload);
      await repository.importSelectiveBackup(
        encoded,
        const BackupImportSelection(),
      );
      expect(repository.globalVips.single.name, 'Alice');
      await repository.importSelectiveBackup(
        encoded,
        const BackupImportSelection(importGlobalVips: true),
      );
      expect(repository.globalVips.single.name, 'Restored');
      await repository.importSelectiveBackup(
        BackupCodec.encode({...payload, 'globalVips': []}),
        const BackupImportSelection(
          importGlobalVips: true,
          ruleMode: BackupDataMode.replace,
        ),
      );
      expect(repository.globalVips, isEmpty);
      await repository.saveGlobalVip(vip);
      await expectLater(
        repository.importSelectiveBackup(
          BackupCodec.encode({...payload}..remove('globalVips')),
          const BackupImportSelection(
            importGlobalVips: true,
            ruleMode: BackupDataMode.replace,
          ),
        ),
        throwsFormatException,
      );
      expect(repository.globalVips.single.name, 'Alice');
      await repository.exportSelectiveBackupToFile(
        const BackupExportSelection(),
      );
      final platform = MockPlatformService();
      final failing = ScheduleRepository(platformService: platform);
      addTearDown(failing.dispose);
      await failing.initialize();
      platform.failSync = true;
      await expectLater(
        failing.importSelectiveBackup(
          encoded,
          const BackupImportSelection(importGlobalVips: true),
        ),
        throwsStateError,
      );
      expect((await create()).globalVips.single.name, 'Alice');
    },
  );

  test(
    'Reset All waits for an in-flight VIP commit and cannot resurrect it',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      final payloads = <Map<String, dynamic>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'syncSchedules') {
          payloads.add(
            jsonDecode(call.arguments['payload'] as String)
                as Map<String, dynamic>,
          );
          if (!started.isCompleted) {
            started.complete();
            await release.future;
          }
        }
        if (call.method == 'getGlobalOverrides') {
          return '{"initialized":false,"overrides":[]}';
        }
        return null;
      });
      final repository = ScheduleRepository(
        platformService: AndroidNotificationPlatform(),
      );
      addTearDown(repository.dispose);
      final save = repository.saveGlobalVip(vip);
      await started.future;
      final unrelated = repository.addApp(
        ManagedApp(
          id: 'app',
          packageName: 'com.example',
          displayName: 'Example',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final reset = repository.resetAllData();
      release.complete();
      await save;
      await unrelated;
      await reset;
      expect(repository.globalVips, isEmpty);
      expect(payloads.last['globalVips'], isEmpty);
      expect(payloads.last.containsKey('senderRules'), isFalse);
      expect((await create()).globalVips, isEmpty);
      expect(
        (await SharedPreferences.getInstance()).containsKey('pref_vip_state'),
        isFalse,
      );
    },
  );

  for (final vipFirst in [true, false]) {
    test(
      'VIP and unrelated persistence cannot clobber each other (VIP first: $vipFirst)',
      () async {
        final started = Completer<void>();
        final release = Completer<void>();
        final payloads = <Map<String, dynamic>>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'syncSchedules') {
            payloads.add(
              jsonDecode(call.arguments['payload'] as String)
                  as Map<String, dynamic>,
            );
            if (!started.isCompleted) {
              started.complete();
              await release.future;
            }
          }
          if (call.method == 'getGlobalOverrides') {
            return '{"initialized":false,"overrides":[]}';
          }
          return null;
        });
        final repository = ScheduleRepository(
          platformService: AndroidNotificationPlatform(),
        );
        addTearDown(repository.dispose);
        final app = ManagedApp(
          id: 'app',
          packageName: 'com.example',
          displayName: 'Example',
          createdAt: now,
          updatedAt: now,
        );
        final first = vipFirst
            ? repository.saveGlobalVip(vip)
            : repository.addApp(app);
        await started.future;
        final second = vipFirst
            ? repository.addApp(app)
            : repository.saveGlobalVip(vip);
        release.complete();
        await Future.wait([first, second]);
        expect(payloads.last['globalVips'], [vip.toJson()]);
        expect((payloads.last['managedApps'] as List).single['id'], app.id);
        final restarted = await create();
        expect(restarted.globalVips.single.name, vip.name);
        expect(restarted.allManagedApps.single.id, app.id);
      },
    );
  }
}
