import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:notification_handler/data/services/app_update_controller.dart';
import 'package:notification_handler/data/services/in_app_update_service.dart';
import 'package:notification_handler/presentation/widgets/app_update_notice.dart';

AppUpdateInfo updateInfo({
  UpdateAvailability availability = UpdateAvailability.updateAvailable,
  InstallStatus install = InstallStatus.unknown,
  bool flexible = true,
  bool immediate = true,
  int version = 14,
}) => AppUpdateInfo(
  updateAvailability: availability,
  immediateUpdateAllowed: immediate,
  immediateAllowedPreconditions: null,
  flexibleUpdateAllowed: flexible,
  flexibleAllowedPreconditions: null,
  availableVersionCode: version,
  installStatus: install,
  packageName: 'com.notificationhandler.notification_handler',
  clientVersionStalenessDays: null,
  updatePriority: 5,
);

class FakeUpdateService extends InAppUpdateService {
  final states = StreamController<InstallStatus>.broadcast(sync: true);
  AppUpdateInfo info = updateInfo();
  Completer<AppUpdateInfo>? checkGate;
  Exception? checkError;
  Exception? completeError;
  Exception? storeError;
  AppUpdateResult result = AppUpdateResult.success;
  int checks = 0;
  int flexibleStarts = 0;
  int immediateStarts = 0;
  int completions = 0;
  int storeOpens = 0;
  bool supported = true;

  @override
  bool get isSupported => supported;

  @override
  Stream<InstallStatus> get installUpdates => states.stream;

  @override
  Future<AppUpdateInfo> checkForUpdate() async {
    checks++;
    if (checkError case final error?) throw error;
    return checkGate?.future ?? info;
  }

  @override
  Future<AppUpdateResult> startFlexibleUpdate() async {
    flexibleStarts++;
    return result;
  }

  @override
  Future<AppUpdateResult> performImmediateUpdate() async {
    immediateStarts++;
    return result;
  }

  @override
  Future<void> completeFlexibleUpdate() async {
    completions++;
    if (completeError case final error?) throw error;
  }

  @override
  Future<void> openPlayStore() async {
    storeOpens++;
    if (storeError case final error?) throw error;
  }
}

void main() {
  group('App update controller', () {
    late FakeUpdateService service;
    late AppUpdateController controller;
    late DateTime now;

    setUp(() {
      service = FakeUpdateService();
      now = DateTime(2026, 12, 5);
      controller = AppUpdateController(service: service, now: () => now);
    });
    tearDown(() async {
      controller.dispose();
      await service.states.close();
    });

    test(
      'deduplicates checks, throttles resumes and permits a manual refresh',
      () async {
        service.checkGate = Completer<AppUpdateInfo>();
        final first = controller.check();
        final second = controller.check(force: true);
        expect(service.checks, 1);
        service.checkGate!.complete(service.info);
        await Future.wait([first, second]);
        controller.dismiss();
        await controller.check();
        expect(service.checks, 1);
        now = now.add(AppUpdateController.checkInterval);
        await controller.check();
        expect(service.checks, 2);
        expect(controller.showNotice, isFalse);
        await controller.check(force: true);
        expect(service.checks, 3);
        expect(controller.showNotice, isTrue);
      },
    );

    test(
      'new version and Reset All restore a dismissed reminder without storage',
      () async {
        await controller.check();
        controller.dismiss();
        service.info = updateInfo(version: 15);
        now = now.add(AppUpdateController.checkInterval);
        await controller.check();
        expect(controller.showNotice, isTrue);
        controller.dismiss();
        controller.resetReminder();
        await controller.check();
        expect(service.checks, 3);
        expect(controller.showNotice, isTrue);
      },
    );

    test('unavailable is not up to date, and failed automatic checks retry after five minutes', () async {
      service.checkError = PlatformException(code: 'PLAY_UNAVAILABLE');
      await controller.check();
      expect(controller.status, AppUpdateStatus.unavailable);
      expect(controller.showNotice, isFalse);
      await controller.check();
      expect(service.checks, 1);
      now = now.add(const Duration(minutes: 5));
      service.checkError = null;
      service.info = updateInfo(
        availability: UpdateAvailability.updateNotAvailable,
      );
      await controller.check();
      expect(controller.status, AppUpdateStatus.upToDate);
      expect(service.checks, 2);
    });

    test(
      'unsupported platforms neither call Play nor offer a Play Store fallback',
      () async {
        service.supported = false;
        await controller.check(force: true);
        expect(service.checks, 0);
        expect(controller.status, AppUpdateStatus.unavailable);
        expect(controller.needsStore, isFalse);
      },
    );

    test('normal releases use flexible consent, not immediate, and wait for downloaded state', () async {
      await controller.check();
      await controller.act();
      expect(service.flexibleStarts, 1);
      expect(service.immediateStarts, 0);
      expect(controller.status, AppUpdateStatus.downloading);
      expect(controller.busy, isFalse);
      service.states.add(InstallStatus.downloaded);
      expect(controller.actionLabel, 'Restart to update');
      service.states.add(InstallStatus.downloading);
      expect(controller.status, AppUpdateStatus.downloaded);
      await controller.act();
      expect(service.completions, 1);
      expect(controller.status, AppUpdateStatus.installing);
    });

    test('cancelled consent stays optional, with a manual retry', () async {
      service.result = AppUpdateResult.userDeniedUpdate;
      await controller.check();
      await controller.act();
      expect(controller.status, AppUpdateStatus.available);
      expect(controller.showNotice, isFalse);
      expect(controller.error, isNull);
      await controller.check();
      expect(controller.showNotice, isFalse);
      service.result = AppUpdateResult.success;
      await controller.act();
      expect(service.flexibleStarts, 2);
    });

    test('failed download can be retried, with no false completion', () async {
      service.result = AppUpdateResult.inAppUpdateFailed;
      await controller.check();
      await controller.act();
      expect(controller.status, AppUpdateStatus.available);
      expect(controller.error, 'Update failed. Please try again.');
      expect(service.completions, 0);
      service.result = AppUpdateResult.success;
      await controller.act();
      service.states.add(InstallStatus.failed);
      expect(controller.status, AppUpdateStatus.available);
      expect(controller.error, isNotNull);
      service.states.add(InstallStatus.unknown);
      expect(controller.error, isNotNull);
      await controller.act();
      service.states.add(InstallStatus.downloaded);
      expect(controller.error, isNull);
    });

    test('recovers a download from a previous process and re-shows readiness after Later', () async {
      service.info = updateInfo(install: InstallStatus.downloading);
      await controller.check();
      expect(controller.status, AppUpdateStatus.downloading);
      controller.dismiss();
      service.states.add(InstallStatus.downloaded);
      expect(controller.showNotice, isTrue);
      expect(service.flexibleStarts, 0);
    });

    test('recovered downloaded update survives offline checks and failed completion', () async {
      service.info = updateInfo(install: InstallStatus.downloaded);
      await controller.check();
      service.checkError = PlatformException(code: 'OFFLINE');
      await controller.check(force: true);
      expect(controller.status, AppUpdateStatus.downloaded);
      service.completeError = PlatformException(code: 'INSTALL_FAILED');
      await controller.act();
      expect(controller.status, AppUpdateStatus.downloaded);
      expect(controller.error, contains('Could not restart'));
      service.completeError = null;
      await controller.act();
      expect(service.completions, 2);
      expect(controller.status, AppUpdateStatus.installing);
    });

    test(
      'immediate-only releases go to the store only after a user action',
      () async {
        service.info = updateInfo(flexible: false);
        await controller.check();
        expect(controller.needsStore, isTrue);
        expect(service.storeOpens, 0);
        await controller.act();
        expect(service.storeOpens, 1);
        expect(service.immediateStarts, 0);
        service.storeError = PlatformException(code: 'PLAY_STORE_UNAVAILABLE');
        await controller.act();
        expect(controller.error, contains('installed and enabled'));
      },
    );

    test(
      'late foreground snapshots cannot overwrite newer download events',
      () async {
        service.info = updateInfo(install: InstallStatus.downloading);
        await controller.check();
        service.checkGate = Completer<AppUpdateInfo>();
        final check = controller.check(force: true);
        expect(controller.busy, isTrue);
        service.states.add(InstallStatus.downloaded);
        service.checkGate!.complete(service.info);
        await check;
        expect(controller.busy, isFalse);
        expect(controller.status, AppUpdateStatus.downloaded);
        expect(controller.actionLabel, 'Restart to update');
      },
    );

    test('interrupted immediate flow resumes only when allowed, without a cancellation loop', () async {
      service.info = updateInfo(
        availability: UpdateAvailability.developerTriggeredUpdateInProgress,
        install: InstallStatus.downloading,
      );
      service.result = AppUpdateResult.userDeniedUpdate;
      await controller.check();
      expect(controller.shouldResumeImmediate, isTrue);
      await controller.act();
      expect(service.immediateStarts, 1);
      expect(controller.shouldResumeImmediate, isFalse);
      await controller.check();
      expect(controller.shouldResumeImmediate, isFalse);
      await controller.act();
      expect(service.immediateStarts, 2);
    });

    test('fresh eligibility prevents a duplicate download or a disallowed immediate flow', () async {
      await controller.check();
      service.info = updateInfo(install: InstallStatus.downloading);
      await controller.act();
      expect(service.flexibleStarts, 0);
      expect(controller.status, AppUpdateStatus.downloading);
      service.states.add(InstallStatus.failed);
      service.info = updateInfo(
        availability: UpdateAvailability.developerTriggeredUpdateInProgress,
        flexible: false,
        immediate: false,
      );
      await controller.check(force: true);
      expect(controller.shouldResumeImmediate, isFalse);
      expect(controller.needsStore, isTrue);
    });

    test(
      'late checks and events cannot notify a disposed controller',
      () async {
        final other = AppUpdateController(service: service);
        var notifications = 0;
        other.addListener(() => notifications++);
        service.checkGate = Completer<AppUpdateInfo>();
        final check = other.check();
        other.dispose();
        final before = notifications;
        service.checkGate!.complete(service.info);
        await check;
        expect(notifications, before);
      },
    );

    for (final brightness in Brightness.values) {
      testWidgets(
        'update notice fits large text and keeps Later usable: $brightness',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });
          await controller.check();
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(2.4)),
                child: child!,
              ),
              home: Scaffold(body: AppUpdateNotice(controller: controller)),
            ),
          );
          expect(find.text('Update available'), findsOneWidget);
          service.info = updateInfo(install: InstallStatus.downloaded);
          await controller.check(force: true);
          await tester.pump();
          expect(find.text('Restart to update'), findsOneWidget);
          await tester.tap(find.text('Later'));
          await tester.pump();
          expect(find.text('Update ready'), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  });
}
