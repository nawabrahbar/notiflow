import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';

import '../../platform/android_notification_platform.dart';

/// Service managing Google Play In-App Updates via Play Core IPC.
/// Google Play handles network access without adding Internet permission here.
class InAppUpdateService {
  const InAppUpdateService();

  static const _methods = MethodChannel('com.notificationhandler/app_updates');
  static const _events = EventChannel(
    'com.notificationhandler/app_update_states',
  );

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<AppUpdateInfo> checkForUpdate() async {
    final raw = await _methods.invokeMapMethod<String, dynamic>(
      'checkForUpdate',
    );
    if (raw == null) {
      throw PlatformException(code: 'UPDATE_CHECK_EMPTY');
    }
    return AppUpdateInfo(
      updateAvailability: UpdateAvailability.values.firstWhere(
        (value) => value.value == raw['updateAvailability'],
      ),
      immediateUpdateAllowed: raw['immediateAllowed'] as bool,
      immediateAllowedPreconditions: null,
      flexibleUpdateAllowed: raw['flexibleAllowed'] as bool,
      flexibleAllowedPreconditions: null,
      availableVersionCode: raw['availableVersionCode'] as int?,
      installStatus: InstallStatus.values.firstWhere(
        (value) => value.value == raw['installStatus'],
      ),
      packageName: raw['packageName'] as String,
      clientVersionStalenessDays: raw['clientVersionStalenessDays'] as int?,
      updatePriority: raw['updatePriority'] as int,
    );
  }

  Stream<InstallStatus> get installUpdates =>
      _events.receiveBroadcastStream().map(
        (raw) => InstallStatus.values.firstWhere((value) => value.value == raw),
      );

  Future<AppUpdateResult> performImmediateUpdate() =>
      _start('performImmediateUpdate');

  Future<AppUpdateResult> startFlexibleUpdate() =>
      _start('startFlexibleUpdate');

  Future<AppUpdateResult> _start(String method) async {
    try {
      await _methods.invokeMethod<void>(method);
      return AppUpdateResult.success;
    } on PlatformException catch (error) {
      if (error.code == 'USER_DENIED_UPDATE') {
        return AppUpdateResult.userDeniedUpdate;
      }
      if (error.code == 'IN_APP_UPDATE_FAILED') {
        return AppUpdateResult.inAppUpdateFailed;
      }
      rethrow;
    }
  }

  Future<void> completeFlexibleUpdate() =>
      _methods.invokeMethod<void>('completeFlexibleUpdate');

  Future<void> openPlayStore() => AndroidNotificationPlatform.openPlayStore();
}
