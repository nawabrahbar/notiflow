import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/services/backup_codec.dart';
import 'package:notification_handler/data/services/backup_inspection.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';

void main() {
  final now = DateTime.utc(2026);
  final app = ManagedApp(
    id: 'app',
    packageName: 'com.example',
    displayName: 'Example',
    createdAt: now,
    updatedAt: now,
  );
  final rule = ScheduleRule(
    id: 'rule',
    appId: app.id,
    startTime: const TimeOfDayValue(hour: 9, minute: 0),
    endTime: const TimeOfDayValue(hour: 17, minute: 0),
    daysOfWeek: const {1},
    createdAt: now,
    updatedAt: now,
  );

  Map<String, dynamic> backup() => {
    'app': 'Notiflow',
    'format': 'notiflow-backup-v1',
    'managedApps': [app.toJson()],
    'schedules': [rule.toJson()],
  };

  test(
    'inspects global VIPs independently and rejects malformed sections',
    () async {
      final valid = backup()
        ..['globalVips'] = [
          {
            'id': 'vip',
            'name': 'Alice',
            'aliases': ['Mom'],
            'enabled': false,
          },
        ];
      final inspected = await inspectBackup(BackupCodec.encode(valid));
      expect(inspected.payload['globalVips'], valid['globalVips']);
      for (final raw in [
        [
          {'id': '', 'name': 'Alice'},
        ],
        [
          {'id': 'vip', 'name': '  '},
        ],
        [
          {
            'id': 'vip',
            'name': 'Alice',
            'aliases': [1],
          },
        ],
        [
          {'id': 'vip', 'name': 'Alice', 'enabled': 'yes'},
        ],
        [
          {'id': 'vip', 'name': 'Alice'},
          {'id': 'vip', 'name': 'Bob'},
        ],
        'invalid',
      ]) {
        final result = await inspectBackup(
          BackupCodec.encode({...valid, 'globalVips': raw}),
        );
        expect(result.payload.containsKey('globalVips'), isFalse);
        expect(result.unavailableSections.containsKey('globalVips'), isTrue);
        expect(result.apps, hasLength(1));
      }
      final future = await inspectBackup(
        BackupCodec.encode({
          ...valid,
          'sectionVersions': {'globalVips': 2},
        }),
      );
      expect(future.unavailableSections.containsKey('globalVips'), isTrue);
    },
  );

  test('inspects older encoded files without inventing sections', () async {
    final old = await inspectBackup(BackupCodec.encode(backup()));
    expect(old.apps.single.packageName, 'com.example');
    expect(old.rules.single.appId, 'app');
    expect(old.templates, isEmpty);
    expect(old.payload.containsKey('ruleTemplates'), isFalse);
    final encoded = backup()..['format'] = 'notiflow-backup-v2';
    expect(
      (await inspectBackup(BackupCodec.encode(encoded))).rules,
      hasLength(1),
    );
  });

  test('ignores obsolete phone-sound settings in older backups', () async {
    final old = backup()..['settings'] = {'phoneSoundEnabled': 'obsolete'};
    final inspected = await inspectBackup(BackupCodec.encode(old));
    expect(inspected.payload['settings'], {'phoneSoundEnabled': 'obsolete'});
  });

  test(
    'validates profile identity between Activity events and Digest windows',
    () async {
      final payload = backup()
        ..['activity'] = {
          'events': [
            {
              'id': 'event',
              'packageName': 'com.example',
              'userId': 999,
              'timestampMs': 1000,
              'action': 'silenced',
              'historyOnly': false,
              'windowId': 'window',
            },
          ],
          'windows': [
            {
              'id': 'window',
              'packageName': 'com.example',
              'userId': 999,
              'startMs': 0,
              'endMs': 2000,
            },
          ],
          'ranges': [],
        };
      await inspectBackup(BackupCodec.encode(payload));
      final activity = payload['activity'] as Map<String, dynamic>;
      final window =
          (activity['windows'] as List).single as Map<String, dynamic>;
      window['userId'] = 0;
      final inspected = await inspectBackup(BackupCodec.encode(payload));
      expect(inspected.unavailableSections, contains('activity'));
      expect(inspected.rules, hasLength(1));
    },
  );

  test(
    'rejects unknown versions, modes, identities and orphaned rules',
    () async {
      final unsupported = backup()..['format'] = 'notiflow-backup-v3';
      final wrongApp = backup()..['app'] = 'Other';
      final badMode = backup()
        ..['schedules'] = [rule.toJson()..['mode'] = 'unknown'];
      final duplicate = backup()
        ..['managedApps'] = [app.toJson(), app.toJson()];
      final orphan = backup()
        ..['schedules'] = [rule.copyWith(appId: 'missing').toJson()];
      for (final input in [unsupported, wrongApp]) {
        await expectLater(
          inspectBackup(BackupCodec.encode(input)),
          throwsFormatException,
        );
      }
      for (final input in [badMode, duplicate, orphan]) {
        final inspected = await inspectBackup(BackupCodec.encode(input));
        expect(inspected.unavailableSections, isNotEmpty);
      }
    },
  );

  test(
    'rejects malformed present sections rather than treating them as empty',
    () async {
      final malformed = backup()..['ruleTemplates'] = null;
      final inspected = await inspectBackup(BackupCodec.encode(malformed));
      expect(inspected.unavailableSections, contains('ruleTemplates'));
      expect(inspected.rules, hasLength(1));
    },
  );
  test(
    'skips unknown and newer sections while preserving valid rules',
    () async {
      final payload = backup()
        ..['futureFeature'] = {'value': true}
        ..['insights'] = {'buckets': [], 'coverage': []}
        ..['sectionVersions'] = {'insights': 2};
      final inspected = await inspectBackup(BackupCodec.encode(payload));
      expect(inspected.rules, hasLength(1));
      expect(inspected.payload, isNot(contains('insights')));
      expect(
        inspected.unavailableSections.keys,
        containsAll(['futureFeature', 'insights']),
      );
    },
  );

  test('accepts primary and Dual copies of one app', () async {
    final payload = backup()
      ..['managedApps'] = [
        app.toJson(),
        app.copyWith(id: 'clone', userId: 999).toJson(),
      ];
    final inspected = await inspectBackup(BackupCodec.encode(payload));
    expect(inspected.apps, hasLength(2));
    expect(inspected.unavailableSections, isEmpty);
  });

  test(
    'accepts categories-only backups and isolates invalid assignments',
    () async {
      final payload = <String, dynamic>{
        'app': 'Notiflow',
        'format': 'notiflow-backup-v2',
        'appCategories': {
          'items': [
            {'id': 'study', 'label': 'Study', 'iconId': 'apps'},
          ],
          'assignments': {'com.example': 'study'},
        },
      };
      expect(
        (await inspectBackup(BackupCodec.encode(payload))).payload,
        contains('appCategories'),
      );
      payload['appCategories']['assignments'] = {'com.example': 'missing'};
      final inspected = await inspectBackup(BackupCodec.encode(payload));
      expect(inspected.unavailableSections, contains('appCategories'));
    },
  );
}
