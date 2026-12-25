# Sender Rules, VIP Breakthrough & Signal Digest

**Status:** Domain, repository, and native Android engine implemented; UI screens in progress (`ui-worker`); automated test execution and physical-device verification pending.  
**Platform:** Android only (iOS cannot intercept other apps' notifications — see [`ios-platform-limitations.md`](ios-platform-limitations.md))  
**Related backlog items:** NF-027 (VIP People Breakthrough), NF-031 (Per-Contact / Group Rules), NF-026 (Signal Digest Only Important), NF-028 (Digest Delivery Notifications)

---

## 1. Status and purpose

Time-based app schedules silence entire apps during focus or sleep windows, which creates two friction points:

1. **All-or-nothing app silencing:** Users often need specific people (family, partner, manager) or specific group chats to break through a quiet window or follow their own schedule, without unmuting the whole app.
2. **Noisy Catch-Up Digests:** Reviewing every silenced promotional or routine notification in Digest can defeat the purpose of staying focused. Users want Notiflow to surface **important** silenced notifications first—entirely offline—and optionally notify them only when something important was caught.

**Scope:**
- **NF-027 (VIP People Breakthrough):** Mark specific senders or group chats per app as VIP so their notifications break through app-level schedules, Quick Mute, and Strict Mode.
- **NF-031 (Per-Contact / Group Rules):** Configure per-sender or per-group schedules (`BLOCK` / `ALLOW` / `Permanent` / `Always Allow`) evaluated ahead of app-level rules.
- **NF-026 (Signal Digest Only Important):** Classify silenced notifications offline for importance (`VIP sender`, `Important sender`, `OTP detected`, `Security`, `Payment`, `Delivery`, `Urgent keyword`, `Repeated messages`), filter Digest to important items, and allow local user feedback ("Important" / "Not important").
- **NF-028 (Digest Delivery Notifications):** Add an **Only if important** option to Daily Catch-up Summary so scheduled Digest notifications stay silent unless at least one important silenced notification is waiting.

**Explicit non-goals:**
- No `READ_CONTACTS` Android permission. Sender selection uses a local **Recent Senders** picker populated from notifications already observed by Notiflow, plus manual text entry.
- No cloud/LLM classification or network requests. All importance heuristics and user feedback remain 100% on-device.
- Call ringing remains outside Notiflow's notification-rule scope.

---

## 2. Decisions and rule priority order

### 2.1 Evaluation priority order (`VIP > Contact/Group Rule > App Rule`)

`NativeScheduleEvaluator.evaluateNotification(...)` evaluates incoming notifications in strict order:

1. **VIP breakthrough (`isVip == true`):** Checked **before** temporary overrides, Quick Mute (`global_mute`), Strict Mode, and app-level schedules. If an enabled `SenderRule` with `isVip == true` matches the notification's sender/conversation and is currently active (matching schedule window and `daysOfWeek`), the notification is immediately allowed (`shouldBlock = false`, `reason = "Allowed: VIP breakthrough"`, `ruleName = "VIP"`).
2. **Non-VIP Contact / Group Rule (`isVip == false`):** Evaluated **before** app-level `ScheduleRule`s (unless overridden by a global mute/override). An enabled matching `SenderRule` determines allow/block using its `ScheduleMode`, `startTime`/`endTime`, and `daysOfWeek`.
3. **App-level Rule (`ScheduleRule`):** Applied when no enabled `SenderRule` matches.

### 2.2 Recent Senders picker (zero Contacts permission)

- Notiflow never requests `READ_CONTACTS`.
- `NotiflowDatabase.getRecentSenders(packageName, userId)` queries distinct non-empty `sender_name` values from recent `notification_events` for that app profile.
- Flutter fetches suggestions via `AndroidNotificationPlatform.getRecentSenders(packageName, userId: userId)`. Users can pick from recent senders or type any name/group pattern manually.

### 2.3 Offline importance signals & local feedback

Notifications are classified on-device by `SignalImportance.classify(...)` (Kotlin, during background listener recording) and `SignalImportanceEvaluator.evaluate(...)` (Dart, for local evaluation/previews):

1. **VIP sender** (`"VIP sender"`): Matches an active VIP rule.
2. **User sender feedback** (`ignoredSenders` suppresses; `importantSenders` marks `"Important sender"`): Per-`appKey` sender lists updated locally via `ScheduleRepository.markSenderImportant(...)` and `AndroidNotificationPlatform.setEventImportance(...)`.
3. **OTP detection** (`"OTP detected"`): 4–8 digit numeric code combined with OTP context keywords (`otp`, `verify`, `verification`, `passcode`, `security code`, `one-time`, `2fa`, `pin`, etc.).
4. **User keyword feedback** (`ignoredKeywords` suppresses non-OTP keyword matches; `importantKeywords` marks important): Updated locally via `ScheduleRepository.markKeywordImportant(...)`.
5. **Built-in offline categories:**
   - **Security** (`"Security"`): `security alert`, `unauthorized`, `suspicious`, `login attempt`, `new sign-in`, `password reset`, `fraud`, `locked`, etc.
   - **Payment** (`"Payment"`): `payment`, `debited`, `credited`, `transaction`, `invoice`, `receipt`, `upi`, `refund`, `transfer`, `paid`, etc.
   - **Delivery** (`"Delivery"`): `out for delivery`, `delivered`, `arriving`, `shipped`, `dispatched`, `parcel`, `tracking`, etc.
   - **Urgent keyword** (`"Urgent keyword"`): `urgent`, `asap`, `emergency`, `immediately`, `critical`, `action required`, etc.
6. **Repeat burst** (`"Repeated messages"`): `burstCount >= 3` (`BURST_THRESHOLD = 3` within `BURST_WINDOW_MS = 5 * 60 * 1000L`) tracked in-memory per `(packageName, userId, senderName)` in `NotificationHandlerListenerService`.

*(Note: Kotlin `SignalImportance` checks OTP before `ignoredKeywords` and returns `"Urgent keyword"` for custom `importantKeywords`, while Dart `SignalImportanceEvaluator` checks `ignoredKeywords` and `importantKeywords` before OTP and returns `"Important keyword"` for custom `importantKeywords`. Keep both aligned if behavior is unified later.)*

---

## 3. Entry points and controls (UI in progress)

- **App Details (`AppDetailsScreen`):** Entry point for managing VIP People and Per-Contact/Group Rules for a specific `(packageName, userId)` app profile, backed by the Recent Senders picker (`getRecentSenders`) and manual pattern input.
- **Activity → Digest (`ActivityScreen`):** Displays importance badges/reasons (`isImportant`, `importanceReason`), an "Only important" filter, and local feedback actions to mark an event/sender important or not important (`setEventImportance` + `markSenderImportant`).
- **Settings → Notifications & Behavior → Catch-up Digest (`SettingsScreen`):** Adds the **Only if important** toggle (`DigestNotificationSettings.onlyIfImportant`) alongside the existing Morning/Evening summary schedule.

---

## 4. Data, persistence, and Reset All

### 4.1 Flutter preferences (`ScheduleRepository`)

- `pref_sender_rules`: JSON-encoded list of `SenderRule` objects (`id`, `appKey`, `packageName`, `userId`, `senderPattern`, `isGroup`, `isVip`, `mode`, `startTime`, `endTime`, `daysOfWeek`, `strongAlert`, `enabled`, `createdAt`, `updatedAt`).
- `pref_signal_importance`: JSON-encoded `SignalImportanceConfig` (`importantKeywords`, `ignoredKeywords`, `importantSenders`, `ignoredSenders`, `gentleAlertForImportant`).
- Synced to native Android via `syncSchedules` payload keys `senderRules` and `signalImportance`.

### 4.2 Native Android storage (`NotiflowDatabase`, `NativeScheduleStore`, `DigestNotifier`)

- `NotiflowDatabase` (`DB_VERSION = 11`): Adds `is_important` (`INTEGER`), `importance_reason` (`TEXT`), and `sender_name` (`TEXT`) columns on `notification_events` (migrated in `onUpgrade` and `ensureNotificationEventColumns` in `onOpen`). Version 11 also preserves or creates the privacy settings table when upgrading from either version 10 schema. `getEventsJson` and `getDigestJson` expose `isImportant`, `importanceReason`, `senderName`, and `DueWindow.importantCount`.
- `DigestNotifier`: Persists `KEY_ONLY_IF_IMPORTANT` (`onlyIfImportant`, default `false`) in `notiflow_digest` `SharedPreferences`. When `onlyIfImportant && totalImportant == 0`, scheduled Digest notifications are skipped. When `totalImportant > 0`, the notification formats `"$totalWaited waited · $totalImportant important · Top: ..."` and attaches `EXTRA_ONLY_IMPORTANT = "onlyImportant"` on the tap `PendingIntent`.

### 4.3 Reset All

Following [`docs/reset-all-protocol.md`](reset-all-protocol.md):
- `ScheduleRepository.resetAllRules()` and `ScheduleRepository.resetAllData()` clear `_senderRules` and reset `_signalImportanceConfig` to `const SignalImportanceConfig()`, removing `pref_sender_rules` and `pref_signal_importance` from `SharedPreferences`.
- `NativeScheduleStore.resetAllData(...)` clears in-memory/persisted `senderRules`, `signalImportance`, and burst tracking, wipes `notification_events` (including `is_important`, `importance_reason`, `sender_name`), and calls `DigestNotifier.reset(...)`, which clears `KEY_ONLY_IF_IMPORTANT` (`onlyIfImportant` returns to `false`).

---

## 5. Verification status

- **Unit tests authored (execution pending):**
  - `test/domain/sender_rule_test.dart` (Dart models, `matchesSender`, `SignalImportanceEvaluator`, `ScheduleRepository` CRUD, `syncSchedules` payload, and Reset All).
  - `android/app/src/test/kotlin/com/notificationhandler/notification_handler/SignalImportanceTest.kt` (Kotlin `SignalImportance.classify` across VIP, OTP, keywords, ignored overrides, and burst threshold).
- **Pending verification:**
  - Running `flutter test` and `./gradlew :app:testDebugUnitTest` in an environment with network/build cache access.
  - UI widget tests once `ui-worker` completes the UI screens.
  - Physical-device verification: VIP breakthrough during active Quick Mute / Strict Mode, Recent Senders population from real notifications without Contacts permission, Digest "Only if important" alarm delivery, and Reset All clearing all new preferences and columns.
