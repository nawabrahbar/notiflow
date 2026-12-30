import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/data/services/installed_apps_cache.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/platform/notification_platform_interface.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Batch8Platform extends Fake implements NotificationPlatformInterface {
  bool failLiteDiscovery = false;
  bool failChangedPackages = false;
  List<DiscoveredAppInfo> installedApps = const [];
  int sequence = 1;

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isNotificationAccessGranted() async => true;

  @override
  Future<void> syncSchedulesToNative(String jsonPayload) async {}

  @override
  Future<List<DiscoveredAppInfo>> getInstalledAppsLite() async {
    if (failLiteDiscovery) throw Exception('Discovery unavailable');
    return installedApps;
  }

  @override
  Future<List<DiscoveredAppInfo>> getInstalledApplications() async {
    return installedApps;
  }

  @override
  Future<ChangedPackagesResult?> getChangedPackages(int sequenceNumber) async {
    if (failChangedPackages) throw Exception('Changed packages failed');
    return ChangedPackagesResult(
      sequenceNumber: sequence,
      packageNames: const [],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Batch8Platform platform;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    platform = _Batch8Platform();
    PlatformFactory.instance = platform;
    InstalledAppsCache.instance.resetForTest();
  });

  tearDown(() {
    InstalledAppsCache.instance.resetForTest();
    PlatformFactory.instance = null;
  });

  test(
    'InstalledAppsCache distinguishes failure from empty, retries on recovery, and retains last good list (AUD-UX-004)',
    () async {
      platform.failLiteDiscovery = true;
      await InstalledAppsCache.instance.ensureLoaded();
      expect(InstalledAppsCache.instance.isLoaded, isFalse);
      expect(InstalledAppsCache.instance.lastLoadFailed, isTrue);
      expect(InstalledAppsCache.instance.apps, isEmpty);

      // Recovery on next ensureLoaded without restarting.
      platform.failLiteDiscovery = false;
      platform.installedApps = const [
        DiscoveredAppInfo(packageName: 'com.example.chat', displayName: 'Chat'),
      ];
      await InstalledAppsCache.instance.ensureLoaded();
      expect(InstalledAppsCache.instance.isLoaded, isTrue);
      expect(InstalledAppsCache.instance.lastLoadFailed, isFalse);
      expect(InstalledAppsCache.instance.apps.length, 1);

      // A later refresh failure retains the last good app list.
      platform.failChangedPackages = true;
      await InstalledAppsCache.instance.refreshChanges();
      expect(InstalledAppsCache.instance.lastLoadFailed, isTrue);
      expect(InstalledAppsCache.instance.apps.length, 1);
      expect(InstalledAppsCache.instance.apps.first.packageName, 'com.example.chat');
    },
  );

  test(
    'checkAndActivateDormantApps activates only matching profiles and does not activate absent Dual copy (AUD-UX-005)',
    () async {
      platform.installedApps = const [
        DiscoveredAppInfo(
          packageName: 'com.example.chat',
          displayName: 'Chat',
          userId: 0,
        ),
      ];

      final repository = ScheduleRepository();
      await repository.init();
      await repository.addManagedApp(
        const ManagedApp(
          id: 'primary_dormant',
          packageName: 'com.example.chat',
          displayName: 'Chat',
          userId: 0,
          isDormantVault: true,
        ),
      );
      await repository.addManagedApp(
        const ManagedApp(
          id: 'dual_dormant',
          packageName: 'com.example.chat',
          displayName: 'Chat (Dual)',
          userId: 10,
          isDormantVault: true,
        ),
      );

      final activated = await repository.checkAndActivateDormantApps();
      expect(activated, 1);
      expect(
        repository.managedApps.any((a) => a.id == 'primary_dormant'),
        isTrue,
      );
      expect(
        repository.dormantVaultApps.any((a) => a.id == 'dual_dormant'),
        isTrue,
      );
    },
  );
}
