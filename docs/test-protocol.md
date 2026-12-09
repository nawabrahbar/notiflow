# Test protocol

**Status:** Active repository standard. Complements [Testing](testing.md) and mirrors the CI checks enforced by `.github/workflows/build-apk.yml`.

**Documentation protocol:** [documentation-protocol.md](documentation-protocol.md).

---

## 1. Status and scope

Automated tests exist to catch regressions in schedule evaluation, data persistence, responsive layouts, dialogs/sheets, and native Android storage before code reaches a pull request or device build. Leaving failing assertions on a working branch—or changing UI/behavior without updating affected tests—breaks CI builds and hides real regressions.

- **Intended audience:** Contributors and AI agents modifying Dart code, Kotlin native code, Gradle configuration, or UI behavior in Notiflow.
- **Goal:** Establish a strict, repeatable test maintenance and verification gate so every commit and PR keeps the full suite green and covers changed behavior honestly.
- **Explicit non-goals:**
  - Replacing physical-device verification of Android `NotificationListenerService`, OEM battery-killer behavior, TalkBack accessibility, or Play Store Core/Store IPC (none of those run inside Flutter unit/widget tests).
  - Claiming that automated widget or unit tests establish every possible real-device state, OEM customization, or screen dimension.

---

## 2. Non-negotiable pre-handoff and PR rules

1. **Zero-failure gate on the full suite:** `flutter test --reporter expanded` must exit `0` with all tests passing before marking work complete or proposing a commit. Never ignore, skip, or dismiss failing tests on your branch as "pre-existing."
2. **Update tests in the same pass as code changes:** Whenever a PR changes UI labels, icons, badges, card layout, navigation routes, dialog copy, persistence keys, or business rules, update or expand the affected tests in the same change set.
3. **Clean removal vs. regression guards:** When a UI element is intentionally removed (such as badges or legacy copy), remove assertions that expected it. Use `findsNothing` intentionally only when guarding against a documented regression (for example ensuring sensitive or deprecated controls stay absent). Never keep broken assertions or relax assertions just to make a test pass.
4. **Analyze edited Dart files:** Run `flutter analyze` on all added or modified Dart files and verify `0` errors and `0` warnings in changed/added lines.
5. **Compile and test Android changes:** Any change under `android/` (Kotlin services, SQLite queries/migrations, bridge methods, manifest, or Gradle dependencies) requires running native unit tests (`:app:testDebugUnitTest`) and compiling both debug Kotlin and Android test Kotlin sources (`:app:compileDebugKotlin :app:compileDebugAndroidTestKotlin`).
6. **Verify release APK packaging when warranted:** Release version bumps or changes to Gradle, Android plugins, ProGuard/R8 rules, manifest entries, or dependencies must verify `flutter build apk --release --android-skip-build-dependency-validation` before merging.
7. **Report honestly:** Only cite commands, test counts, and pass/fail results actually executed *after* the final edit, and explicitly distinguish mocked/filtered runs from full-suite or real-device runs.

---

## 3. Current test suite inventory

Verified against the repository's existing test files:

### Flutter tests (`test/`)

| File | Layer / Focus |
| --- | --- |
| `test/domain/schedule_evaluator_test.dart` | Pure Dart schedule evaluation, overnight boundaries, recurrence days, overrides |
| `test/domain/activity_grouping_test.dart` | Activity grouping and time-range summaries |
| `test/domain/app_category_test.dart` | App category classification and sorting |
| `test/domain/backup_rule_planner_test.dart` | Selective backup rule planning and merge helpers |
| `test/domain/insights_test.dart` | Weekly Insights calculations, 7-day windows, coverage checks |
| `test/data/backup_codec_test.dart` | `.notiflow` serialization, BOM handling, decompression size guards |
| `test/data/backup_inspection_test.dart` | Pre-restore backup inspection and conflict detection |
| `test/data/schedule_repository_test.dart` | Repository CRUD, rule templates, preferences, `resetAllData()` |
| `test/data/app_update_controller_test.dart` | Play Core in-app update deduplication, throttling, retries, errors |
| `test/data/app_rating_controller_test.dart` | Rate Notiflow eligibility, cooldown, prompt cap, `Reset All` wipe, themed dialog |
| `test/platform/android_backup_snapshot_test.dart` | Platform channel serialization and error propagation for backup snapshots |
| `test/presentation/app_dialog_test.dart` | Shared themed dialogs (`AppConfirmationDialog`) layout, actions, themes |
| `test/presentation/new_screens_test.dart` | End-to-end widget suite across Onboarding, Dashboard, Apps, Add Apps, App Details, Schedule Editor, Apply Rules, Activity/Digest, Clear Log, Insights, Dormant Vault, Updates, What's New, Rate Notiflow, Settings Hub/Split View, and Reset All |
| `test/orientation_test.dart` | Portrait/landscape orientation and viewport adaptability |
| `test/widget_test.dart` | Smoke widget test |

### Native Android tests (`android/`)

| File | Layer / Focus |
| --- | --- |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/DigestPlannerTest.kt` | JVM unit tests for snooze release math, re-snooze reconciliation, alarm timing, digest wording |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/NativeScheduleEvaluatorTest.kt` | JVM unit tests for Kotlin rule evaluation and precedence |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/SilencedWindowTest.kt` | JVM unit tests for silenced window detection (`findSilencedWindow`) |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/SensitiveContentTest.kt` | Local sensitive-content detection examples and ordinary-content controls |
| `android/app/src/test/kotlin/com/notificationhandler/notification_handler/SensitiveRepeatCacheTest.kt` | Keyed in-memory repeat fingerprints, expiration, capacity and clearing |
| `android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/NotiflowDatabaseTest.kt` | SQLite schema, migrations, event recording, scoped Clear Log/Digest deletion, Insights buckets, Reset All |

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
4. **Isolated (`--name`) vs. full-suite independence:** Tests must pass both when run standalone with `--name "..."` and as part of the full suite. Never rely on fonts, singletons (such as `InstalledAppsCache`), or preferences warmed by an earlier test.
5. **Stable selectors and multi-pane uniqueness:** Prefer explicit `ValueKey(...)` finders on interactive rows/buttons. On wide-tablet master–detail layouts (such as `SettingsScreen` at `>= 900 dp`), verify that status pills, version strings, and action keys are not duplicated across both panes simultaneously.
6. **Android JUnit discovery:** Keep every `@Test` method at class scope, not nested inside another test. Kotlin compilation can succeed for a nested annotated function while AndroidJUnitRunner rejects the entire test class. Execute instrumentation to verify discovery and SQLite behavior; compiling Android test sources alone does not run them.

---

## 6. Required verification commands (CI parity)

Run the relevant subset during development, and run the full gates before completion:

```bash
# 1. Static analysis on modified Dart files (or whole project)
flutter analyze lib/ test/

# 2. Targeted tests while iterating (example)
flutter test --reporter expanded test/presentation/new_screens_test.dart --name "Settings|DashboardScreen"

# 3. Full Flutter test suite — mandatory pre-handoff gate (mirrors .github/workflows/build-apk.yml)
flutter test --reporter expanded

# 4. Android native unit tests & Kotlin compilation (required when android/ changes)
./android/gradlew -p android :app:testDebugUnitTest :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin

# 5. Release APK packaging check (required for version bumps, manifest, plugins, or Gradle changes)
flutter build apk --release --android-skip-build-dependency-validation
```

*Note for local sandboxed environments:* If `flutter` cannot write to its SDK `cache/engine.stamp` / `engine.realm` inside a restricted sandbox, retry with explicit permission outside the sandbox. In CI (`.github/workflows/build-apk.yml`), step #3 must pass cleanly with exit code `0` before any APK/AAB artifact is built.

---

## 7. Reporting and physical-device verification

Before concluding a task or handing back a commit message:

- Report the exact commands executed *after* the final edit and their observed pass/fail counts (e.g., `304/304 passed`, `:app:testDebugUnitTest` passed, `assembleRelease` succeeded).
- Explicitly call out what automated tests did **not** cover and still requires physical-device verification:
  - Live `NotificationListenerService` snoozing, cancellation, and `adb shell cmd notification post` flows ([testing.md](testing.md)).
  - Play Store Core in-app update prompts (`AppUpdateManager`) and store-launch intents (`openPlayStore`).
  - OEM background execution/battery restrictions, Doze alarm delivery, TalkBack focus order, and live multi-window/rotation across breakpoints.

---

## 8. Maintenance

Keep Section 3 (test inventory), Section 5 (widget/native hygiene pitfalls), and Section 6 (CI parity commands) aligned whenever test files are added, renamed, or split, or when `.github/workflows/build-apk.yml` adds or changes build/test gates.
