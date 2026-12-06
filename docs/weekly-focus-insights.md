# Weekly Focus Insights

**Status:** Implemented; Android instrumentation tests require a connected device
or emulator.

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
  comparison includes the partial today, so explain that it may change before
  the day ends rather than implying the periods are equally complete.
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
- Expand Activity's Clear Log action to support one app, multiple selected
  apps, or all apps, with a confirmation explaining what remains.
- Do not add a deleted-message or notification-removal detection feature.

## Proposed user experience

The numbers below are illustrations, not sample data to ship.

### Dashboard

A compact **Weekly Insights** card summarizes the last seven days, for example
“42 recorded notifications silenced.” Tapping it opens the full report. Show a
helpful empty state rather than a misleading zero when collection has not
started or there are no recorded events.

### Insights screen

The dashboard card and report use the app's light/dark surfaces and typography.
The report uses the standard page header and theme toggle; system Back returns
to the Dashboard. On tablets, report content remains centered and width-limited.

1. **Period and summary:** “Last one week,” with separate cards for recorded
   notifications overall and how many were silenced. Recorded includes both
   allowed and silenced notifications; only apps Notiflow records are included.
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
   the seven calendar days immediately before that period. Label today as
   incomplete and explain that this week's total can still change. If either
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

## Existing integration points

- `lib/presentation/screens/dashboard_screen.dart`: existing Dashboard and
  Digest overview; proposed entry to Insights.
- `lib/presentation/screens/insights_screen.dart`: weekly report.
- `lib/presentation/screens/settings_screen.dart`: collection toggle and
  clear-counts control.
- `lib/presentation/screens/activity_screen.dart`: Activity filters, existing
  clear-all confirmation, swipe deletion, and Digest display.
- `lib/presentation/screens/main_navigation_shell.dart`: existing four-tab
  navigation and destination handling.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt`:
  SQLite events, rule windows, hourly aggregates, hashed active keys,
  collection coverage, deletion and 30-day pruning.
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
- Verify disabling and re-enabling collection preserves existing counts,
  excludes paused periods, and communicates incomplete comparisons.
