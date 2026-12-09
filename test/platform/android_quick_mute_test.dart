import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/platform/android_notification_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final platform = AndroidNotificationPlatform();

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'native state is decoded and extend sends only an atomic duration command',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'changeGlobalOverride');
        expect(call.arguments, {'action': 'extend', 'durationMs': 900000});
        return jsonEncode({
          'initialized': true,
          'overrides': [
            {
              'id': 'native',
              'appId': 'global_mute',
              'mode': 'block',
              'startMs': 1700000000000,
              'endMs': 1700000900000,
            },
          ],
        });
      });
      final state = await platform.changeGlobalOverride(
        action: 'extend',
        duration: const Duration(minutes: 15),
      );
      expect(state.initialized, isTrue);
      expect(
        state.overrides.single.endDateTime.millisecondsSinceEpoch,
        1700000900000,
      );
    },
  );

  test('commit, reconciliation and permission failures propagate instead of fake success', () async {
    for (final code in [
      'QUICK_MUTE_ERROR',
      'QUICK_MUTE_RECONCILIATION_ERROR',
      'NOTIFICATION_ACCESS_REQUIRED',
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(code: code);
      });
      await expectLater(
        platform.changeGlobalOverride(action: 'end'),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', code)),
      );
    }
  });

  test(
    'missing or malformed native state is not treated as an empty mute',
    () async {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      await expectLater(platform.readGlobalOverrides(), throwsStateError);
      messenger.setMockMethodCallHandler(channel, (_) async => 'not JSON');
      await expectLater(platform.readGlobalOverrides(), throwsFormatException);
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw MissingPluginException('unavailable');
      });
      await expectLater(
        platform.readGlobalOverrides(),
        throwsA(isA<MissingPluginException>()),
      );
    },
  );

  test('ordinary schedule sync exposes native persistence failures', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'SCHEDULE_SYNC_ERROR');
    });
    await expectLater(
      platform.syncSchedules(managedApps: [], schedules: [], overrides: []),
      throwsA(isA<PlatformException>()),
    );
  });

}
