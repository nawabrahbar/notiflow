import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/services/backup_codec.dart';

void main() {
  test('round trips a portable encoded backup', () async {
    final data = <String, dynamic>{
      'format': 'notiflow-backup-v2',
      'managedApps': [
        {'name': 'Example'},
      ],
    };
    final encoded = BackupCodec.encode(data);
    expect(encoded, startsWith(BackupCodec.marker));
    expect(encoded, isNot(contains('Example')));
    expect(await BackupCodec.decode(encoded), data);
  });

  test(
    'rejects plain JSON and accepts encoded backups with a byte-order mark',
    () async {
      await expectLater(
        BackupCodec.decode(jsonEncode({'format': 'notiflow-backup-v1'})),
        throwsFormatException,
      );
      expect(
        await BackupCodec.decode(
          '\uFEFF ${BackupCodec.encode({'format': 'notiflow-backup-v1'})}',
        ),
        {'format': 'notiflow-backup-v1'},
      );
    },
  );

  test('rejects invalid and unsupported files', () async {
    for (final text in [
      'NOTIFLOW3:abc',
      'NOTIFLOW2:broken',
      '[]',
      'not json',
    ]) {
      await expectLater(BackupCodec.decode(text), throwsFormatException);
    }
  });

  test('rejects compressed data larger than the decoded size limit', () async {
    final expanded = List<int>.filled(BackupCodec.maxDecodedBytes + 1, 0x20);
    final encoded =
        '${BackupCodec.marker}${base64Encode(gzip.encode(expanded))}';
    await expectLater(BackupCodec.decode(encoded), throwsFormatException);
  });
}
