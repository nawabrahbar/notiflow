# Testing Strategy & Verification Guide

## 1. Overview
Reliability in schedule evaluation and notification suppression is critical. A single logic failure could suppress an emergency notification during an allowed window, or allow unwanted notifications during sleep hours.

### NF-004 phone-sound removal (2026-12-10)

| Check | Result |
| --- | --- |
| `flutter analyze` on the changed repository, backup and test files | Passed with no issues |
| Targeted backup inspection, schedule repository and Quick Mute widget-sync tests | 45 passed |
| Native `QuickMutePayloadTest`, app Kotlin and Android-test Kotlin compilation | Passed |
| Release APK packaging and in-place install | Passed; 1.6.6+16 installed and `MainActivity` launched on the connected Android 17 phone |

Commands:

```bash
flutter analyze lib/data/repositories/schedule_repository.dart \
  lib/data/services/backup_inspection.dart \
  test/data/backup_inspection_test.dart \
  test/data/schedule_repository_test.dart
flutter test --reporter expanded \
  test/data/backup_inspection_test.dart \
  test/data/schedule_repository_test.dart \
  test/presentation/quick_mute_widget_sync_test.dart
./android/gradlew -p android :app:testDebugUnitTest \
  --tests 'com.notificationhandler.notification_handler.QuickMutePayloadTest' \
  :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin
flutter build apk --release --android-skip-build-dependency-validation
```

No full suites or instrumentation tests were run. Notiflow was updated in
place without uninstalling, resetting data or changing the phone's ringer mode.
Installed release APK SHA-256:
`77047f83b7c395c744186dd9e2e73b393e35be697e2a4098f5cf6e63f86c70ac`.

### Version 1.6.7 release (2026-12-10)

The PR's Flutter test job found a stale Quick Mute subtitle assertion. The
assertion now matches the notification-only subtitle; the affected
`QuickMuteAllCard mutes all apps, shows live status, extends and ends` test
passed in isolation. No full local suite was run for this correction.

`flutter analyze --no-fatal-infos` on the What's New widget and its test
passed with nine informational lints; the focused `new_screens_test.dart`
`--name "What's New"` selection passed 9 tests. No full suite was run.
`flutter build apk --release --android-skip-build-dependency-validation`
produced version 1.6.7+17. The verified APK was installed in place and launched
on the Android 17 phone, without uninstalling Notiflow or resetting its data.

Release APK SHA-256:
`4166de403261726bfd936b0349aca770bf26b7f6b3bc7fb86940aa99303f078e`.

The subsequent Weekly Insights release-note addition passed the focused
`new_screens_test.dart` test named "What's New waits for startup permission
and shows once per version" and analysis of the two changed Dart files (nine
informational lints). A new 1.6.7+17 APK was verified, installed in place and
launched. Its SHA-256 is
`c5a82c472bf5241b8fd78cfc12141dbb2454fb8cda9680821d74803d4d039754`.

The later 1.6.7 sheet also includes the selected 1.6.4–1.6.6 highlights. The
same focused test passed, including scrolling to the last entry. The rebuilt
and verified 1.6.7+17 APK was installed in place and launched; its SHA-256 is
`5302d225734e8caf97949c89f589c7e1b27e008a9693fbbd25292abf37006b4b`.

## 2. Test Pyramid

### 2.1 Schedule Engine Unit Tests (Dart)
The pure Dart schedule evaluator (`lib/domain/engine/schedule_evaluator.dart`) is tested exhaustively against all edge cases:
- **Normal Intervals (`09:00 -> 18:00`)**:
  - `08:59:59`: BLOCK
  - `09:00:00`: ALLOW
  - `17:59:59`: ALLOW
  - `18:00:00`: ALLOW (boundary definition)
  - `18:00:01`: BLOCK
- **Overnight Intervals (`18:00 -> 06:00`)**:
  - `17:59:59`: BLOCK
  - `18:00:00`: ALLOW
  - `23:59:59`: ALLOW
  - `00:00:00`: ALLOW (Day wrap-around)
  - `05:59:59`: ALLOW
  - `06:00:00`: BLOCK
- **Day of Week Recurrence**:
  - Rules active only on Weekdays (Mon-Fri) vs Weekends (Sat-Sun).
  - Overnight schedules spanning between Sunday night and Monday morning.
- **Same Start/End**:
  - Handled explicitly via `all_day_allow` and `all_day_block` modes.
- **Multiple Schedules per App**:
  - e.g. Allow 08:00-10:00 AND 18:00-22:00.
- **Precedence Hierarchy**:
  - Manual Emergency Override > Temporary Override > Recurring Schedules > Default Allow.
- **Disabled Rules**:
  - Disabled rules never cause suppression.
- **Unmanaged Apps**:
  - Always default to `ALLOW`.

### 2.2 Native Synchronization Tests (Kotlin)
- Serializing and parsing JSON schedule configurations in `NativeScheduleStore`.
- Verification of time-interval matching logic inside Kotlin `NotificationHandlerListenerService`.
- Zero-leakage verification of package filtering.

### 2.3 Integration and AVD Verification
1. Grant Notification Access via Android system settings.
2. Verify connection callback in `NotificationHandlerListenerService.onListenerConnected()`.
3. Trigger test notifications using ADB:
   ```bash
   adb shell cmd notification post -S bigtext -t "Test Alert" "test_tag" "Testing notification suppression"
   ```
4. Verify that:
   - Blocked apps have their notifications cancelled immediately.
   - Allowed apps remain in the notification drawer.
   - Unmanaged apps are untouched.
   - Suppression continues when the Flutter app is cleared from recent apps.

---

## 3. Running Automated Tests

Follow the [test protocol](test-protocol.md): run only tests for the affected
page or feature and directly impacted shared logic by default. Before every
full-suite run or rerun, explain why targeted checks are insufficient and
obtain the user's explicit permission. Routine installation or completion
does not authorize testing everything. Documentation-only edits do not
require app tests.

```bash
# Example: run only the affected schedule evaluator tests
flutter test test/domain/schedule_evaluator_test.dart

# Full suite: only after explaining the reason and receiving approval for this run
flutter test
```

Verification records below describe historical runs, including runs made under
the previous full-suite policy. They are not instructions or permission to
repeat those commands for every change. Automated CI remains unchanged.

## 4. Version 1.6.6 pre-push verification

Verified on 2026-12-09 against the combined sensitive-content, Digest read-state,
Settings social-link and release-note changes:

| Check | Result |
| --- | --- |
| `flutter test --reporter expanded` | 323 passed. |
| Analysis of all modified Dart files | No errors; one existing unused `textMain` warning in Activity and informational lints remain. The warning is outside changed lines. |
| `:app:testDebugUnitTest --rerun` | 40 JVM tests passed. |
| `:app:compileDebugKotlin :app:compileDebugAndroidTestKotlin` | Passed. |
| `:app:assembleDebugAndroidTest` and `NotiflowDatabaseTest` through AndroidJUnitRunner | 37 passed on the connected Android 17 phone, using a matching debug app and a separate test database. |
| `flutter build apk --release` | Passed; APK metadata confirms 1.6.6, build 16, with no `INTERNET` permission. Verified APK installed in place and launched successfully; the temporary companion test app was removed, not Notiflow. |

The device database suite covers v2/v5 schema upgrades, sensitive redaction and
ephemeral deduplication, read/update races and restart persistence, partial
read-state backup/restore, scoped Digest clearing without releasing held
notifications, Reset All, and numeric release-time/summary-range boundaries.
Review corrected nested test methods that prevented JUnit initialization and
integer-versus-text SQLite comparisons that made summary-range queries empty.

The debug test runner cannot be used against an optimized release APK: classes
used by the runner may have been removed or renamed. Use matching build variants
and signing certificates. Install only freshly verified APKs in place; never
uninstall Notiflow or reset a user's real data to run these tests.

These checks do not establish live notification capture, OEM snooze/release and
alarm delivery, actual scheduled-summary taps/dismissals, social-app intent
handling, or TalkBack behavior. Those remain manual device checks; synthetic
database tests are not a substitute.

## 5. NF-001 Quick Mute widget verification

Verified on 2026-12-09 after integrating the widget and Dashboard/native
global-override synchronization:

| Check | Result |
| --- | --- |
| `flutter test --reporter expanded` | 337 passed. |
| `flutter analyze --no-fatal-infos` on all eight changed Dart files | No errors or warnings; 14 informational lints remain. |
| `./android/gradlew -p android :app:testDebugUnitTest :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin` | 48 JVM tests passed; app and Android test Kotlin compiled. |
| `flutter build apk --release --android-skip-build-dependency-validation` | Passed; release metadata remains 1.6.6+16, non-debuggable, without `INTERNET`, and registers `QuickMuteWidgetProvider`. |
| `:app:assembleDebug :app:assembleDebugAndroidTest` | Matching signed debug and companion test APKs built. |
| AndroidJUnitRunner restricted to `QuickMuteWidgetTest` | 2 passed on the Android 17 phone. Tests cover RemoteViews active/setup/preset reapplication and light/dark layouts at 250/500 dp widths with 1x/2x text. |
| Release restoration | Verified current release installed with `adb install -r`, launched successfully, and its widget provider was visible to Android. Only the companion test app was removed; Notiflow was not uninstalled or reset. |

The release APK SHA-256 was
`01d8a91b09683a94dd2b339c24102c29a3a6654db18af088b9ccee5d41c63bfd`.
The renderer tests used isolated theme preferences and did not invoke widget
actions or modify saved rules/history.

Use explicit in-place APK installation and a class-restricted
`am instrument` invocation for these checks. Do not assume a Gradle
connected-test task's installation/cleanup behavior preserves a user's app;
never permit a test workflow to uninstall Notiflow.

Live launcher placement, two-widget/Dashboard interaction, actual held
notification release, missing-access recovery, reboot/Doze/OEM behavior and
TalkBack still need manual verification. The database instrumentation suite
was compiled but was not rerun for NF-001; this change adds no database schema.
The [widget guide](quick-mute-widget.md) lists the remaining scenarios.

### 5.1 Historical 3x2 widget visual refresh

The previous 3x2 design, exact subtitle, 15m/30m presets, paused-bell icons,
progress indicator, red End now and absence of the phone-sound preview were
verified on 2026-12-09. This was superseded by the compact 3x1 layout below.

| Check | Result |
| --- | --- |
| Full Flutter suite | 339 passed |
| Analysis of every changed/added Dart file | No errors or warnings; 14 informational lints |
| Native JVM suite and both Kotlin source sets | 50 passed; debug app and Android-test compilation succeeded |
| Matching debug app and existing byte-matched test companion | Final `QuickMuteWidgetTest`: 2 passed on Android 17 |
| Renderer layout coverage | 180 idle/active/setup combinations across light/dark, 180/200/250/320/500 dp widths, 110/180 dp heights and 1x/1.3x/2x text; no clipped labels/controls |
| Current release | 1.6.6+16 built, verified, installed in place and launched; installed APK SHA-256 matches the packaged APK |

Commands rerun for the final source:

```bash
flutter test --reporter expanded
flutter analyze --no-fatal-infos \
  lib/data/repositories/schedule_repository.dart \
  lib/platform/android_notification_platform.dart \
  lib/platform/quick_mute_platform.dart \
  lib/presentation/screens/main_navigation_shell.dart \
  lib/presentation/widgets/quick_mute_card.dart \
  test/data/schedule_repository_test.dart \
  test/platform/android_quick_mute_test.dart \
  test/presentation/quick_mute_widget_sync_test.dart
./android/gradlew -p android :app:testDebugUnitTest \
  :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin \
  :app:assembleDebug :app:assembleDebugAndroidTest
flutter build apk --release --android-skip-build-dependency-validation
```

Final renderer execution used AndroidJUnitRunner restricted to
`com.notificationhandler.notification_handler.QuickMuteWidgetTest`, with
`captureWidgetPreviews=true`. Its theme preferences were isolated; no action
PendingIntents were invoked and no real rules, mute state or history were
changed by the tests. The release was installed using an explicit in-place
update, launched successfully, and confirmed non-debuggable with the widget
provider present. Only the test companion and its four generated preview cache
files were removed. Notiflow was not uninstalled or reset.

Final release SHA-256:
`534ee0b7bdde01cced8ea55eeb03f39238161f945f2f921d6d11feb6caa1a15d`.
The APK has no `INTERNET`, audio-setting, Notification Policy Access or
exact-alarm permission. No phone-sound control or preview is present.

The manual launcher/Dashboard action, notification-release, reboot/Doze/OEM
and TalkBack limitations listed above still apply. Renderer coverage does not
establish concurrency or real notification delivery. At that time, existing
placements could retain their old dimensions; the relevant launcher resize was
to 3x2.

### 5.2 Historical resizable 3x1 widget refresh (2026-12-10)

Focused checks covered the previous countdown-in-button and spacing changes.
The compact in-widget title and resize behavior have since changed.
No full Flutter, native JVM or instrumentation suite was run.

| Check | Result |
| --- | --- |
| `QuickMutePayloadTest` | 9 passed |
| App and Android-test Kotlin compilation; debug app/test APK assembly | Passed |
| AndroidJUnitRunner restricted to `QuickMuteWidgetTest` | 4 passed on the Android 17 CPH2573 |
| Renderer layout coverage | 504 combinations across idle/active/setup, light/dark, 110/150/180/200/250/320/500 dp widths, 40/70/110/180 dp heights and 1x/1.3x/2x text |
| Release build, signing and phone update | Fresh 1.6.6+16 release built; signing certificate matched; installed in place and `MainActivity` resumed |
| Packaged widget resources | Provider manifest entry and countdown resources confirmed in the release APK |

The renderer asserts the 3x1 target, resizing in both directions, the compact
provider title at one-row height, 4 dp padding on all sides, 2 dp between
controls, 12 dp matching radii, timer visibility/color and the **End now**
accessibility action. It uses isolated
preferences and does not invoke widget actions or modify real schedule data.
The test companion was removed afterward. Notiflow was not uninstalled or
reset. Live launcher placement/actions, notification delivery, OEM background
behavior and TalkBack remain unverified.

Commands:

```bash
./android/gradlew -p android :app:testDebugUnitTest \
  --tests 'com.notificationhandler.notification_handler.QuickMutePayloadTest' \
  :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin \
  :app:assembleDebug :app:assembleDebugAndroidTest
adb -s 15177ee4 shell am instrument -w \
  -e class com.notificationhandler.notification_handler.QuickMuteWidgetTest \
  com.notificationhandler.notification_handler.test/androidx.test.runner.AndroidJUnitRunner
flutter build apk --release --android-skip-build-dependency-validation
```

Release APK SHA-256:
`3ea3ecf6419227f31120358cedc1a6f77f31416d18cafa6cf8fa4d1055aaedf9`.

### 5.3 Fixed compact 3x1 widget (2026-12-10)

| Check | Result |
| --- | --- |
| `QuickMutePayloadTest` | 9 passed |
| App and Android-test Kotlin compilation; debug APKs | Passed |
| `QuickMuteWidgetTest` on Android 17 | 4 passed; 504 idle/active/setup combinations across themes, widths, heights and text scales |
| Provider metadata | Debug renderer test verified the 3x1 target; installed release reported `resizeMode=0` (no resize) |
| Release build and in-place update | 1.6.6+16 built, signing verified, installed and launched on the CPH2573 |

Commands:

```bash
./android/gradlew -p android :app:testDebugUnitTest \
  --tests 'com.notificationhandler.notification_handler.QuickMutePayloadTest' \
  :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin \
  :app:assembleDebug :app:assembleDebugAndroidTest
adb -s 15177ee4 shell am instrument -w \
  -e class com.notificationhandler.notification_handler.QuickMuteWidgetTest \
  com.notificationhandler.notification_handler.test/androidx.test.runner.AndroidJUnitRunner
flutter build apk --release --android-skip-build-dependency-validation
```

Release APK SHA-256:
`ea5bd6303ac1bef06f031db4b3016b0dc3befcfbfaf04d6f5b060e42cbdea46e`.
No full suite was run. The test companion was removed; Notiflow and its data
were not removed. Launcher appearance, external label, interaction and
behavior of existing placements require manual verification.
