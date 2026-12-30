# Catch-Up Digest & Dashboard — Feature Specification

**Status:** Implemented (Phase 1, Phase 2 snooze-release, swipe-to-delete, and the **Daily Catch-up Summary** twice-daily notification schedule). Kotlin unit tests (`:app:testDebugUnitTest`), debug Kotlin and Android-test compilation, `flutter analyze --no-fatal-infos` on modified Dart/test files (0 errors and 0 warnings; 21 info-level notices), and the full Flutter test suite (`flutter test --reporter expanded`: **318/318 passed**, with `com.notificationhandler/bridge` mocked in widget tests) pass. Android instrumentation execution (`NotiflowDatabaseTest`) and physical-device verification of the twice-daily alarm schedule and reboot/`TIME_SET`/`TIMEZONE_CHANGED` recovery remain pending.
**Platform:** Android only (iOS cannot intercept other apps' notifications — see `ios-platform-limitations.md`)
**Last updated:** 6 Dec 2026

This document records the design decisions, current implementation, and verification scope for Catch-Up Digest and the Dashboard. Items marked **Decided** were agreed with the product owner. Items marked **Proposed** are implementation suggestions that may still change. Items marked **Verify** must be tested on a real device before relying on them. Note: the original per-rule-end Notiflow notification (§3.2, §7 Settings, §8 Phase 2.3) has been superseded by **Daily Catch-up Summary** (twice daily at customizable Morning and Evening times), while Android snooze-and-release at each rule end (§3.1) and `Activity → Digest` (`rule_windows`) remain intact.

---

## 1. Problem

When Notiflow silences an app during a rule window, the user has to open the Activity tab and scan individual entries to find out what they missed. The goal is to make catching up effortless: when a rule ends, the missed notifications become available again and the user is told about it once.

---

## 2. Core behaviour: `rule_windows` snooze/release + twice-daily summary

**Decided & Current Implementation**

- **Rule-end snooze-and-release is unchanged:** A digest record in SQLite (`rule_windows`) is tied to a **rule window**, not a global focus session. Activity → Digest and Dashboard include active and ended windows. Android still releases snoozed originals automatically at `end_ms + 60_000L`.
- **Profile-specific windows:** Original and cloned apps use separate windows
  and held-notification rule reconciliation even when they share a package
  name. Records created before profile IDs were stored default to the primary
  profile. Activity backups retain the profile ID when present.
- **Twice-daily Notiflow summary (supersedes per-rule-end notification):** Notiflow's own Catch-up Digest notification no longer fires on every rule end. Instead, **Daily Catch-up Summary** fires twice a day at customizable **Morning** (default `7:00 AM` / `420` minutes) and **Evening** (default `7:00 PM` / `1140` minutes) times (`>= 60` minutes apart in circular 24-hour distance, formatted in 12h or 24h per **24-Hour Time Format**).
- **Elapsed-period scoping:** Each scheduled summary checks unnotified ended windows with unread non-summary events whose release time fell in `(windowStartMs, windowEndMs]`. Its count includes only unread events.
- **Numeric release boundaries:** Release-time queries cast timestamp parameters to integers because SQLite arithmetic expressions do not inherit column affinity and Android `rawQuery` binds string arguments. A window is open before its release millisecond and due exactly at release; summary ranges exclude their start and include their end. Verify these boundaries with Android instrumentation, not compilation alone.
- **Silent when caught up:** If 0 unreviewed ended windows exist in that elapsed period, Notiflow stays completely silent (no empty notification is ever posted).

### Edge cases (all **Decided** / implemented)

| Case | Behaviour |
|---|---|
| Overlapping rules for the same app (e.g. 9–5 and 4–6) | Merged into one `rule_windows` entry ending when the app stops being silenced (6 PM). |
| Several rules (same or different apps) ending in the same period | Combined into one twice-daily Notiflow summary notification, grouped by app (with individual apps released at their respective rule ends). |
| Rule that crosses midnight (e.g. 10 PM–7 AM) | Originals release at 7 AM; the ended window is included in the next scheduled summary slot after it ends. |
| Temporary pause (e.g. "Pause for 1 hour") | Treated as a finite rule window; originals release when the pause ends and appear in `Activity → Digest` and the next summary slot if unreviewed. |
| Permanent mute (no end time) | No `rule_windows` entry and no digest. Notifications remain visible in the Activity tab only. |
| Nothing suppressed (or all windows already reviewed/deleted before the slot) | Stays completely silent — no notification posted. |
| Only one notification suppressed in an unreviewed ended window | Included in the scheduled summary (even a single item counts). |

---

## 3. Delivery: snooze the originals + one short Notiflow notification

**Decided**

### 3.1 Original notifications come back via Android snooze

- Instead of cancelling a notification during a rule window, Notiflow **snoozes** it (`NotificationListenerService.snoozeNotification(key, durationMs)`) until the window's end time.
- At the end time Android re-posts the **original notification from the original app** (WhatsApp, Slack, Gmail, etc.) with its own icon, content and tap action, so tapping it opens the exact chat/email. This works for **any app**, not only WhatsApp.
- If the source app removes its own notification during the window (e.g. the message was read on another device), it does not come back. This is desirable.
- Returned originals should come back **silently**; only the Notiflow notification (3.2) makes a sound.

**Exceptions (Decided)**

- Ongoing / foreground notifications (media players, navigation, uploads) cannot usefully be snoozed; they keep today's cancel behaviour.
- Permanent mute keeps today's cancel behaviour (there is no end time to snooze to).

**Verify on device (OnePlus CPH2573 and at least one other Android version)**

- Whether returned originals re-alert (sound/vibration). Android normally lets the source app's channel decide. If they cannot be kept silent, decide again between accepting the alerts or another approach.
- Whether snoozed notifications survive a phone restart. If they are lost, the Digest list in the app (section 5) is still complete, because every item is also stored in the database.
- Re-snoozing works reliably when a rule's end time changes (see 3.4).
- Behaviour when 20+ notifications return at once.

### 3.2 Twice-daily Notiflow summary notification (Daily Catch-up Summary)

*(Supersedes the original per-rule-end notification wording; `DigestPlanner.digestText` remains in code for compatibility while live posting uses `DigestPlanner.scheduledDigestText` via `DigestNotifier.postScheduledDailyDigest`.)*

- Fires twice daily at the user's configured **Morning** (default `7:00 AM`) and **Evening** (default `7:00 PM`) times only when `getUnreviewedEndedWindowsInRange(slot.windowStartMs, slot.windowEndMs, nowMs)` returns at least one unreviewed ended window.
- Stays completely silent when 0 unreviewed ended windows exist for that elapsed period. The former importance-only preference is ignored.
- If **Daily Catch-up Summary** is toggled off or `POST_NOTIFICATIONS` is denied, non-empty due windows in that slot are marked `DIGEST_SKIPPED` (`2`) so they are not posted later, while still appearing in `Activity → Digest`. Otherwise Notiflow submits the notification on channel `catch_up_digest` (notification ID `7001`, `IMPORTANCE_DEFAULT`) and marks windows `DIGEST_SHOWN` (`1`) and advances the last-posted slot only after submission succeeds. Transient database or permission exceptions use bounded per-slot retries (`MAX_SLOT_RETRIES = 3`, cleared on Reset All) without consuming the slot prematurely.
- Rescheduling daily or weekly summary alarms checks whether the most recent slot is overdue and eligible before replacing the pending alarm with the next future slot, and per-notification holds no longer reschedule summary alarms unnecessarily.
- Digest loading batches window event reads into constant SQLite queries (`getDigestJson` and `queryDigestWindows`) instead of issuing one child query per rule window, and Dashboard fetches aggregate counts (`getDashboardMetrics`) while hidden tabs defer refreshes until opened.
- Wording (`DigestPlanner.scheduledDigestText`, using `DateFormat.getTimeFormat(context)` for `<start> – <end>`):
  - Title: `Quiet summary · <start> – <end>`
  - Single app body: `<AppName>: <total> silenced`
  - Several apps body: `<total> silenced · <App1> <N1> · <App2> <N2>` (sorted by count descending, then display name)
- Content after unlock: **app display names and counts only** (no sender names or message text).
- Lock screen (`VISIBILITY_PRIVATE` public version): `Quiet summary · <total> silenced`.
- Tapping opens **Activity → Digest**; tapping or dismissing the summary marks only the event versions included in that summary reviewed. New arrivals or updates after it was prepared remain unread. Reviewing or deleting in the app cancels notification `7001` if no shown-unreviewed events remain.
- Legacy importance columns remain in the database without rewriting existing records. Sender names remain available for VIP shortcuts; see [`sender-rules-and-signal-digest.md`](sender-rules-and-signal-digest.md).

### 3.3 Notification permission

**Decided:** add `POST_NOTIFICATIONS` (Android 13+).

- **New installs:** ask when the user opens the app for the first time.
- **Existing Play Store users:** ask on the first app open after updating to the version that ships this feature.
- Ask only if the permission is not already granted, and only once per install/update. Android allows the prompt to be shown at most twice before it stops appearing, so Notiflow must not nag.
- If the user declines: snooze/release and the in-app Dashboard card and Digest view keep working; only the Notiflow notification is skipped. Turning on the Settings toggle (section 7) asks again, or opens system settings if Android no longer shows the prompt.
- Android 12 and older: no prompt needed (permission is granted at install).

### 3.4 Editing or deleting a rule while notifications are snoozed

**Decided**

- **Rule edited and its end time changes:** re-snooze that app's held notifications to the new end time, and move the Notiflow notification to the new end time.
- **Rule edited so the window has already ended:** release the held notifications immediately and send the digest.
- **Rule deleted:** release that app's held notifications immediately (and send the digest if anything was held).
- **App removed from Notiflow, or its rules turned off:** treated like a deleted rule — release immediately.
- **Rule extended after its Notiflow notification was already posted (or skipped):** the old window is left as is. Newly silenced notifications go into a new window that starts where the old one ended, and get their own Notiflow notification.

---

## 4. Storage: local SQLite database

**Decided**

- Use a local on-device **SQLite** database written by the Kotlin side with Android's built-in SQLite and read by Flutter through the platform channel (see section 10).
- **Retention: 30 days**, pruned automatically.
- The Activity log moves from the 150-event `SharedPreferences` list into the same database, removing the 150-event cap. Activity and Digest share one source of truth.

**Proposed record fields** (~1 KB per row; 300/day × 30 days ≈ 9 MB worst case)

- id, package name, app name, title, text (truncated), post time
- notification key / conversation key (for de-duplication)
- rule id + window instance id (window start/end)
- action (silenced / allowed / snoozed / released)
- reviewed flag, digest id

**Privacy (Proposed, aligned with `privacy.md`)**

- Stored in private app storage only.
- Excluded from Android cloud backup.
- Wiped by "Reset All Rules & Log".
- Not included in the `.notiflow` backup file (that stays rules-only).
- `privacy.md` and the Play Store data-safety answers must be updated when this ships.

### Accurate counts (Decided)

- Apps such as WhatsApp re-post/update the same notification as new messages arrive. Counts must be based on unique notifications/conversations, not raw events, so numbers are not inflated.

### Reviewed state (Decided)

- Opening the digest or dismissing the Notiflow notification marks those items as reviewed.
- Opening an active or ended window marks the displayed event versions read after the database confirms the write. A subsequent arrival or update is unread, including when it races the review. Failures leave the indicator visible and show a retry message.
- An identical repost with the same notification and conversation identity within the existing rapid-duplicate interval does not make a reviewed event unread; an identical later event, changed identity or changed displayed content does. An indistinguishable new alert inside that interval may still be treated as a repost. For redacted sensitive content, comparison uses a short-lived in-memory fingerprint; if it is unavailable after expiry or restart, the repost is conservatively treated as an update.
- Database upgrades migrate existing window review state to its events, preserving reviewed and unread windows.
- Clearing matching Digest records removes the same Activity records from all
  tabs, while leaving Insights counts and held notifications intact. Later
  notifications can appear in an active window again. See
  [Activity filters and deletion](dashboard-activity-ui.md#activity-filters-and-deletion).
- The Dashboard "review now" card counts only unreviewed items.
- The next digest includes only new items.

### Which apps (Decided)

- All managed apps are included. No per-app include/exclude setting (keep it simple).

### Priority (Decided)

- Inside the digest, conversation/messaging apps are listed before promotional/other apps.

---

## 5. Scheduling, recovery & battery

**Implemented**

- Primary release mechanism is Android snooze, so Android itself releases the originals at each rule's end time (`end_ms + 60_000L`); no alarm is needed for releasing originals.
- The **Daily Catch-up Summary** notification uses a one-shot **inexact** `AlarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)` (request code `2`, `ACTION_DIGEST_ALARM` -> `DigestReceiver` -> `DigestNotifier.postScheduledDailyDigest`) — **zero new manifest permissions** (no `USE_EXACT_ALARM` or `SCHEDULE_EXACT_ALARM`, avoiding Play policy restrictions and Android 14+ restricted exact-alarm prompts).
- When **Daily Catch-up Summary** is enabled, `rescheduleDailyDigest` schedules the next Morning or Evening local wall-clock slot (`nextDailySlotAlarmMs`) and reschedules after each trigger; when toggled off, it cancels the alarm and notification `7001`.
- **Duplicate-post & staleness protection (`DigestPlanner.shouldPostDailySlot`):** Persists `last_posted_digest_slot_id` (`YYYY-MM-DD_MORNING` or `YYYY-MM-DD_EVENING` in `notiflow_digest` `SharedPreferences`) so a slot never posts twice, and enforces a **3-hour max-lateness guard** (`MAX_LATE_DIGEST_MS = 3 * 60 * 60_000L`) so stale summaries do not fire hours after a phone was powered off.
- **System recovery (`DigestBootReceiver` & lifecycle hooks):**
  - `BOOT_COMPLETED` and `MY_PACKAGE_REPLACED` invoke `DigestNotifier.postDueIfScheduled(context.applicationContext)` (posts if within the lateness guard and not already handled, then reschedules).
  - `TIME_SET` and `TIMEZONE_CHANGED` invoke `DigestNotifier.rescheduleAll(context.applicationContext)` only (recomputes the next local wall-clock alarm without firing stale summaries).
  - `NotificationHandlerListenerService.checkHeldAfterConnect()` calls `postDueIfScheduled` and `rescheduleAll` after reconciling held notifications; `AndroidNotificationBridge.init` also triggers `rescheduleAll`.
- Ask for "battery: unrestricted" **only** if device testing shows digests being missed (OnePlus is aggressive with background apps).

---

## 6. Opening the exact chat

**Decided**

- Solved by snooze: the returned original notification keeps its own tap action.
- The Notiflow notification and items tapped in the in-app Digest open the source app's home screen (the original "open this chat" link is a live system token that cannot be saved to the database).

---

## 7. New Dashboard tab

**Decided**

- Current bottom navigation on phone: **Dashboard | Apps | Activity | Settings**.
  Add Apps opens as its own page from Apps. The original Rules destination was
  renamed; see [Dashboard and Activity UI](dashboard-activity-ui.md).
- The app opens on the **Dashboard** tab at launch.
- The top-right profile icon is removed, because a profile icon implies user accounts, which Notiflow does not have.
- Tablet: the left navigation rail shows the same four tabs (Dashboard | Apps | Activity | Settings).
- Built from the current home page styling — same theme, fonts (Tangerine header, existing body fonts) and colours. The product owner may suggest design changes later; no separate design-reference image yet.

### Dashboard contents, top to bottom (Decided)

1. Greeting card (moved from the current home page).
2. Intercepted and Permitted recorded-notification counts, linking to the
   corresponding Activity filters. Current colors and layout are documented in
   [Dashboard and Activity UI](dashboard-activity-ui.md).
3. Quick pause buttons (moved, same format, grid and alignment).
4. Digest overview, e.g. "8 silenced notifications — review now" (unreviewed count; tapping opens the Activity Digest view).

**Decided:** no status line such as "WhatsApp quiet until 5:00 PM" (it does not scale when many apps are scheduled).

### Apps tab

- Keeps the managed app list and rules management (the current home page minus the items moved to the Dashboard).

### Activity tab

- Gains a **Digest** filter alongside **All** and **Silenced**, listing past digests grouped by app with the reviewed state.

### Settings

- **Implemented (`Settings → Notifications & Behavior → Catch-up Digest`, see [Settings layout](settings-layout.md)):**
  - **Daily Catch-up Summary** toggle (`ValueKey('toggle-digest')`, default on), showing `NEEDS PERMISSION` only while permission is missing; the enabled state does not show a green `ALLOWED` pill. Conditional **Allow Notiflow Notifications** uses `ValueKey('settings-digest-allow')`.
  - When enabled, two customizable time pickers (`ValueKey('settings-digest-morning-time')`, default `7:00 AM`; `ValueKey('settings-digest-evening-time')`, default `7:00 PM`), formatted in 12h/24h via **24-Hour Time Format** and validated both in Flutter and native `setDigestTimes` to be `>= 1 hour` (`60` minutes) apart in circular 24-hour distance (`'Choose times at least 1 hour apart.'`). Their labels and icons reflect the configured time: Morning (`5:00 AM`–`11:59 AM`), Afternoon (`12:00 PM`–`4:59 PM`), Evening (`5:00 PM`–`9:59 PM`), or Night (`10:00 PM`–`4:59 AM`). One reset control (`settings-digest-reset`) aligns with the **Daily Catch-up Summary** title at the top-right of the card, directly above its toggle, and restores both times to `7:00 AM` and `7:00 PM`; it is disabled when both are already at default.
- **Reset All ([reset-all-protocol.md](reset-all-protocol.md)):** `DigestNotifier.reset` (called by `NativeScheduleStore.resetAllData`) clears `digest_notifications_enabled`, `digest_morning_minutes`, `digest_evening_minutes`, and `last_posted_digest_slot_id` (plus the Weekly Insights keys) from `notiflow_digest` using `.commit()`, cancels notifications `7001` and `7002`, and cancels both scheduled alarms.

All new UI must support light and dark mode on phone and tablet.

---

## 8. Implementation phases

Work is split into two phases. Phase 1 is in-app only and needs no new permissions, so it can ship and be tested on its own. Phase 2 changes how notifications are silenced and adds the Notiflow notification. Each phase ends with tests, docs, and a device check before moving on.

### Phase 1 — Storage, Dashboard tab and in-app Digest

**Goal:** the user can see what each active or ended rule window silenced, grouped by app, from the Dashboard and Activity Digest view. Notification behaviour on the phone is unchanged.

**Status:** 1.1–1.5 implemented; automated checks and migration verified on the connected phone. A real notification through an ending rule still needs an end-to-end device check. Notes on how it was built:
- The database is written natively in Kotlin (`NotiflowDatabase.kt`, `SQLiteOpenHelper`) because the listener service records events while Flutter is not running; Flutter reads it over the method channel.
- A window is "the continuous period the app is silenced", found by scanning the schedule minute by minute. So overlapping rules, and a pause that falls inside a rule, form one window. A pause on its own forms its own window. Permanent mute (silenced for more than 8 days) has no window.
- Kotlin unit tests cover the window calculation. Android instrumentation tests exercise SQLite de-duplication, pruning, migration and reviewed-state persistence in a separate test database.

#### 1.1 Local database

- Create the on-device SQLite database (see section 10 for how it is written).
- Tables (proposed):
  - `notification_events` — one row per notification seen for a managed app: id, package name, app name, title, text (truncated), post time, notification key, conversation key, action (silenced / allowed / snoozed / released), rule id, window id, reviewed flag.
  - `rule_windows` — one row per rule window instance: window id, package name, rule id, start time, end time, status (active / ended / released), digest posted flag.
- Indexes on post time, package name and window id.
- Automatic 30-day pruning (run when the app opens and once a day from the listener service).
- One-time migration: copy the existing 150-event Activity log from `SharedPreferences` into the database, then remove the old key.
- "Reset All Rules & Log" in Settings wipes the database.
- Cloud backup already disabled (`allowBackup="false"` in `AndroidManifest.xml`); confirm `data_extraction_rules.xml` also excludes the database.

#### 1.2 Recording rule windows

- When the listener silences a notification, work out which rule window it belongs to, including:
  - overlapping rules for the same app (merged into one window that ends when the app stops being silenced);
  - rules that cross midnight;
  - temporary pauses (a pause is its own window);
  - permanent mute (no window; events are stored but never form a digest).
- De-duplicate: an update to the same notification key, or a new message in the same conversation, updates the existing row instead of adding a new one, so counts are accurate.
- A window is marked "ended" when its end time passes. In Phase 1 this is detected when the app opens or the listener next runs (no alarms yet).

#### 1.3 Activity tab

- Read the Activity list from the database instead of `SharedPreferences` (no 150-event cap; 30 days of history).
- Add a **Digest** filter next to **All** and **Silenced**:
  - one card per active or ended window: app icon, app name, window time range (date + time in the existing format), unique notification count;
  - expanding a card shows its notifications (bold title, regular text, same sizes as today's records);
  - messaging/conversation apps listed before promotional/other apps;
  - windows with unread events visually marked; opening a card marks its displayed events read;
  - tapping a notification opens the source app's home screen.
- Empty state when there is nothing to catch up on.

#### 1.4 New Dashboard tab

- New `DashboardScreen` tab; the current home page becomes the **Rules** tab.
- Move, in the same format, grid and alignment as today:
  1. greeting card;
  2. Intercepted and Permitted cards;
  3. quick pause buttons.
- Add below them the **digest overview** card: "N silenced notifications — review now" (unreviewed count only; hidden or shown as "All caught up" when zero). Tapping opens Activity → Digest.
- No "WhatsApp quiet until…" status line.
- Same theme, fonts and colours as the current app; light and dark mode on phone and tablet.

#### 1.5 Navigation

- Phone bottom bar and tablet rail: **Dashboard | Rules | Activity | Settings** (revised after Phase 2; Add Apps opens from Rules).
- The app opens on the Dashboard tab.
- Remove the top-right profile icon.
- Update any code that switches tabs by index (e.g. "Add app" shortcuts, onboarding finish).

#### 1.6 Tests, docs and device check

- Unit tests: window calculation (overlap, midnight, pause, permanent mute), de-duplication, 30-day pruning, migration from `SharedPreferences`, reviewed state.
- Widget tests: Dashboard layout, Digest filter, navigation order — light/dark, phone/tablet.
- Update `README.md`, `APP_FEATURES.md`, `privacy.md` (new storage and retention), `architecture.md`.
- Install on the phone and check the Activity history survives the migration.

**Phase 1 is done when:** the Dashboard is the start tab, Activity shows a complete 30-day history with a working Digest filter, counts match unique notifications, and all tests pass.

### Phase 2 — Snooze, scheduled summary notifications and permission

**Goal:** when a rule ends, the original notifications come back by themselves via Android snooze, while Notiflow posts at most two calm daily summaries (Morning & Evening) covering unreviewed ended windows.

**Status:** Snooze-and-release, `POST_NOTIFICATIONS` permission, and the **Daily Catch-up Summary** twice-daily scheduling update are implemented. Kotlin unit tests, Kotlin debug/androidTest compilation, `flutter analyze --no-fatal-infos` (0 errors and 0 warnings; 21 info-level notices), and the full Flutter test suite (`flutter test --reporter expanded`: **318/318 passed**, with native bridge calls mocked in widget tests) pass. `NotiflowDatabaseTest` instrumentation execution and physical-device checks for the twice-daily alarm schedule remain pending. Notes on how it was built:
- Silenced notifications are snoozed until one minute after the window's last silenced minute (`DigestPlanner.releaseAt`). Cancel is kept for permanent mute, eligible foreground notifications, and Android below 8.0. Recognized call notifications are left untouched.
- Held notifications are tracked in `held_notifications` (key, package, window, release time), so a returning original is recognised even if its event was de-duplicated. Database version 2+ tracks `delivery` in `notification_events` (`snoozed` / `released` / `removed`).
- Decisions are evaluated at the current time, not the notification's original post time, because a returning snoozed notification can keep its old post time.
- After a rule change the bridge re-checks held notifications (`reconcileHeld`): still silenced with a new end → re-snoozed; no longer silenced or window over → released by re-snoozing for 1 second; permanent mute → cancelled.
- **Twice-daily scheduled posting (replacing per-rule-end posting):** `NotificationHandlerListenerService` no longer schedules a per-rule-end notification (`postDigestRunnable`) when returning originals. Instead, `DigestNotifier` schedules one-shot inexact `AlarmManager.setAndAllowWhileIdle` alarms for the user's customizable Morning (default `7:00 AM`) and Evening (default `7:00 PM`) slots (`DigestPlanner.nextDailySlotAlarmMs` / `mostRecentCompletedDailySlot`), checking `last_posted_digest_slot_id` and the 3-hour `MAX_LATE_DIGEST_MS` guard, and querying `NotiflowDatabase.getUnreviewedEndedWindowsInRange(slot.windowStartMs, slot.windowEndMs, now)`.
- `digest_posted`: `0` pending, `1` shown, `2` skipped (toggle off or no permission). Skipped windows are never posted later; they remain in the in-app Digest. Empty slots (`windows.isEmpty()`) post nothing.
- After a reboot or app update (`BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`) or listener reconnect (`checkHeldAfterConnect`), `DigestNotifier.postDueIfScheduled` posts any due slot within the lateness guard and `rescheduleAll` sets the next alarms; on `TIME_SET` / `TIMEZONE_CHANGED`, `DigestBootReceiver` calls `rescheduleAll` only.

#### 2.1 Snooze instead of cancel

- During a rule window or temporary pause, snooze the notification until the window's end time instead of cancelling it.
- Keep cancelling for: permanent mute, and ongoing/foreground notifications (media, navigation, uploads).
- Record each snoozed notification in the database as "snoozed"; mark it "released" when it comes back (stored in the `delivery` column, see Status).
- When a released notification comes back, the listener must let it through (the rule has ended) and must not log it as a new event.
- If the source app removes the notification during the window, mark it removed; it still appears in the in-app Digest.

#### 2.2 Rule changes while notifications are snoozed

- End time changed: re-snooze held notifications to the new end time.
- Window already over after the edit: release immediately (the ended window becomes eligible for the next scheduled summary slot if unreviewed).
- Rule deleted, app removed from Notiflow, or rules turned off for that app: release immediately.

#### 2.3 Notiflow summary notification (updated to Daily Catch-up Summary)

*(Originally implemented as an end-of-rule notification; updated to twice-daily **Daily Catch-up Summary** in §3.2.)*

- Notification channel `catch_up_digest` ("Catch-up digest", `IMPORTANCE_DEFAULT`, notification ID `7001`).
- Wording: `Quiet summary · <start> – <end>`, body `<AppName>: <total> silenced` (single app) or `<total> silenced · <App1> <N1> · <App2> <N2>` (multi-app).
- Lock screen shows total only (`Quiet summary · <total> silenced`).
- App display names and counts only — no sender names or message text.
- Never posted for an empty slot; posted even for a single silenced notification.
- Tapping opens Notiflow on Activity → Digest; tapping or dismissing marks the included event versions reviewed.
- Respects the **Daily Catch-up Summary** Settings toggle.

#### 2.4 Scheduling and restarts (updated)

- One-shot inexact `AlarmManager.setAndAllowWhileIdle` scheduled for the next Morning or Evening slot while enabled (cancelled when toggled off).
- `BOOT_COMPLETED` / `MY_PACKAGE_REPLACED` invoke `DigestNotifier.postDueIfScheduled` (with `last_posted_digest_slot_id` and 3-hour `MAX_LATE_DIGEST_MS` guards); `TIME_SET` / `TIMEZONE_CHANGED` invoke `DigestNotifier.rescheduleAll` only.
- No exact-alarm permission; ask for "battery unrestricted" only if testing shows missed summaries.

#### 2.5 Notification permission

- `POST_NOTIFICATIONS` in `AndroidManifest.xml`.
- Ask on the first open after install, and on the first open after updating to this version, if not already granted (Android 13+).
- Ask once only; the Settings toggle / **Allow Notiflow Notifications** re-asks or opens system notification settings.

#### 2.6 Settings

- **Catch-up Digest** card under **Settings → Notifications & Behavior** with **Daily Catch-up Summary** (`toggle-digest`, default on), customizable **Morning** (`7:00 AM`) and **Evening** (`7:00 PM`) time pickers (`>= 1 hour` apart), and permission state.

#### 2.7 Tests, docs and device check

- Unit/Kotlin tests: snooze vs cancel decision, re-snooze on edit, release on delete, slot boundaries (`nextDailySlotAlarmMs`, `mostRecentCompletedDailySlot`), duplicate/lateness guards (`shouldPostDailySlot`), wording (`scheduledDigestText`), and Reset All (`DigestNotifier.reset`).
- Widget tests: Settings toggle, Morning/Evening pickers, 1-hour validation, 12h/24h formatting, and permission prompt flow — light/dark, phone/tablet.
- Device tests on OnePlus CPH2573: originals return at the right time and open the right chat, whether they come back silently, twice-daily Morning/Evening delivery, behaviour after a restart / `TIME_SET` / `TIMEZONE_CHANGED`, 20+ notifications returning at once, battery behaviour over a day.
- Keep `APP_FEATURES.md`, `docs/settings-layout.md`, `docs/reset-all-protocol.md`, `docs/privacy.md`, `docs/android-notification-flow.md` aligned.

**Phase 2 is done when:** a rule ending brings back the original notifications and exactly one Notiflow notification, rule edits and deletions behave as in 2.2, and all device checks pass.

#### 2.8 Device test findings (OnePlus CPH2573, Android 16)

Scenarios seen while testing on the phone, what happened, and the outcome.

| # | Scenario | What happened | Outcome |
|---|---|---|---|
| 1 | Rule ends normally (e.g. WhatsApp rule ending 22:49) | Held originals came back about 1 minute after the end (`delivery = released`) | Works as designed |
| 2 | Timing of the Notiflow notification | Rule ending 22:57 → notification at 22:58:15 (end + 1 minute release + 15 s settle) | Works as designed |
| 3 | Message arrives during the rule's last minute (23:00:34 for a rule ending 23:00) | Still silenced, because rules work in whole minutes; held and returned at 23:01 | Works as designed |
| 4 | Window opened in Activity → Digest **while the rule was still running** | The earlier design deferred review until the rule ended | Updated: displayed events are marked read immediately; later arrivals remain eligible for a scheduled summary. |
| 5 | Rule **end time extended after** its notification was already posted (22:57 → 23:00) | New silenced items joined the old, already-notified window, so no new notification | **Fixed:** a window whose notification was handled is never reused or extended; a new window starts where the old one ended and gets its own notification |
| 6 | Notiflow swiped away from Recents before the rule ended | The notification listener kept running (process stayed alive); the missing notification was caused by scenario 5, not by the swipe | Works; keep checking on other phones with aggressive battery savers |
| 7 | Tapping the Notiflow notification | Opens Activity → Digest | Marks the event versions included in that summary reviewed. |
| 8 | `POST_NOTIFICATIONS` permission | Asked once on first open after the update; granted | Works as designed |
| 9 | "Catch-up digest" channel on OnePlus | Default importance, but OnePlus turns banners off for new channels, so the notification appears in the shade without a pop-up | Device setting; the user can enable banners in system notification settings |

Still to check on the device: behaviour after a restart/`TIME_SET`/`TIMEZONE_CHANGED`, twice-daily **Daily Catch-up Summary** delivery under Doze, 20+ notifications returning at once, whether returned originals alert again, and battery use over a day. (Note: finding #2 above recorded the earlier per-rule-end timing before the switch to twice-daily **Daily Catch-up Summary**.)

## 9. Decision — swipe to delete (v1.6.1)

**Decided with the product owner:**

- Swiping a card from left to right in the Activity log (All / Silenced / Allowed, phone and tablet) deletes it. A grouped card deletes every message in it. The details sheet has a matching "Delete" button.
- Deleting a message from the log **also removes it from its digest**. The digest card's count drops, and a card with nothing left disappears.
- The **Digest tab supports swipe-to-delete** too: swiping a digest card left to right deletes every message that window silenced, from both the digest and the log.
- The swipe background is a soft light red (`lightErrorContainer` `#FFDAD6` with dark-red text; dark mode `#5C2A26` with light-pink text) to match the theme's muted palette.
- No confirm dialog. The card goes at once and an info `AppToast` with "Undo" shows for 4 seconds. The native delete runs only when the toast closes without Undo (timeout, ×, or replaced); starting another delete replaces the previous toast, which commits it.

**Implementation notes:**

- Kotlin `NotiflowDatabase.deleteEvents(ids)` deletes the rows and any group-summary row of the same app within ±5 s that no longer has a real message next to it (otherwise the hidden summary would show up in the log).
- `deleteWindowEvents(windowIds)` deletes all of a window's events but keeps the `rule_windows` row, so a rule that is still running keeps using it.
- Both run `DigestNotifier.onReviewed`, which removes the end-of-rule notification if nothing it listed is left, and fire `onActivityUpdated`.
- Channel methods: `deleteActivityEvents` (`ids`: event id strings) and `deleteDigestWindows` (`ids`: window ids).
- The Activity screen keeps swiped ids in hidden sets until the reload after the delete, so a background refresh during the Undo period can't bring them back.

## 10. Decision — how the database is written

The listener that records notifications runs in Kotlin, even when the Flutter part of the app is closed. The `sqflite` package only works from Dart while the app is open, so it cannot record notifications in the background.

**Decided:** keep the agreed SQLite database, but have the Kotlin side write to it using Android's built-in SQLite, and let the Dart screens read it through the existing platform channel (as the Activity log does today). The database, 30-day retention and every other decision stay the same; only the `sqflite` package itself would not be needed.

**Status:** confirmed by the product owner (17 Nov 2026).
