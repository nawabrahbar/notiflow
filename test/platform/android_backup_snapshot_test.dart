import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/platform/android_notification_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notificationhandler/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('passes only the selected sections to the native snapshot', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getBackupSnapshot');
      expect(call.arguments['categories'], ['history']);
      expect(call.arguments['includeInsights'], false);
      return '{"activity":{"events":[]}}';
    });

    final snapshot = await AndroidNotificationPlatform.getBackupSnapshot(
      categories: {'history'},
      includeInsights: false,
    );
    expect(snapshot.keys, ['activity']);
  });

  test('surfaces snapshot failures instead of returning empty data', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'BACKUP_SNAPSHOT_ERROR');
    });
    await expectLater(
      AndroidNotificationPlatform.getBackupSnapshot(
        categories: {},
        includeInsights: true,
      ),
      throwsA(isA<PlatformException>()),
    );
  });
}
