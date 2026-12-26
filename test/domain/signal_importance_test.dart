import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/global_vip.dart';
import 'package:notification_handler/platform/android_notification_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');

  test('legacy importance remains inert until Reset All', () async {
    const legacy =
        '{"importantKeywords":["invoice"],"ignoredSenders":{"app":["Mom"]}}';
    SharedPreferences.setMockInitialValues({'pref_signal_importance': legacy});
    final payloads = <Map<String, dynamic>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getGlobalOverrides' ||
              call.method == 'changeGlobalOverride') {
            return jsonEncode({'initialized': true, 'overrides': []});
          }
          if (call.method == 'syncSchedules') {
            payloads.add(
              Map<String, dynamic>.from(
                jsonDecode((call.arguments as Map)['payload'] as String)
                    as Map,
              ),
            );
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final repository = ScheduleRepository(
      platformService: AndroidNotificationPlatform(),
    );
    addTearDown(repository.dispose);
    await repository.initialize();
    await repository.saveGlobalVip(const GlobalVip(id: '1', name: 'Mom'));
    await repository.resetAllRules();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pref_signal_importance'), legacy);
    expect(payloads, isNotEmpty);
    expect(
      payloads.every((payload) => !payload.containsKey('signalImportance')),
      isTrue,
    );
    await repository.resetAllData();
    expect(prefs.containsKey('pref_signal_importance'), isFalse);
  });
}
