# Weekly Focus Insights

**Status:** Implemented (including the **Sunday Insights Summary** notification, `MainNavigationShell` deep-link, and Settings toggle); Kotlin unit tests (`:app:testDebugUnitTest`), Kotlin debug and Android-test compilation, `flutter analyze --no-fatal-infos` on modified Dart/test files (0 errors and 0 warnings; 21 info-level notices), and the full Flutter test suite (`flutter test --reporter expanded`: **318/318 passed**, with `com.notificationhandler/bridge` mocked in widget tests) pass. Android instrumentation execution (`NotiflowDatabaseTest`) and physical-device / emulator checks remain pending.

## Goal

Help people understand which apps generate recorded notifications and when
Notiflow silences them. Insights are calculated and stored on the device; no
notification content or statistics are sent to a server.

## Agreed direction

- Keep the four existing main navigation destinations. A Dashboard card opens
  a separate Insights view with normal Back navigation; Activity remains the
  chronological log.
- Show today and the previous six calendar days, with today labeled as partial.
  Compare that period with the seven calendar days immediately before it. The
  comparison includes the partial today, as indicated at the top of the
  report, rather than implying the periods are equally complete.
- Keep separate per-app, hourly aggregate counts for the last 30 days. Update
  them as events are recorded, not in an hourly or daily batch, so clearing
  the log cannot erase counts that have not yet been aggregated.
- Clearing notification details does not erase the Insights counts. **Settings → Backup & Data**
  provides a separate, clearly labeled **Clear Insights data** control.
- Start collecting Insights when the feature is installed; do not backfill
  from existing Activity records.
- Provide an Insights collection toggle in **Settings → Notifications & Behavior**, enabled by default. Turning it off
  stops collecting new counts; clearing saved counts remains a separate action.
  Show collection gaps so paused periods are not mistaken for zero activity.
- **Settings → Backup & Data → Reset All** also clears Insights, with an explicit confirmation.
  Insights counts can be included only when a user explicitly selects Insights
  during backup export and restore.
- Clear Log action in Activity supports one app, multiple selected
  apps, or all apps, with a confirmation explaining what remains.
- Do not add a deleted-message or notification-removal detection feature.
- **Sunday Insights Summary notification:** One optional weekly recap notification on **Sunday at 9:00 AM** local time when activity was recorded, using factual counts only and opening `InsightsScreen` directly on tap.

## Proposed user experience

The numbers below are illustrations, not sample data to ship.

### Dashboard

A compact **Weekly Insights** card summarizes the last seven days, for example
“42 recorded notifications silenced.” Tapping it opens the full report. Show a
helpful empty state rather than a misleading zero when collection has not
started or there are no recorded events.

### Insights screen

The dashboard card and report use the app's light/dark surfaces and typography.
The report uses the standard page header; system Back returns
to the Dashboard. On tablets, report content remains centered and width-limited.
The Recorded and Silenced summary counts animate from zero over 500 ms whenever
the report is opened; later updates animate from the displayed value. With
platform reduced motion or Appearance → Animations Off, they show the actual count immediately. Screen readers receive
the actual count during animation. Scrolling away and back keeps the summary
state and does not restart the count-up.

On first visibility during a visit, Daily activity bars grow in a left-to-right
stagger with each day's allowed and silenced portions growing together.
Busiest-app bars fill in a top-to-bottom stagger. Previous-week bars fill
together before the comparison message fades in. Each section settles within
600 ms; labels and totals stay visible. Missing comparison coverage and empty
data remain static. Scrolling away and back does not replay the effects;
reopening the report starts a new visit. Platform reduced motion or Appearance
→ Animations Off shows the final state
immediately. Quiet hours is the final report card.

1. **Period and summary:** Separate cards for recorded
   notifications overall and how many were silenced. Recorded uses a neutral
   stone background; Silenced uses the Dashboard's amber Intercepted color.
   Recorded includes both allowed and silenced notifications; only apps
   Notiflow records are included.
2. **Daily chart:** Seven bars, one per local day, showing recorded volume with
   silenced and allowed portions distinguished by labels as well as color.
   Include accessible textual values; when no activity is recorded, show an
   empty chart with day labels. The legend names the categories without totals.
3. **Busiest apps:** Rank apps by recorded notification count, showing name,
   count and a simple horizontal bar. Where available, use existing app icons.
   The initial report shows the five busiest apps.
4. **Quiet hours:** Show when the most recorded notifications were silenced,
   for example “Most silenced between 9 AM and 11 AM.” Do not claim to measure
   focus, productivity, interruptions actually experienced, or time saved.
5. **Week comparison:** Compare today plus the previous six calendar days with
   the seven calendar days immediately before that period. When coverage is
   sufficient, show labeled horizontal bars, their recorded totals, and a
   neutral indicator explicitly comparing recorded notifications with last
   week. The report labels today as incomplete. If either
   period has insufficient collection coverage (for example just after
   installation), show the coverage limitation instead of a misleading trend.

Keep the first version simple: no new bottom navigation destination, remote
analytics, charts of message content, score, or inferred productivity.

## Counting and storage

Store aggregate data independently of individual Activity records. A conceptual
bucket contains an app identifier, an hour, and counts for recorded
notifications split by silenced and allowed. Exact table schema and migration
are implementation details. App names and icons can use existing local app
metadata; handle uninstalled apps without losing their counts.

- Count only events Notiflow actually records; other apps and periods without
  notification access are not represented. Label totals as recorded
  notifications, not a complete count of all phone notifications or messages.
- Existing deduplication suppresses some repeats, and updates to a notification
  or conversation in a rule window may update an existing event rather than
  insert another. A notification can contain multiple messages. An event
  count therefore cannot promise an exact count of individual messages.
- An accepted notification is counted when first observed, using a local hash
  of its notification key to avoid counting updates to a still-active key.
  Clearing detailed logs or Insights totals retains this bounded state so an
  update to an already-counted notification is not counted again. Android
  notification removal normally releases the key; listener disconnects and
  reused or missing keys can affect counts. Notification keys and payloads are
  not guaranteed to identify individual messages.
- An accepted event and its aggregate change are persisted in one database
  transaction. Updates to a counted key retain its first-observed bucket and
  status rather than moving its count. A group summary followed by a matching
  individual notification is replaced by the individual count.
- Retain only the most recent 30 days of aggregate data and prune old buckets.
  The aggregate rows should be small, but actual storage depends on the number
  of active apps and hours; don't promise a specific size without measuring.
- Hours are stored as instants aligned to local hour boundaries at collection
  time; the report displays them in the current local time. Repeated hours on a
  daylight-saving transition remain distinct. After a time-zone change,
  historical buckets are interpreted in the current time zone; hourly
  aggregation can make boundary counts approximate.
- Begin collecting at feature installation; do not derive Insights totals from
  existing records. Record the collection start and show partial coverage
  honestly. Missing notification access or other collection gaps can also
  make figures incomplete.
- Clearing insights resets the stored totals and coverage state after explicit
  confirmation; future activity starts collecting again. It must not delete
  notification details or settings. Uninstalling or clearing app data removes
  local data according to Android behavior.
- Reset All deletes Insights counts as well as the data covered by that
  action; warn about this explicitly. `.notiflow` backups may optionally
  include Insights counts, but imported source-device coverage is not applied
  to the destination's local coverage state.
- Coverage tracks when the collection toggle is enabled, not notification
  listener reliability or permission availability. Missing access can affect
  counts, and the report cannot detect every collection gap.

## Clear Log flow

Replace the current clear-all-only confirmation with a flow that offers:

- **Select apps:** choose one or multiple apps that have recorded Activity,
  then confirm deletion of their recorded details.
- **All apps:** confirm deletion of all recorded Activity details.
- **Cancel:** leave data unchanged.

The confirmation should say that deleted notification details cannot be
restored, that relevant Digest entries may also disappear, and that Insights
counts remain. Preserve unrelated apps' entries when clearing a selection.
Keep existing History-only app deletion semantics clear and consistent: that
action targets History-source events, whereas this proposed Clear Log flow
targets Activity records for the selected apps.

The separate **Clear insights data** action requires its own confirmation,
explicitly stating that counts will be removed while Activity details remain.
If both controls are offered together, never make clearing one silently clear
the other.

### Sunday Insights Summary notification (implemented)

- **Toggle and dependency (`Settings → Notifications & Behavior → Weekly Insights`):**
  - **Sunday Insights Summary** (`ValueKey('toggle-weekly-insights-notify')`, native key `weekly_insights_notifications_enabled` in `notiflow_digest`, default `true`) sits below **Collect Insights** (`insights-collection`).
  - When **Collect Insights** is turned off, **Sunday Insights Summary** is disabled and dimmed (`AbsorbPointer` + `0.5` opacity), its subtitle instructs *"Turn on Collect Insights to receive weekly summaries."*, notification `7002` is cancelled, and the weekly alarm is cancelled/suppressed.
  - Shares `POST_NOTIFICATIONS` permission status with **Daily Catch-up Summary**: when **Daily Catch-up Summary** is off and **Collect Insights** + **Sunday Insights Summary** are on, **Sunday Insights Summary** shows `NEEDS PERMISSION` and **Allow Notiflow Notifications** (`ValueKey('settings-digest-allow')`) only while permission is missing. Neither summary toggle shows an `ALLOWED` badge; the **Notifications & Behavior** Hub row still shows its attention dot when either active summary lacks permission.
- **Schedule, period, and recovery:**
  - Fixed schedule: **Sunday at 9:00 AM** local time (`WEEKLY_INSIGHTS_DAY_OF_WEEK = Calendar.SUNDAY`, `WEEKLY_INSIGHTS_HOUR = 9`, `WEEKLY_INSIGHTS_MINUTE = 0`) using a one-shot inexact `AlarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)` (`ACTION_WEEKLY_INSIGHTS_ALARM`, request code `3` -> `DigestReceiver` -> `DigestNotifier.postScheduledWeeklyInsights`). Zero new manifest permissions (no `USE_EXACT_ALARM` / `SCHEDULE_EXACT_ALARM`).
  - Summary period (`DigestPlanner.mostRecentCompletedWeeklySlot`): `rangeStartMs` is local midnight 6 days before that Sunday (matching `InsightsScreen`'s 7-day window of that Sunday plus the previous 6 calendar days) and `rangeEndMs` is that Sunday `09:00:00.000` local time.
  - Duplicate-post & lateness guard (`DigestPlanner.shouldPostWeeklySlot`): persists `last_posted_insights_week_id` (`YYYY-MM-DD` of that Sunday) and skips slots older than 6 hours (`MAX_LATE_INSIGHTS_MS = 6 * 60 * 60_000L`).
  - `DigestBootReceiver` handles `BOOT_COMPLETED` / `MY_PACKAGE_REPLACED` (`postDueIfScheduled`) and `TIME_SET` / `TIMEZONE_CHANGED` (`rescheduleAll` only), and `NotificationHandlerListenerService.checkHeldAfterConnect()` + `AndroidNotificationBridge.init` keep alarms scheduled.
- **Channel, wording, and silent suppression:**
  - Android notification channel: `weekly_insights` (**Weekly insights**, `IMPORTANCE_DEFAULT`, notification ID `7002`, description *"One weekly summary on Sunday morning when activity was recorded."*).
  - Suppressed silently (no notification posted) if **Collect Insights** is off, **Sunday Insights Summary** is off, `POST_NOTIFICATIONS` is denied, or `totalRecorded <= 0` in the period (`NotiflowDatabase.getWeeklyInsightsSummary`).
  - Factual counts only (`DigestPlanner.weeklyInsightsText`) — no focus, productivity, or time-saved claims:
    - Title: `Weekly Insights`
    - Body: `<totalSilenced> silenced of <totalRecorded> recorded` (or `<totalRecorded> notifications recorded` when `totalSilenced == 0`), appending ` · <busiestAppName> was busiest` when a busiest app exists (resolved via `COALESCE(MAX(NULLIF(TRIM(app_name), '')), package_name)` so app display names are used rather than package IDs).
    - Lock-screen public version (`VISIBILITY_PRIVATE`): `Weekly Insights · <totalRecorded> recorded`.
- **Deep-linking to `InsightsScreen`:**
  - Tapping the notification fires `MainActivity` with `DigestNotifier.ACTION_OPEN_INSIGHTS` (request code `4`), setting the pending flag and invoking `"openInsights"` on `com.notificationhandler/bridge`.
  - `MainNavigationShell` checks `consumePendingInsightsOpen()` on startup and listens via `addOpenInsightsListener`, switching to the Dashboard tab and pushing `InsightsScreen` once (guarded by `_insightsOpen` so duplicate taps do not stack routes and startup What's New / Rate prompts stay suppressed while Insights is open; System Back returns to Dashboard).
- **Reset All:**
  - `DigestNotifier.reset` (called by `NativeScheduleStore.resetAllData`) removes `weekly_insights_notifications_enabled` and `last_posted_insights_week_id` from `notiflow_digest`, cancels notification `7002`, and cancels the weekly alarm (alongside wiping SQLite `insight_hours` and coverage state).

## Existing integration points

- `lib/presentation/screens/dashboard_screen.dart`: existing Dashboard and
  Digest overview; proposed entry to Insights.
- `lib/presentation/screens/insights_screen.dart`: weekly report.
- `lib/presentation/screens/settings_screen.dart`: collection toggle and
  clear-counts control.
- `lib/presentation/screens/activity_screen.dart`: Activity filters, existing
  clear-all confirmation, swipe deletion, and Digest display.
- `lib/presentation/screens/main_navigation_shell.dart`: existing four-tab
  navigation, destination handling, and `ACTION_OPEN_INSIGHTS` / `openInsights`
  deep-linking to `InsightsScreen`.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt`:
  SQLite events, rule windows, hourly aggregates, hashed active keys,
  collection coverage, `isInsightsCollectionEnabled`, `getWeeklyInsightsSummary`,
  deletion and 30-day pruning.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/DigestPlanner.kt`,
  `DigestNotifier.kt`, `MainActivity.kt`, and `android/app/src/main/AndroidManifest.xml`:
  Sunday 9:00 AM scheduling (`weekly_insights` channel, ID `7002`),
  boot/clock-change recovery, deep-link intent handling, and Reset All cleanup.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/NativeScheduleStore.kt`:
  recording, pruning, Activity/Digest queries and clearing operations.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/AndroidNotificationBridge.kt`
  and `lib/platform/android_notification_platform.dart`: native/Dart bridge
  for Activity operations.
- `docs/history-only.md` and `docs/catch-up-digest.md`: existing recording and
  Digest behavior that new controls must preserve.

## Verification before shipping

- Confirm the Dashboard link and Back navigation on phone and tablet, in light
  and dark themes, including empty and partial-data states.
- Verify totals, app ranking, hourly quiet periods and seven-day/previous-week
  boundaries against known events, including zero and incomplete periods.
- Verify duplicate updates, repeated messages, window changes and late events
  cannot inflate or silently corrupt aggregates; document unavoidable limits.
- Clear one app, multiple apps and all apps; verify only intended details and
  Digest entries are removed, while aggregate counts remain. Verify clearing
  Insights independently leaves the Activity log intact.
- Test clear-log/repost sequences, concurrent writes and deletion, transaction
  failures, migration, pruning, 30-day boundaries, time-zone/DST changes,
  reinstall/uninstall, and missing or uninstalled app metadata.
- Confirm Reset All removes Insights and warns about it; export/import does not
  include or silently restore Insights counts.
- Verify accessibility for charts and controls, on-device storage, no message
  content in aggregates, and no new network transmission.
- Verify **Sunday Insights Summary** toggle (`toggle-weekly-insights-notify`), Collect Insights gating, shared `POST_NOTIFICATIONS` permission UI, `ACTION_OPEN_INSIGHTS` deep-link to `InsightsScreen`, silent suppression at 0 recorded events, factual wording with app display names, 6-hour lateness / duplicate-week guards, `BOOT_COMPLETED` / `TIME_SET` / `TIMEZONE_CHANGED` recovery, and Reset All cleanup (unit tests in `DigestPlannerTest` and Flutter widget/deep-link tests in `new_screens_test.dart` pass with mocked native bridge calls, and `NotiflowDatabaseTest` compiles; instrumentation execution and physical-device notification/alarm/Intent checks remain pending).
