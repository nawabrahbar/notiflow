import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/platform/android_notification_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Activity and Digest reads retain Activity revisions', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      final event = {
        'id': '42',
        'activityRevision': 123,
        'digestRevision': 1,
        'hiddenSummaryVersions': [
          {'id': '17', 'revision': 8},
        ],
      };
      if (call.method == 'getActivityLog') return jsonEncode([event]);
      if (call.method == 'getDigest') {
        return jsonEncode([
          {
            'id': 5,
            'packageName': 'example',
            'appName': 'Example',
            'startMs': 1000,
            'endMs': 2000,
            'events': [event],
          },
        ]);
      }
      throw MissingPluginException();
    });
    final activity = await AndroidNotificationPlatform.fetchNativeActivityLog(
      throwOnError: true,
    );
    final digest = await AndroidNotificationPlatform.fetchDigest(
      throwOnError: true,
    );
    expect(activity.single['activityRevision'], 123);
    expect(digest.single.events.single['activityRevision'], 123);
    expect(activity.single['hiddenSummaryVersions'], [
      {'id': '17', 'revision': 8},
    ]);
    expect(digest.single.events.single['hiddenSummaryVersions'], [
      {'id': '17', 'revision': 8},
    ]);
  });

  test(
    'sends exact snapshot versions and returns deleted and stale ids',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'deleteActivityEventVersions');
        expect(call.arguments, {
          'events': [
            {
              'id': 42,
              'revision': 7,
              'hiddenSummaries': [
                {'id': 17, 'revision': 8},
              ],
            },
            {'id': 43, 'revision': 2, 'hiddenSummaries': []},
          ],
        });
        return {
          'deletedIds': ['42'],
          'staleIds': ['43'],
        };
      });
      final result =
          await AndroidNotificationPlatform.deleteActivityEventVersions([
            {
              'id': '42',
              'activityRevision': 7,
              'title': 'selected',
              'hiddenSummaryVersions': [
                {'id': '17', 'revision': 8},
              ],
            },
            {'id': '43', 'activityRevision': 2, 'hiddenSummaryVersions': []},
          ]);
      expect(result.deletedIds, ['42']);
      expect(result.staleIds, ['43']);
    },
  );

  test(
    'errors and malformed native outcomes are not treated as success',
    () async {
      final events = <Map<String, dynamic>>[
        {'id': '1', 'activityRevision': 1, 'hiddenSummaryVersions': []},
      ];
      for (final code in [
        'ACTIVITY_DELETE_ERROR',
        'ACTIVITY_RECONCILIATION_ERROR',
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async {
          throw PlatformException(code: code);
        });
        await expectLater(
          AndroidNotificationPlatform.deleteActivityEventVersions(events),
          throwsA(isA<PlatformException>().having((e) => e.code, 'code', code)),
        );
      }
      for (final response in [
        null,
        'not a map',
        {
          'deletedIds': [1],
          'staleIds': [],
        },
        {'deletedIds': [], 'staleIds': []},
        {
          'deletedIds': ['1'],
          'staleIds': ['1'],
        },
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => response);
        await expectLater(
          AndroidNotificationPlatform.deleteActivityEventVersions(events),
          throwsFormatException,
        );
      }
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw MissingPluginException();
      });
      await expectLater(
        AndroidNotificationPlatform.deleteActivityEventVersions(events),
        throwsA(isA<MissingPluginException>()),
      );
    },
  );

  test('missing or malformed hidden summary snapshots fail closed', () async {
    for (final event in <Map<String, dynamic>>[
      {'id': '1', 'activityRevision': 1},
      {
        'id': '1',
        'activityRevision': 1,
        'hiddenSummaryVersions': [
          {'id': '2'},
        ],
      },
    ]) {
      await expectLater(
        AndroidNotificationPlatform.deleteActivityEventVersions([event]),
        throwsFormatException,
      );
    }
  });
}
