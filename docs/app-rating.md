# App Rating Prompt

**Status:** Implemented (automated unit and widget coverage; real-device Google Play Store intent verification pending).

## 1. Status and purpose

Notiflow invites engaged users to rate the app on Google Play without adding network permissions, third-party review SDKs, or telemetry.

- **Scope:** Android installations with the Google Play Store app (`com.android.vending`) available.
- **Approach (Option A):** An app-owned, neutral Material 3 confirmation dialog (`showRateAppDialog`) paired with the native `openPlayStore` Android intent (`market://details?id=<package>`), coordinated by `AppRatingController`.
- **Explicit non-goals:**
  - No sentiment or review gating (never asks users whether they like the app before offering Google Play, in compliance with Google Play policies).
  - No Google Play In-App Review library, embedded webview, `INTERNET` permission, or analytics/telemetry tracking.
  - No mandatory or blocking prompt, and no silent opt-out when Google Play cannot be launched.

## 2. Decisions

- **Option A over Play In-App Review SDK:** Using Notiflow's own themed dialog plus an explicit `market://details?id=...` intent to `com.android.vending` avoids adding Play Review client dependencies, preserves offline-first behavior, and gives deterministic control over timing, neutral copy, and Reset All behavior.
- **Engagement and tenure gating:** Automatic prompts require at least **7 days** since the user's first active session in `MainNavigationShell`, Notification Access granted, and at least one managed app or schedule. New or unconfigured users are never prompted.
- **Conservative frequency limits:** Automatic prompts have a **90-day** cooldown and a lifetime cap of **3** automatic prompts, so users who dismiss with **Not now** or dismiss the dialog are not asked repeatedly.
- **Opt-out only on explicit choice or successful store launch:** `pref_rate_opted_out` is set to `true` only when the user taps **Don't ask again** or after `openPlayStore` completes without throwing. If opening Google Play fails (`PLAY_STORE_UNAVAILABLE`), future attempts remain possible.
- **Unverified / uncertain areas:** Launching the Play Store intent hands control to the Google Play Store app; Notiflow cannot observe whether a user actually submits a rating on Play Store, so a successful store launch stops future automatic prompts while leaving the manual Settings row available.

## 3. Entry points and layout

### Automatic prompt (`MainNavigationShell`)
- Defined in `lib/presentation/screens/main_navigation_shell.dart`.
- `MainNavigationShell` accepts an optional `AppRatingController? ratingController` (defaulting to `AppRatingController()`), and passes `_rating` down to `SettingsScreen`.
- In `_startupChecks()`, rating checks run **last**, strictly after:
  1. `_onOpenDigest()` (pending Catch-Up Digest notification navigation)
  2. `AndroidNotificationPlatform.requestNotificationPermissionOnStartup()`
  3. `_maybeShowWhatsNew()` (What's New sheet)
  4. `_checkUpdates()` (Play in-app update check / immediate resume)
  5. `await _rating.recordActiveSession()` and `await _maybeShowRatePrompt()`
- `_maybeShowRatePrompt()` guards presentation so the dialog only opens on the **Dashboard** tab while the shell route is current, the app is in the foreground (`null` or `AppLifecycleState.resumed`), startup is ready, What's New is not open, no update notice is showing (`!_updates.showNotice`), and `_showingRateDialog` is `false`.
- After checking Notification Access and engagement asynchronously, the shell re-checks `mounted`, Dashboard tab selection, route currency, and resumed lifecycle before marking the prompt shown and opening `showRateAppDialog(context)`.

### Manual entry (`SettingsScreen`)
- Defined in `lib/presentation/screens/settings_screen.dart`.
- `_buildRateAppEntry(_SettingsPalette p, BuildContext ctx)` renders inside **Settings → About & Updates** (`SettingsCategory.about`: pushed sub-page on `< 900 dp` phone/portrait tablet, and right detail pane on `>= 900 dp` wide tablet), directly below `_buildWhatsNewEntry(p, ctx)`.
- Uses key `ValueKey('settings-rate-app')` and matches `_buildWhatsNewEntry` using `_SettingsPalette` theme tokens (`p.card`, `p.secContainer`, `p.onSecContainer`, `p.textMain`, `p.textMuted`; zero hardcoded hex colors):
  - Leading icon: `Icons.star_outline_rounded` (circular container on tablet, rounded square on phone)
  - Title: **Rate Notiflow**
  - Subtitle: **Share a rating on Google Play**
  - Trailing icon: `Icons.chevron_right_rounded`
- Always available regardless of tenure, cooldown, prompt count, or opt-out state.

### Dialog presentation (`showRateAppDialog`)
- Defined in `lib/presentation/widgets/rate_app_dialog.dart`.
- Follows [`docs/dialog-design-protocol.md`](dialog-design-protocol.md) and uses shared styling helpers from `lib/presentation/widgets/app_dialog.dart` (`appDialogSurface`, `appDialogShape`, `appDialogSecondaryStyle`, `appDialogPrimaryStyle`) and `Theme.of(context)` color tokens (zero hardcoded `Color(0x...)` values).
- Uses `AlertDialog(scrollable: true, ...)` with wrapped action buttons so narrow 360dp phone widths and enlarged text scales (`1.4x`) do not overflow.

## 4. Controls, copy, and flow

### Dialog copy and choices
- **Title:** `Rate Notiflow` with `Icons.star_outline_rounded` (`theme.colorScheme.primary`).
- **Body:** `If Notiflow helps keep your notifications calm, a quick rating on Google Play helps others discover it.`
- **Actions (`RateAppChoice`):**
  1. **Don't ask again** (`TextButton`, `ValueKey('rate-app-never')`) → returns `RateAppChoice.never`.
     - Caller calls `await _rating.markRatedOrOptedOut()`, setting `pref_rate_opted_out = true` and recording `pref_rate_last_prompt_ms`.
  2. **Not now** (`OutlinedButton`, `ValueKey('rate-app-later')`) → returns `RateAppChoice.later`.
     - Closes the dialog without opening Play Store and without setting opt-out. The 90-day cooldown is active because `markPromptShown()` ran before presenting the dialog.
  3. **Rate on Google Play** (`FilledButton`, `ValueKey('rate-app-confirm')`) → returns `RateAppChoice.rate`.
     - Caller calls `await _rating.openStoreForRating()`, which invokes `openPlayStore` and sets `pref_rate_opted_out = true` only if the store launch succeeds.
  4. **Barrier tap / system Back** → returns `null`.
     - Treated like **Not now** (no Play Store launch, no opt-out; 90-day cooldown and incremented prompt count remain recorded).

### Failure handling
- Native Android (`AndroidNotificationBridge.kt`, `"openPlayStore"`) launches:
  `Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=${context.packageName}"))`
  with `setPackage("com.android.vending")` and `Intent.FLAG_ACTIVITY_NEW_TASK`.
- If Google Play is missing, disabled, or cannot be opened (`ActivityNotFoundException` or `SecurityException`), native returns `PLAY_STORE_UNAVAILABLE`.
- `AppRatingController.openStoreForRating()` does **not** call `markRatedOrOptedOut()` when `_openPlayStore()` throws, preventing a false opt-out.
- Both `MainNavigationShell` and `SettingsScreen` catch `Exception` and display a warning toast via `AppToast.show(context, message: 'Could not open Google Play.', type: AppToastType.warning)`.

## 5. Data, eligibility rules, and invariants

`AppRatingController` persists state in `SharedPreferences` under four keys:

| Key | Type | Meaning |
| --- | --- | --- |
| `pref_rate_first_active_ms` | `int` | Epoch ms when `recordActiveSession()` first ran. Written once; never overwritten during normal sessions. |
| `pref_rate_last_prompt_ms` | `int` | Epoch ms when an automatic prompt was shown (`markPromptShown`) or when `markRatedOrOptedOut()` ran. |
| `pref_rate_prompt_count` | `int` | Number of automatic prompts presented (`markPromptShown`). |
| `pref_rate_opted_out` | `bool` | `true` after tapping **Don't ask again** or after `openStoreForRating()` succeeds. |

### Eligibility rules (`AppRatingController.shouldPrompt`)
Automatic prompting is eligible **only when all** of the following are true:
1. `hasNotificationAccess == true`
2. `hasActiveEngagement == true` (`widget.repository.schedules.isNotEmpty || widget.repository.managedApps.isNotEmpty`)
3. `pref_rate_opted_out != true`
4. `pref_rate_prompt_count < 3` (`AppRatingController.maxAutomaticPrompts = 3`)
5. `pref_rate_first_active_ms != null` and `now - firstActive >= 7 days` (`AppRatingController.minTenure = Duration(days: 7)`)
6. `pref_rate_last_prompt_ms == null` or `now - lastPrompt >= 90 days` (`AppRatingController.cooldown = Duration(days: 90)`)

### Reset All & Privacy integration
- **Reset All ([`docs/reset-all-protocol.md`](reset-all-protocol.md)):** `ScheduleRepository.resetAllData()` clears all `SharedPreferences` keys except `pref_onboarding_completed`, `pref_whats_new_seen_version`, and `rule_templates` (`'[]'`). All four `pref_rate_*` keys are cleared on Reset All, so rating prompt eligibility (including the 7-day tenure) is re-earned after a reset.
- **Privacy ([`docs/privacy.md`](privacy.md)):** Launching **Rate Notiflow** uses only an Android `ACTION_VIEW` intent to Google Play (`com.android.vending`). It adds zero `INTERNET` or other permissions to `AndroidManifest.xml`, includes no rating or analytics SDKs, and collects zero telemetry. Once the user transitions into Google Play, that external app operates under Google Play's own permissions and connectivity.

## 6. Implementation context

- `lib/data/services/app_rating_controller.dart`: `AppRatingController`, `prefRateFirstActiveMs`, `prefRateLastPromptMs`, `prefRatePromptCount`, `prefRateOptedOut`, `minTenure`, `cooldown`, `maxAutomaticPrompts`.
- `lib/presentation/widgets/rate_app_dialog.dart`: `RateAppChoice` and `showRateAppDialog`.
- `lib/presentation/widgets/app_dialog.dart`: shared dialog surface, shape, and button styles.
- `lib/presentation/screens/main_navigation_shell.dart`: `_startupChecks()`, `_maybeShowRatePrompt()`, `_showingRateDialog`, `ratingController` wiring.
- `lib/presentation/screens/settings_screen.dart`: `_buildRateAppEntry`, `ValueKey('settings-rate-app')`.
- `lib/data/repositories/schedule_repository.dart`: `resetAllData()` clearing `pref_rate_*` keys.
- `lib/platform/android_notification_platform.dart` & `android/app/src/main/kotlin/com/notificationhandler/notification_handler/AndroidNotificationBridge.kt`: `openPlayStore` MethodChannel handler and `PLAY_STORE_UNAVAILABLE` error handling.

## 7. Verification

### Automated tests (unit and widget)
- `test/data/app_rating_controller_test.dart`:
  - `recordActiveSession()` stores `pref_rate_first_active_ms` once and does not overwrite it.
  - `shouldPrompt()` enforces Notification Access, active engagement, 7-day tenure boundary, 90-day cooldown boundary, max 3 prompts cap, and opt-out flag.
  - `markPromptShown()`, `markRatedOrOptedOut()`, and `openStoreForRating()` (sets opt-out on success; rethrows without setting opt-out on failure).
  - `ScheduleRepository.resetAllData()` removes all four `pref_rate_*` keys.
  - `showRateAppDialog` renders cleanly on 360px phone in light and dark themes at `1.4x` text scale with no overflow, and returns `RateAppChoice.rate`, `RateAppChoice.later`, `RateAppChoice.never`, and `null` on barrier dismissal.
- `test/presentation/new_screens_test.dart`:
  - Eligible user sees **Rate Notiflow** on Dashboard after startup checks; **Not now** does not call `openPlayStore`; **Rate on Google Play** calls `openPlayStore`; **Don't ask again** persists opt-out.
  - Ineligible users (`< 7` days tenure, no schedules/managed apps, or active What's New) are not prompted.
  - Settings displays **Rate Notiflow** (`settings-rate-app`) on light/dark phone and tablet, launches `openPlayStore` on tap, and displays `'Could not open Google Play.'` warning toast when store launch throws.

### Real-device checks still required (not covered by automated tests)
- **Play Store installed (`com.android.vending`):** Verify on a physical Android device with Google Play Store that tapping **Rate on Google Play** (from both the prompt and Settings) opens Notiflow's official Play Store listing via `market://details?id=com.notificationhandler.notification_handler`.
- **Play Store unavailable / disabled:** Verify on a device or profile without Google Play Store (or with Play Store disabled) that `PLAY_STORE_UNAVAILABLE` displays `'Could not open Google Play.'` without crashing or setting `pref_rate_opted_out`.
- **Accessibility & layout:** Verify TalkBack announcement order, focus navigation, and large-display scaling on physical phone and tablet hardware.
