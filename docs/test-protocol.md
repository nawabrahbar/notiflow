# Test protocol

**Status:** Active repository standard. Complements [Testing](testing.md). Local verification is targeted by default; automated CI retains the checks configured in `.github/workflows/build-apk.yml`.

**Documentation protocol:** [documentation-protocol.md](documentation-protocol.md).

---

## 1. Status and scope

Automated tests exist to catch regressions in schedule evaluation, data persistence, responsive layouts, dialogs/sheets, and native Android storage before code reaches a pull request or device build. Leaving failing assertions on a working branch—or changing UI/behavior without updating affected tests—breaks CI builds and hides real regressions.

- **Intended audience:** Contributors and AI agents modifying Dart code, Kotlin native code, Gradle configuration, or UI behavior in Notiflow.
- **Goal:** Verify changed behavior with focused, repeatable checks without unnecessarily rerunning unrelated tests. Preserve regression coverage and report the scope actually verified.
- **Explicit non-goals:**
  - Replacing physical-device verification of Android `NotificationListenerService`, OEM battery-killer behavior, TalkBack accessibility, or Play Store Core/Store IPC (none of those run inside Flutter unit/widget tests).
  - Claiming that automated widget or unit tests establish every possible real-device state, OEM customization, or screen dimension.

---

## 2. Non-negotiable pre-handoff and PR rules

1. **Targeted tests by default; full suites require permission:** Run only tests for the affected page or feature and directly impacted shared logic. Use specific files, test names or native class selectors rather than an unfiltered runner. Before every full-suite run or rerun, identify the suite, explain the concrete regression risk and why targeted checks are insufficient, ask for the user's permission, and wait for explicit approval. This applies to Flutter, native JVM and instrumentation suites. Implementation, build, installation, commit or PR approval is not full-suite test approval. If permission is declined, continue with targeted checks and report the unverified scope. All tests that are run must pass; do not ignore or skip failures.
2. **Update tests in the same pass as code changes:** Whenever a PR changes UI labels, icons, badges, card layout, navigation routes, dialog copy, persistence keys, or business rules, update or expand the affected tests in the same change set.
3. **Clean removal vs. regression guards:** When a UI element is intentionally removed (such as badges or legacy copy), remove assertions that expected it. Use `findsNothing` intentionally only when guarding against a documented regression (for example ensuring sensitive or deprecated controls stay absent). Never keep broken assertions or relax assertions just to make a test pass.
4. **Analyze edited Dart files:** Run `flutter analyze` on all added or modified Dart files and verify `0` errors and `0` warnings in changed/added lines.
5. **Scope Android checks to the change:** Select affected native test classes with `:app:testDebugUnitTest --tests 'fully.qualified.TestClass'` and relevant device tests with an instrumentation class/method selector. Compile affected Kotlin source sets, including Android-test Kotlin when its tests or dependencies change. Running an unfiltered native or instrumentation suite requires the same prior permission as a full Flutter run. Existing device-installation and user-data safeguards still apply.
6. **Verify release APK packaging when warranted:** Release version bumps or changes to Gradle, Android plugins, ProGuard/R8 rules, manifest entries, or dependencies must verify `flutter build apk --release --android-skip-build-dependency-validation` before merging.
7. **Report honestly and avoid unnecessary repeats:** Report the commands, scope and observed results actually executed. Rerun affected checks after edits to the code or dependencies they exercise; do not repeat unrelated checks after a documentation-only or unrelated-area edit. Earlier results remain applicable only when their tested code and dependencies are unchanged, and must not be presented as newly rerun. Distinguish mocked/filtered runs from full-suite or real-device runs. A targeted pass is not a full-suite pass.

Full-suite permission must be obtained before starting the command, not after
it begins. A concrete reason might be an observed cross-page regression that
targeted checks cannot isolate; routine completion, installation or a minor
UI edit is not itself a reason to run everything. Automated CI can retain its
configured full-suite checks, but those checks do not authorize an agent to
launch a local or manual full-suite run.

Documentation-only edits need no app tests, build or reinstall unless an
affected documentation test exists. Update the relevant documentation and
leave unrelated app verification results intact.

### GitHub Actions and manual releases

The **Build & Release Android APK** workflow runs on pull requests to `main`,
pushes to `main`, and manual dispatch. Pull requests and pushes, including
merges to `main`, run Flutter tests and an Android debug build to check that
the app builds. The debug APK is temporary on the runner and is not uploaded.
The workflow uses Node.js 24-compatible checkout and Java setup actions,
and configures Temurin JDK 17 with Gradle caching.
These automatic runs do not build release APKs or app bundles, upload release
artifacts, or publish a GitHub Release. The job retains its existing **Build
Notiflow Release APK** check name for compatibility with existing required
checks; the name does not mean automatic runs build a release APK.

To publish a release, once the workflow change is on the default branch, open
GitHub **Actions → Build & Release Android APK → Run workflow**, select `main`
for the merged code, and run it. The manually selected ref supplies the source
and version. A manual run executes the tests, builds the release APK and app
bundle, and uploads them as workflow artifacts retained for three days. After
the preceding steps succeed, it publishes them to a GitHub Release with a tag
using the `pubspec.yaml` version and workflow run number. Each manual run
creates a separate release.

The workflow uses the configured release-signing secrets when available and
otherwise falls back to debug signing; verify the signing configuration before
distributing a build. A local change to the workflow is not active on GitHub
until the relevant branch is pushed and the workflow change reaches the
default branch.

---

## 3. Current test suite inventory

Verified against the repository's existing test files:

### Flutter tests (`test/`)

| File | Layer / Focus |
| --- | --- |
| `test/domain/schedule_evaluator_test.dart` | Pure Dart schedule evaluation, overnight boundaries, recurrence days, overrides |
| `test/domain/activity_grouping_test.dart` | Activity grouping and time-range summaries |
| `test/domain/activity_filters_test.dart` | Activity date, app/profile and unread matching |
| `test/domain/app_category_test.dart` | App category classification and sorting |
| `test/domain/backup_rule_planner_test.dart` | Selective backup rule planning and merge helpers |
| `test/domain/insights_test.dart` | Weekly Insights calculations, 7-day windows, coverage checks |
| `test/data/backup_codec_test.dart` | `.notiflow` serialization, BOM handling, decompression size guards |
| `test/data/backup_inspection_test.dart` | Pre-restore backup inspection, conflict detection and ignored retired settings |
| `test/data/schedule_repository_test.dart` | Repository CRUD, rule templates, legacy-field migration, preferences, `resetAllData()` |
| `test/data/app_update_controller_test.dart` | Play Core in-app update deduplication, throttling, retries, errors |
| `test/data/app_rating_controller_test.dart` | Rate Notiflow eligibility, cooldown, prompt cap, `Reset All` wipe, themed dialog |
| `test/platform/android_backup_snapshot_test.dart` | Platform channel serialization and error propagation for backup snapshots |
| `test/platform/android_quick_mute_test.dart` | Atomic native Quick Mute commands, state decoding, commit/reconciliation/access error propagation |
| `test/platform/android_activity_deletion_test.dart` | Versioned Activity deletion bridge payload and failures |
| `test/presentation/quick_mute_widget_sync_test.dart` | Dashboard Quick Mute setup/failure/retry, expiry without a repository notification and responsive rendering |
| `test/presentation/app_dialog_test.dart` | Shared themed dialogs (`AppConfirmationDialog`) layout, actions, themes |
| `test/presentation/global_vip_sheet_test.dart` | VIP People navigation, initials and search, row actions, errors, responsive layout and shared Add/Edit VIP sheet |
| `test/presentation/activity_filter_sheet_test.dart` | Filter-sheet selection, drafts, accessibility and layout |
| `test/presentation/activity_filters_integration_test.dart` | Activity filtering, Digest review and version-safe scoped deletion |
| `test/presentation/appearance_settings_test.dart` | Appearance selection, native synchronization, failure and reset |
| `test/presentation/new_screens_test.dart` | End-to-end widget suite across Onboarding, Dashboard, Apps, Add Apps, App Details, Schedule Editor, Apply Rules, Activity/Digest, Clear Log, Insights, Dormant Vault, Updates, What's New, Rate Notiflow, Settings Hub/Split View, and Reset All |
| `test/orientation_test.dart` | Portrait/landscape orientation and viewport adaptability |
| `test/widget_test.dart` | Smoke widget test |

### Native Android tests (`android/`)

| File | Layer / Focus |
| --- | --- |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/DigestPlannerTest.kt` | JVM unit tests for snooze release math, re-snooze reconciliation, alarm timing, digest wording |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/NativeScheduleEvaluatorTest.kt` | JVM unit tests for Kotlin rule evaluation and precedence |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/QuickMutePayloadTest.kt` | Global-override authority, stale-sync/reset protection, legacy-field cleanup, extension boundaries and existing exceptions |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/WidgetScheduleTest.kt` | Muted managed profiles, exceptions, overlaps, weekly boundaries, clock changes and scheduled widget refreshes |
| `android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/MediumOverviewWidgetTest.kt` | 4×2 Quick Overview metrics, reapplication, tap targets and embedded Quick Mute controls |
| `android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/LargeOverviewWidgetTest.kt` | 4×4 Live Dashboard app rows, metrics, timing states and Quick Mute controls |
| `android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/QuickMuteWidgetTest.kt` | Real RemoteViews inflation/reapplication, fixed 3x1 provider metadata, compact card and controls at multiple launcher sizes, live countdown in red End now, padding/radii, themes and enlarged-text layouts without changing user schedules |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/SilencedWindowTest.kt` | JVM unit tests for silenced window detection (`findSilencedWindow`) |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/SensitiveContentTest.kt` | Local sensitive-content detection examples and ordinary-content controls |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/SensitiveRepeatCacheTest.kt` | Keyed in-memory repeat fingerprints, expiration, capacity and clearing |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/BackgroundStatusFilterTest.kt` | Exact status phrases, app and progress gates, and false-positive guards |
| `android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/BackgroundStatusFilterAndroidTest.kt` | Android notification progress and conversation metadata classification |
| `android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/NotiflowDatabaseTest.kt` | SQLite schema, migrations, event recording, scoped Clear Log/Digest deletion, Insights buckets, Reset All |
| `android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/EncryptedDatabaseTest.kt` | Isolated plaintext-to-encrypted migration, encrypted reopen, corrupt data and missing-key recovery |

---

## 4. Required test coverage by change type

When modifying an area below, add or update tests covering these paths:

- **UI screens and responsive layouts:**
  - Both light (`ThemeMode.light`) and dark (`ThemeMode.dark`) themes, verifying zero hardcoded `Color(0x...)` regressions where theme tokens apply.
  - Phone (`390×844` or `360×800`), portrait tablet (`800×1200`, `< 900 dp`), and wide tablet (`1024×1100`, `>= 900 dp` where applicable).
  - Enlarged text scales (`1.3x`–`2.0x`) asserting zero `RenderFlex` / framework exceptions (`expect(tester.takeException(), isNull)`).
  - User-facing app lists, dialogs, and summaries display app names rather than raw package identifiers.
- **Dialogs and bottom sheets:**
  - Confirm, Cancel, system Back, and barrier dismissal outcomes—confirming cancellation never mutates data.
  - Async failure and retry flows (errors surface via toast/UI without reporting false success).
  - Compliance with [dialog-design-protocol.md](dialog-design-protocol.md) and [bottom-sheet-protocol.md](bottom-sheet-protocol.md).
- **Stored data, settings, and persistence:**
  - Default values, round-trip persistence across reloads/restarts, and malformed/unavailable error handling.
  - Mandatory verification in **Reset All** (`ScheduleRepository.resetAllData()`, native `NotiflowDatabase.resetAllData()`, and `SettingsScreen` Reset All cancellation/failure/retry/success) per [reset-all-protocol.md](reset-all-protocol.md).
- **Version bumps and What's New:**
  - `getAppVersion` metadata display, loading/unavailable/malformed states, current-version release notes, show-once `SharedPreferences` persistence (`pref_whats_new_seen_version`), and unknown future-version fallback behavior.
- **Native Android, SQLite, and `MethodChannel` bridges:**
  - Kotlin unit tests for pure planners/evaluators and `NotiflowDatabaseTest` instrumentation checks for schema/query/transaction changes.
  - Flutter-side tests covering both valid payloads and `PlatformException` / missing-plugin error paths (no silent fake zeroes or broken UI states).

---

## 5. Widget test hygiene and repository pitfalls

1. **`GoogleFonts` flush ordering:** Always ensure `await tester.pump()` runs before awaiting `GoogleFonts.pendingFonts()` inside `flushFontsAndSettle(tester)`. When a test taps a button that mounts new widgets with previously unloaded font weights (for example switching `QuickMuteAllCard` to its active state), calling `GoogleFonts.pendingFonts()` *before* building the new frame skips those new font requests, causing `RelayoutWhenSystemFontsChangeMixin._scheduleSystemFontsUpdate` to leave a stray frame callback at teardown.
2. **Live timers and countdown animations:** Screens or widgets with continuous countdown animations (such as live `AppToast` countdown bars) will time out under `pumpAndSettle()`. Step the clock deterministically with `pumpFor(tester, duration)` instead.
3. **Teardown isolation (`addTearDown`):** Every test that sets `tester.view.physicalSize`, `tester.view.devicePixelRatio`, `themeModeNotifier.value`, or `TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(...)` must register cleanup in `addTearDown(...)` so subsequent tests never inherit stale viewport sizes, dark mode, or mock handlers.
4. **Isolated (`--name`) vs. full-suite independence:** Design tests to pass both standalone with `--name "..."` and in a suite. Never rely on fonts, singletons (such as `InstalledAppsCache`), or preferences warmed by an earlier test. This isolation requirement does not authorize an unapproved local full-suite run.
5. **Stable selectors and multi-pane uniqueness:** Prefer explicit `ValueKey(...)` finders on interactive rows/buttons. On wide-tablet master–detail layouts (such as `SettingsScreen` at `>= 900 dp`), verify that status pills, version strings, and action keys are not duplicated across both panes simultaneously.
6. **Android JUnit discovery:** Keep every `@Test` method at class scope, not nested inside another test. Kotlin compilation can succeed for a nested annotated function while AndroidJUnitRunner rejects the entire test class. Execute instrumentation to verify discovery and SQLite behavior; compiling Android test sources alone does not run them.
7. **Activity empty states:** Widget tests expecting an empty Activity or Digest must mock both native reads as successful empty lists. A missing bridge is a read error, not an empty database; test failure and retry separately.
8. **Scrollable controls:** Bring the actual switch or button into view before tapping, not just its enclosing row. Check that the control is hit-testable when layouts can put it outside the viewport.

---

## 6. Scoped verification commands

Choose only the commands relevant to the changed page, feature and direct
dependencies. These are selection examples, not a checklist to run in full:

```bash
# Analyze edited Dart files
flutter analyze lib/presentation/widgets/quick_mute_card.dart \
  test/presentation/quick_mute_widget_sync_test.dart

# Run an affected feature's focused test file
flutter test --reporter expanded test/presentation/quick_mute_widget_sync_test.dart

# Select only the affected tests from a multi-screen file
flutter test --reporter expanded test/presentation/new_screens_test.dart \
  --name "QuickMuteAllCard"

# Select an affected native class and compile relevant Kotlin source sets
./android/gradlew -p android :app:testDebugUnitTest \
  --tests 'com.notificationhandler.notification_handler.QuickMutePayloadTest' \
  :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin

# Overview schedule logic and the two larger widget layouts
./android/gradlew -p android :app:testDebugUnitTest \
  --tests 'com.notificationhandler.notification_handler.WidgetScheduleTest'
# After verifying and installing matching debug and instrumentation APKs
adb shell am instrument -w \
  -e class com.notificationhandler.notification_handler.MediumOverviewWidgetTest,com.notificationhandler.notification_handler.LargeOverviewWidgetTest \
  com.notificationhandler.notification_handler.test/androidx.test.runner.AndroidJUnitRunner

# Verify release packaging when required by the change or installation
flutter build apk --release --android-skip-build-dependency-validation
```

The following unfiltered commands are examples of full-suite runs. Do not
execute them without the user's explicit approval for that run and its reason:

```bash
flutter test --reporter expanded
./android/gradlew -p android :app:testDebugUnitTest
```

In automated CI, the configured Flutter test suite must pass before packaging
continues. This does not impose a local full-suite gate before every handoff,
commit or installation.

---

## 7. Reporting and physical-device verification

Before concluding a task or handing back a commit message:

- Report the exact commands, selected scope and observed pass/fail counts. State whether a full suite was approved and run or only affected tests were verified; do not imply unrun coverage. Identify any reused results rather than rerunning unaffected checks merely because another file changed.
- Explicitly call out what automated tests did **not** cover and still requires physical-device verification:
  - Live `NotificationListenerService` snoozing, cancellation, and `adb shell cmd notification post` flows ([testing.md](testing.md)).
  - Play Store Core in-app update prompts (`AppUpdateManager`) and store-launch intents (`openPlayStore`).
  - OEM background execution/battery restrictions, Doze alarm delivery, TalkBack focus order, and live multi-window/rotation across breakpoints.

---

## 8. Maintenance

Keep Section 3 (test inventory), Section 5 (widget/native hygiene pitfalls), and Section 6 (scoped verification commands) aligned whenever test files are added, renamed, or split, or when `.github/workflows/build-apk.yml` adds or changes build/test gates. Preserve the distinction between targeted local checks, permission-gated local full suites and automated CI.
