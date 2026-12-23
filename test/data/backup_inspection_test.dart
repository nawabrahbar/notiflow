import 'dart:convert';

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
    'inspects old JSON and encoded files without inventing sections',
    () async {
      final old = await inspectBackup(jsonEncode(backup()));
      expect(old.apps.single.packageName, 'com.example');
      expect(old.rules.single.appId, 'app');
      expect(old.templates, isEmpty);
      expect(old.payload.containsKey('ruleTemplates'), isFalse);
      final encoded = backup()..['format'] = 'notiflow-backup-v2';
      expect(
        (await inspectBackup(BackupCodec.encode(encoded))).rules,
        hasLength(1),
      );
    },
  );

  test('ignores obsolete phone-sound settings in older backups', () async {
    final old = backup()..['settings'] = {'phoneSoundEnabled': 'obsolete'};
    final inspected = await inspectBackup(jsonEncode(old));
    expect(inspected.payload['settings'], {'phoneSoundEnabled': 'obsolete'});
  });

  test('validates profile identity between Activity events and Digest windows', () async {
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
    await inspectBackup(jsonEncode(payload));
    final activity = payload['activity'] as Map<String, dynamic>;
    final window = (activity['windows'] as List).single as Map<String, dynamic>;
    window['userId'] = 0;
    await expectLater(inspectBackup(jsonEncode(payload)), throwsFormatException);
  });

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
      for (final input in [unsupported, wrongApp, badMode, duplicate, orphan]) {
        await expectLater(
          inspectBackup(jsonEncode(input)),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'rejects malformed present sections rather than treating them as empty',
    () async {
      final malformed = backup()..['ruleTemplates'] = null;
      await expectLater(
        inspectBackup(jsonEncode(malformed)),
        throwsFormatException,
      );
    },
  );
}
