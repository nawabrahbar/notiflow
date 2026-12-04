import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

import 'in_app_update_service.dart';

enum AppUpdateStatus {
  idle,
  checking,
  upToDate,
  unavailable,
  available,
  downloading,
  downloaded,
  installing,
}

/// One coordinator per app shell. Reminder and check timing stay in memory.
class AppUpdateController extends ChangeNotifier {
  AppUpdateController({
    InAppUpdateService service = const InAppUpdateService(),
    DateTime Function()? now,
  }) : _service = service,
       _now = now ?? DateTime.now;

  static const checkInterval = Duration(hours: 6);
  final InAppUpdateService _service;
  final DateTime Function() _now;
  StreamSubscription<InstallStatus>? _subscription;
  Future<void>? _check;
  DateTime? _lastCheck;
  AppUpdateInfo? _info;
  bool _disposed = false;
  bool _actionBusy = false;
  bool _dismissed = false;
  bool _immediateDeclined = false;
  int _installRevision = 0;
  AppUpdateStatus status = AppUpdateStatus.idle;
  String? error;

  bool get busy =>
      _actionBusy || _check != null || status == AppUpdateStatus.checking;
  bool get canResumeImmediate =>
      _info?.updateAvailability ==
          UpdateAvailability.developerTriggeredUpdateInProgress &&
      _info?.immediateUpdateAllowed == true;
  bool get shouldResumeImmediate => canResumeImmediate && !_immediateDeclined;
  bool get showNotice =>
      !_dismissed &&
      (error != null ||
          status == AppUpdateStatus.available ||
          status == AppUpdateStatus.downloading ||
          status == AppUpdateStatus.downloaded ||
          status == AppUpdateStatus.installing);
  bool get needsStore =>
      _service.isSupported &&
      (status == AppUpdateStatus.unavailable ||
          (status == AppUpdateStatus.available &&
              _info?.flexibleUpdateAllowed != true &&
              !canResumeImmediate));

  String get actionLabel => switch (status) {
    AppUpdateStatus.checking => 'Checking...',
    _
        when error != null &&
            (status == AppUpdateStatus.downloading ||
                status == AppUpdateStatus.installing) =>
      'Check progress',
    AppUpdateStatus.downloading => 'Downloading...',
    AppUpdateStatus.installing => 'Installing...',
    AppUpdateStatus.downloaded => 'Restart to update',
    _ when needsStore => 'Open Google Play',
    _ when canResumeImmediate => 'Continue update',
    AppUpdateStatus.available => 'Update',
    _ => 'Check for updates',
  };

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void dismiss() {
    _dismissed = true;
    if (canResumeImmediate) _immediateDeclined = true;
    _changed();
  }

  void resetReminder() {
    _dismissed = false;
    _immediateDeclined = false;
    _lastCheck = null;
    error = null;
    _changed();
  }

  Future<void> check({bool force = false}) {
    if (_disposed || _actionBusy) return Future.value();
    if (_check case final pending?) return pending;
    if (!force &&
        _lastCheck != null &&
        _now().difference(_lastCheck!) < checkInterval &&
        status != AppUpdateStatus.downloading &&
        status != AppUpdateStatus.downloaded &&
        !shouldResumeImmediate) {
      return Future.value();
    }
    final pending = _checkForUpdate(force: force);
    _check = pending;
    return pending.whenComplete(() {
      _check = null;
      _changed();
    });
  }

  Future<void> _checkForUpdate({required bool force}) async {
    if (!_service.isSupported) {
      status = AppUpdateStatus.unavailable;
      _changed();
      return;
    }
    final previous = status;
    final installRevision = _installRevision;
    if (force) _dismissed = false;
    if (previous != AppUpdateStatus.downloaded &&
        previous != AppUpdateStatus.downloading) {
      status = AppUpdateStatus.checking;
    }
    _changed();
    _lastCheck = _now();
    try {
      final info = await _service.checkForUpdate();
      if (_disposed) return;
      if (_info?.availableVersionCode != info.availableVersionCode) {
        _dismissed = false;
        _immediateDeclined = false;
      }
      _info = info;
      if (_installRevision != installRevision) {
        _changed();
        return;
      }
      error = null;
      if (canResumeImmediate) {
        status = AppUpdateStatus.available;
      } else if (info.installStatus == InstallStatus.downloaded) {
        status = AppUpdateStatus.downloaded;
        _listen();
      } else if (info.installStatus == InstallStatus.downloading ||
          info.installStatus == InstallStatus.pending) {
        status = AppUpdateStatus.downloading;
        _listen();
      } else if (info.installStatus == InstallStatus.installing) {
        status = AppUpdateStatus.installing;
        _listen();
      } else {
        status = switch (info.updateAvailability) {
          UpdateAvailability.updateAvailable ||
          UpdateAvailability.developerTriggeredUpdateInProgress =>
            AppUpdateStatus.available,
          UpdateAvailability.updateNotAvailable => AppUpdateStatus.upToDate,
          UpdateAvailability.unknown => AppUpdateStatus.unavailable,
        };
        if (info.installStatus == InstallStatus.failed) {
          error = 'Update failed. Please try again.';
        }
      }
    } on Exception catch (exception) {
      debugPrint('Could not check for app updates: $exception');
      if (_disposed) return;
      // Do not discard a known download because a refresh was unavailable.
      if (_installRevision == installRevision) {
        status =
            previous == AppUpdateStatus.downloaded ||
                previous == AppUpdateStatus.downloading
            ? previous
            : AppUpdateStatus.unavailable;
      }
      _lastCheck = _now().subtract(checkInterval - const Duration(minutes: 5));
    }
    _changed();
  }

  void _listen() {
    _subscription ??= _service.installUpdates.listen(
      (install) {
        if (_disposed || install == InstallStatus.unknown) return;
        if ((status == AppUpdateStatus.downloaded ||
                status == AppUpdateStatus.installing) &&
            (install == InstallStatus.pending ||
                install == InstallStatus.downloading)) {
          return;
        }
        if (status == AppUpdateStatus.installing &&
            install == InstallStatus.downloaded) {
          return;
        }
        _installRevision++;
        error = null;
        switch (install) {
          case InstallStatus.pending:
          case InstallStatus.downloading:
            status = AppUpdateStatus.downloading;
          case InstallStatus.downloaded:
            status = AppUpdateStatus.downloaded;
            _dismissed = false;
          case InstallStatus.installing:
            status = AppUpdateStatus.installing;
          case InstallStatus.installed:
            status = AppUpdateStatus.upToDate;
          case InstallStatus.failed:
            status = AppUpdateStatus.available;
            error = 'Update failed. Please try again.';
            _dismissed = false;
          case InstallStatus.canceled:
            status = AppUpdateStatus.available;
            _dismissed = true;
          case InstallStatus.unknown:
            return;
        }
        _changed();
      },
      onError: (Object exception, StackTrace stack) {
        debugPrint('Could not monitor app update: $exception\n$stack');
        if (_disposed) return;
        error = 'Could not read update progress. Please check again.';
        _changed();
      },
    );
  }

  Future<void> act() async {
    if (busy || _disposed) return;
    if (status != AppUpdateStatus.available &&
        status != AppUpdateStatus.downloaded &&
        !needsStore) {
      await check(force: true);
      return;
    }
    _actionBusy = true;
    error = null;
    _dismissed = false;
    _changed();
    final completing = status == AppUpdateStatus.downloaded;
    try {
      if (completing) {
        await _service.completeFlexibleUpdate();
        if (!_disposed) status = AppUpdateStatus.installing;
      } else if (needsStore) {
        await _service.openPlayStore();
      } else {
        // A fresh AppUpdateInfo is required for every new Play flow attempt.
        final installRevision = _installRevision;
        final info = await _service.checkForUpdate();
        if (_disposed) return;
        _info = info;
        if (_installRevision != installRevision &&
            (status == AppUpdateStatus.downloaded ||
                status == AppUpdateStatus.downloading ||
                status == AppUpdateStatus.installing)) {
          return;
        }
        if (!canResumeImmediate &&
            info.installStatus == InstallStatus.downloaded) {
          status = AppUpdateStatus.downloaded;
          return;
        }
        if (!canResumeImmediate &&
            (info.installStatus == InstallStatus.pending ||
                info.installStatus == InstallStatus.downloading ||
                info.installStatus == InstallStatus.installing)) {
          status = info.installStatus == InstallStatus.installing
              ? AppUpdateStatus.installing
              : AppUpdateStatus.downloading;
          _listen();
          return;
        }
        if (canResumeImmediate) {
          final result = await _service.performImmediateUpdate();
          if (result == AppUpdateResult.userDeniedUpdate) {
            _immediateDeclined = true;
            _dismissed = true;
          } else if (result == AppUpdateResult.inAppUpdateFailed) {
            throw Exception('Immediate update could not resume');
          }
        } else if (info.updateAvailability ==
            UpdateAvailability.updateNotAvailable) {
          status = AppUpdateStatus.upToDate;
        } else if (info.updateAvailability ==
                UpdateAvailability.updateAvailable &&
            info.flexibleUpdateAllowed) {
          _listen();
          status = AppUpdateStatus.downloading;
          _changed();
          final result = await _service.startFlexibleUpdate();
          if (_disposed) return;
          switch (result) {
            case AppUpdateResult.success:
              // Consent is not download completion. Only Play's install state
              // can enable the restart action.
              break;
            case AppUpdateResult.userDeniedUpdate:
              status = AppUpdateStatus.available;
              _dismissed = true;
            case AppUpdateResult.inAppUpdateFailed:
              throw Exception('Flexible update failed');
          }
        } else {
          status = AppUpdateStatus.available;
          error = 'In-app updates are unavailable. Open Google Play to update.';
        }
      }
    } on Exception catch (exception) {
      debugPrint('Could not update Notiflow: $exception');
      if (_disposed) return;
      if (completing) {
        status = AppUpdateStatus.downloaded;
      } else if (status == AppUpdateStatus.downloading) {
        status = AppUpdateStatus.available;
      }
      error = completing
          ? 'Could not restart to update. Please try again.'
          : needsStore
          ? 'Could not open Google Play. Check that it is installed and enabled.'
          : 'Update failed. Please try again.';
    } finally {
      _actionBusy = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
