# Notiflow project audit

**Review complete · 29 December 2026 · Notiflow 1.6.11+21**

| Baseline | Scope |
| --- | --- |
| `main` · `b01804c3dad0de71942649368e68f3b185e8630c` | Flutter app, native Android services and widgets, tests, CI and documentation |
| Decision state | Findings are **Identified**, not approved work. No new [backlog](backlog.md) tickets or product changes. |

## Executive summary

**Protect user data first.** Choosing one copy of an app can affect another
copy in History, Apply Rules and Activity restore. These paths lose profile
identity at different points. Fixing just the displayed names would not fix
the underlying selection. Treat **AUD-DATA-001–003** as a single priority
for triage, but verify each operation independently. Also check the
notification-opening fallback (**AUD-ANDROID-002**). The same profile must
survive from the user's choice through to the final read, write or launch.

**Verify backup recovery before relying on it.** An in-memory SQLite model
showed a suppressed summary becoming visible after a fresh restore, and
a second import failing to reconnect an existing event to Digest. Separately,
the restore path can change live notifications before all selected data has
been written. Rolling back preferences cannot recreate a cancelled alert.

**For large histories, prioritize refreshing the data over tuning the search
delay.** In the synthetic 100,000-row check, decoding and copying rows took
179.6 ms, building the index and initial grouping took 58.0 ms, and a search
on the prepared index took 13.1 ms. These are local Dart measurements, not
phone timings. There is a separate latency risk before Android hides a
permanently blocked notification.

**For usability, start with the permission recovery button and weekday
picker.** One has a low-contrast color pairing. The other requires more
width than several supported layouts provide. Both can be checked objectively.

## Scope and evidence

| Reviewed area | Paths and scenarios examined |
| --- | --- |
| Entry and navigation | Startup routing, onboarding, permission loss/recovery, phone tabs, tablet rail, Settings detail routes, widget destinations and update/rating prompts |
| Apps and Rules | Dashboard, Add Apps, History management, categories, Dual profiles, Apply Rules and undo, App Details, Schedule Editor, temporary overrides and Overnight |
| Activity and summaries | All five tabs, filters, grouping, search, deletion, review state, VIP shortcuts and page, Insights, daily and weekly summaries |
| Android | Listener callbacks, scheduling and window caches, notification holds, reboot and clock changes, three launcher widgets, method channels and database queries |
| Local data and maintenance | Selective import/export, Reset All, retention, privacy copy, installed-app cache, shared UI patterns, representative regression tests and repository CI |

The initial branch and merged `main` have the same Git tree
(`463a528557451d023a81e76f208e65a59c994d2f`). The review compared the
source, product contracts and tests, then checked selected paths with
[synthetic data](#performance-evidence). It did **not** inspect a phone,
render previews, run an app test suite or verify external store listings.
The checks under each finding are proposed acceptance tests unless explicitly
recorded as performed. This is a review of the current implementation, not
a guarantee of complete coverage, platform behavior or regulatory compliance.

### How to read this register

- **Finding type:** Defect = behavior inconsistent with a contract or the
  user's selection. Risk = an adverse outcome depends on conditions not yet
  reproduced. Debt = maintenance or verification cost. Enhancement = a
  proposed product choice, not a bug.
- **Evidence:** Source = verified code path or constraint. Model = isolated
  calculation or synthetic data, not an end-to-end reproduction. Measured =
  timed local work. Confidence applies to the stated finding, not frequency.
- **Priority:** Critical = immediate release blocker. High = possible data
  loss, wrong delivery or a blocked core task. Medium = significant friction,
  reliability or maintenance cost. Low = polish or optional improvement.
  **Effort:** S = localized, M = multiple components, L = coordinated changes
  to data or platform behavior. Estimates are provisional.
- Source locations refer to the baseline above. `screens/` and `widgets/`
  are under [`lib/presentation/`](../lib/presentation/). `native/` is
  [`android/app/src/main/kotlin/com/notificationhandler/notification_handler/`](../android/app/src/main/kotlin/com/notificationhandler/notification_handler/).
  `repo` is [`schedule_repository.dart`](../lib/data/repositories/schedule_repository.dart).
  `DB` is [NotiflowDatabase.kt](../android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt).
  References to `APP_FEATURES.md` use the committed lines before the new
  audit index entry. Existing NF references indicate overlap, not approval.

## Priority dashboard

**44 findings** across 12 areas. The 12 original IDs are preserved. These
counts include risks, debt and optional enhancements, not just defects.

| Area | Critical | High | Medium | Low |
| --- | ---: | ---: | ---: | ---: |
| [Data integrity](#data-integrity) | 0 | 6 | 3 | 0 |
| [Privacy and retention](#privacy-and-retention) | 0 | 0 | 2 | 0 |
| [Android reliability](#android-reliability) | 0 | 3 | 2 | 0 |
| [Performance](#performance-and-scalability) | 0 | 2 | 3 | 0 |
| [Responsive design](#responsive-design-and-scaling) | 0 | 1 | 3 | 0 |
| [Accessibility](#accessibility) | 0 | 1 | 3 | 0 |
| [UI consistency](#ui-consistency) | 0 | 0 | 1 | 1 |
| [Navigation and UX](#navigation-and-ux) | 0 | 1 | 5 | 0 |
| [Feature improvements](#optional-feature-improvements) | 0 | 0 | 0 | 2 |
| [Architecture](#architecture-and-maintainability) | 0 | 1 | 1 | 0 |
| [Tests and CI](#tests-and-ci) | 0 | 0 | 1 | 0 |
| [Documentation](#documentation) | 0 | 0 | 0 | 2 |
| **Total** | **0** | **15** | **24** | **5** |

## Quick wins

1. Use matched foreground and background colors on the permission recovery
   action (**AUD-A11Y-001**).
2. Keep internal app identifiers out of Insights (**AUD-UI-001**).
3. Use text colors rather than outline colors for Settings hints
   (**AUD-A11Y-003**) and one clock convention within Activity (**AUD-UI-002**).
4. Correct the obsolete plain-JSON import instructions (**AUD-DOC-001**).

These are low-effort changes, not substitutes for the higher-impact data work.

## Findings

### Data integrity

#### AUD-DATA-001 — Deleting one app's History can delete its other profile's history

**In progress (NF-037) · High · M · Defect · High confidence · Source + SQLite model**

- **Trigger and impact:** The original and Dual copies both have History-only
  records. Confirming deletion from just one row can remove both sets.
- **Evidence:** [Dashboard](../lib/presentation/screens/dashboard_screen.dart#L1097)
  identifies the row by `appKey` at line 1307 but passes only the package at
  line 1113. The [bridge](../lib/platform/android_notification_platform.dart#L770)
  carries no profile. [The query](../android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt#L1225)
  filters by package and History flag, not `user_id`. With synthetic profiles
  0 and 10 the predicate selected both rows.
- **Recommendation:** Carry the selected profile through confirmation,
  Dart, the Android bridge and SQL. Retain the existing capture-source filter.
- **Status update (`project-audit`, [NF-037](backlog.md#nf-037-protect-dual-app-profile-identity-across-history-apply-rules-backup-and-open)):**
  Implemented `userId` propagation from Dashboard confirmation through
  `AndroidNotificationPlatform.deleteHistoryForApp`, `AndroidNotificationBridge`,
  `NativeScheduleStore`, and `NotiflowDatabase.deleteHistoryForApp` (`user_id = ?`).
  Added targeted Dart and Android DB tests; automated execution and device
  verification remain pending.
- **Verify:** Delete each copy independently. Confirm that the other copy,
  scheduled Activity, recording status and unrelated Digest items survive.
  Related: [NF-025](backlog.md#nf-025-dual-apps-separate-settings-and-clone-detection-sheet).

#### AUD-DATA-002 — Apply Rules can target the original instead of a Dual copy

**In progress (NF-037) · High · M · Defect · High confidence · Source**

- **Trigger and impact:** Choose only a managed clone. The selection can
  include both rows and apply a schedule to the primary profile instead.
- **Evidence:** [Bulk Apply](../lib/presentation/screens/bulk_apply_screen.dart#L117)
  includes managed profiles, but selection, row keys and targets use only
  package names at lines 176–185 and 608–628. [Repository lookup](../lib/data/repositories/schedule_repository.dart#L1322)
  defaults to user 0 in preview and application at lines 1350 and 1378.
- **Recommendation:** Carry `appKey` and `userId` through selection, preview,
  apply, results and undo. Distinguish copies by display name and profile.
- **Status update (`project-audit`, [NF-037](backlog.md#nf-037-protect-dual-app-profile-identity-across-history-apply-rules-backup-and-open)):**
  Added `userId`/`appKey` to `BulkApplyTarget`, profile-key parsing in
  `previewBulkApply` and `applyTemplatesToApps`, profile-keyed selection and
  `ValueKey`s in `BulkApplyScreen` (including detected unmanaged Dual clones),
  and profile subtitles in the wizard and result sheet. Added targeted tests;
  automated execution and device verification remain pending.
- **Verify:** Select original only, clone only and both. Check preview,
  saved schedules, History promotion and undo independently for each.

#### AUD-DATA-003 — Activity Replace can remove rows from a profile missing from the backup

**In progress (NF-037) · High · L · Defect · High confidence · Source + SQLite model**

- **Trigger and impact:** A backup has only primary-profile Allowed events.
  The destination has clone events of the same category inside the covered
  interval. Replace can delete the clone's rows without restoring them.
- **Evidence:** [Restore selection](../lib/presentation/widgets/selective_backup_dialogs.dart#L484)
  keys Activity by package. [Export ranges](../android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt#L669)
  group by package and category even though events carry a user ID. The
  [replacement query](../android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt#L798)
  selects by package and time, then checks categories, not profile.
  `repo:1983–2012` remaps incoming events and windows, not replacement
  ranges. In the synthetic case the deletion candidates included profiles
  0 and 10 for a range derived from profile 0 alone.
- **Recommendation:** Include the mapped destination profile in selection,
  review, ranges and deletion. Do not perform ambiguous destructive replacement
  for legacy ranges. Offer a non-destructive merge when scope cannot be proven.
- **Status update (`project-audit`, [NF-037](backlog.md#nf-037-protect-dual-app-profile-identity-across-history-apply-rules-backup-and-open)):**
  Exported `userId` on Activity `ranges`, mapped and validated `ranges` on
  import, keyed Activity selection/review by `activityProfileKey`, filtered
  native `restoreBackupSnapshot` deletion/restore by `(package_name, user_id)`,
  and restricted legacy backups lacking `userId` on `ranges` to non-destructive
  Merge. Added targeted Dart and Android DB tests; automated execution and
  device verification remain pending.
- **Verify:** Exercise both directions with overlapping timestamps, remapped
  Android users, unselected categories and an older backup.

#### AUD-DATA-004 — A suppressed group summary can reappear after restore

**In progress (NF-038) · High · M · Defect · High confidence · Source + SQLite model**

- **Trigger and impact:** Delete the last visible sibling of a group summary,
  then export Silenced and restore to an empty database. Previously hidden
  notification content can enter the file and become visible again.
- **Evidence:** `DB:1114–1123,1310–1315` hides a specific summary revision
  without deleting the row. `DB:645–695` exports by time and category, not
  visibility. `DB:890–914` restores the summary flag but not suppression.
  The [existing test](../android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/NotiflowDatabaseTest.kt#L174)
  checks reopening the same database, not a portable round trip.
- **Recommendation:** Exclude matching suppressed revisions from portable
  Activity data and its coverage ranges. Do not suppress genuinely newer versions.
- **Status update (`project-audit`, [NF-038](backlog.md#nf-038-improve-backup-and-preference-write-recoverability)):**
  Added the suppressed-summary revision filter to `NotiflowDatabase.getBackupSnapshot`
  so suppressed revisions are omitted from both exported `events` and `ranges`
  while newer revisions export normally. Added native test; execution pending.
- **Verify:** Delete, export, inspect the synthetic file, restore into an empty
  store and reopen. Check both an unchanged summary and a later update.

#### AUD-DATA-005 — Failed imports can already have changed live notifications

**In progress (NF-038) · High · L · Risk · High confidence in operation order · Source**

- **Trigger and impact:** Replace a timed mute with a permanent block, then
  fail the optional Activity or Insights write. A held notification may
  already have been cancelled or released despite the “Import failed” result.
- **Evidence:** `repo:2289–2335,2355–2371,2810–2814` persists and syncs
  before the optional native write. `native/AndroidNotificationBridge.kt:456–467`
  immediately reconciles holds. `native/NativeScheduleStore.kt:1354–1390`
  changes windows and invokes the controller. `screens/import_rules_screen.dart:957–960`
  does not distinguish rollback failure. This is separate from process death.
- **Recommendation:** Stage and validate selected data before activation.
  Reconcile once after commit and report partial recovery distinctly.
- **Status update (`project-audit`, [NF-038](backlog.md#nf-038-improve-backup-and-preference-write-recoverability)):**
  Reordered `_importSelectiveBackup` to commit optional native Activity/Insights
  data before persisting Flutter prefs or calling `_syncToNativeUnlocked()`,
  syncing native once after commit, and added `BackupRollbackException` surfaced
  distinctly in `ImportRulesScreen`. Added unit test; execution pending.
- **Verify:** Inject a failing optional write with an active hold. Assert no
  premature release/cancellation, correct restored settings and explicit
  feedback if rollback also fails.

#### AUD-DATA-006 — Overnight edits can be lost during an unrelated import

**In progress (NF-038) · High · M · Defect · High confidence · Source**

- **Trigger and impact:** Edit Overnight, then go straight to Backup & Data
  without returning to Dashboard. Export can use old times. Import with
  Settings unchecked can write them back and make an implicit clock choice explicit.
- **Evidence:** `screens/settings_screen.dart:497–528,784–790` owns a separate
  preference copy. `repo:869–885,1871–1879` uses cached fields. Import and
  rollback write all fields at `repo:2306–2312,2355–2365`. Dashboard and
  starting Overnight refresh them later, not before every export. NF-020, NF-024.
- **Recommendation:** Use one repository-owned settings write and update the
  screen from it. Write only selected settings and preserve absent keys.
- **Status update (`project-audit`, [NF-038](backlog.md#nf-038-improve-backup-and-preference-write-recoverability)):**
  Backed `SettingsScreen` Overnight times directly by `ScheduleRepository`,
  routed Overnight saves through `setOvernightTimes`, restricted import/rollback
  settings writes to `selection.importSettings`, and preserved absent preference
  keys. Added unit test; execution pending.
- **Verify:** Edit → export immediately, import only rules, then simulate a
  failed import. Restart after a device clock-format change and compare values.

#### AUD-DATA-007 — A second merge cannot restore a missing Digest association

**In progress (NF-038) · Medium · M · Defect · High confidence · Source + SQLite model**

- **Trigger and impact:** Export Silenced and Digest together. Import Silenced
  alone, then merge Digest from the same file. The event exists but the
  restored Digest window can stay empty and its read state can be lost.
- **Evidence:** `DB:87,837–869,878–914,1412–1416` uses a unique backup ID.
  The first insert has no window. The second uses `CONFLICT_IGNORE` instead
  of filling the missing relationship. Display requires a linked event.
- **Recommendation:** For a proven identity match, fill only missing links and
  compatible review metadata. Preserve newer local changes.
- **Status update (`project-audit`, [NF-038](backlog.md#nf-038-improve-backup-and-preference-write-recoverability)):**
  Updated `NotiflowDatabase.restoreBackupSnapshot` to reconnect an existing
  unlinked silenced event (`window_id IS NULL`) matching `backup_id`,
  `package_name`, and `user_id` on Digest merge without overwriting existing
  links or local review state. Added native test; execution pending.
- **Verify:** Compare both import orders and a third repeat against a combined
  import. Require one event, one linked window and the intended unread count.

#### AUD-DATA-008 — Category deletion and restoration can partially persist

**In progress (NF-038) · Medium · M · Risk · High confidence in write sequence · Source**

- **Trigger and impact:** A later preference operation fails while deleting a
  category or restoring defaults. The open list and the next launch can disagree.
- **Evidence:** `repo:575–626` writes definitions, assignments and, on reset,
  order separately before changing the in-memory list. `screens/settings_screen.dart:3013–3045`
  closes confirmation before awaiting the write without handling its failure.
- **Recommendation:** Coordinate the writes with rollback or one versioned
  record. Handle failure in Settings and retain a retry path.
- **Status update (`project-audit`, [NF-038](backlog.md#nf-038-improve-backup-and-preference-write-recoverability)):**
  Serialized `deleteAppCategory` and `restoreDefaultAppCategories` with
  `SharedPreferences` rollback on partial failure and added error toasts with
  **Retry** in `SettingsScreen`. Added unit test; execution pending.
- **Verify:** Fail each write in turn and reopen. Compare definitions, custom
  order, counts and manual assignments with the pre-action snapshot.

#### AUD-DATA-009 — Configuration writes can be acknowledged after a failed preference write

**In progress (NF-038) · Medium · M · Risk · High confidence in unchecked results · Source**

- **Trigger and impact:** A preference setter returns `false` rather than
  throwing. Runtime rules may be synced while restart loads older data.
- **Evidence:** `repo:2778–2814` checks the VIP record's boolean result but
  not those for managed apps, schedules, templates or overrides. Listener
  notification and native synchronization follow the unchecked writes.
- **Recommendation:** Check all outcomes consistently and separate failed
  persistence from failed native activation. Avoid exposing partial success.
- **Status update (`project-audit`, [NF-038](backlog.md#nf-038-improve-backup-and-preference-write-recoverability)):**
  Extracted `_writeConfigurationPrefsUnlocked` checking all 5 configuration
  preference writes with rollback before `notifyListeners()` and
  `_syncToNativeUnlocked()`, and checked boolean outcomes in settings setters.
  Added unit test; execution pending.
- **Verify:** Inject `false` and exceptions independently for each store.
  Compare UI, reloaded repository and native state after each outcome.

### Privacy and retention

#### AUD-PRIV-001 — Grant-time and backup explanations cover different data

**In progress (NF-046) · Medium · S · Risk · High confidence in copy difference · Source**

- **Trigger and impact:** Onboarding describes filtering and keeping data on
  the phone. A person may not anticipate locally recorded text or that VIP
  names and aliases travel with exports even without Activity selected.
- **Evidence:** `screens/onboarding_screen.dart:172–185,338–404` versus
  `widgets/selective_backup_dialogs.dart:285–290,321–325` and `repo:1857–1888`.
  The [checked-in policy](privacy-policy.html#L150) warns about provider
  storage but its included-items description predates these changes.
  [Policy scope](privacy.md#L5) explicitly targets 1.6.10. Related: NF-009, NF-011.
- **Recommendation:** Explain inspection versus recording before the grant.
  Align next-release policy copy with what is always exported, what is
  optional and what a chosen file provider controls.
- **Status update (`project-audit`, [NF-046](backlog.md#nf-046-align-privacy-copy-cache-widget-scheduleicons-across-count-bursts-and-expand-roomy-widget-text-scaling)):**
  Explained on-device inspection vs encrypted local recording before the
  Notification Access grant in `onboarding_screen.dart`, explicitly listed
  global VIP names and aliases and chosen file-provider handling in
  `selective_backup_dialogs.dart`, and added a next-release public policy
  alignment checklist to `docs/privacy.md`. UI/device verification remains
  pending.
- **Verify:** Compare first grant, reconnect, export with all options off and
  export with Activity on. This is not a legal or store-compliance conclusion.

#### AUD-PRIV-002 — Age cutoffs differ between Activity, Digest and cleanup

**In progress (NF-045) · Medium · M · Risk · High confidence in query scope · Source**

- **Trigger and impact:** In a long-lived idle process a row crosses 30 days
  without new events. It can disappear from Activity while Digest or the
  widget still counts it until cleanup runs.
- **Evidence:** `native/NativeScheduleStore.kt:713–717,833–844,1489–1502`
  prunes at initialization or on subsequent recording. `DB:1318–1321,1332–1342,1408–1428`
  applies an age filter to the Activity read but not to the other two.
  The [policy](privacy-policy.html#L145) already qualifies cleanup timing.
- **Recommendation:** Coordinate all read cutoffs and idle maintenance.
  Preserve held notification behavior and keep logical deletion distinct
  from filtering. Extend the existing [NF-016](backlog.md#nf-016-enforce-30-day-retention-when-no-new-events-arrive)
  discussion rather than creating a duplicate.
- **Status update (`project-audit`, [NF-045](backlog.md#nf-045-align-30-day-retention-cutoffs-explain-filtered-digest-results-and-lazily-build-history-app-cards)):**
  Applied the 30-day retention cutoff (`nowMs - RETENTION_MS`) consistently to
  `NotiflowDatabase.getDigestJson`, `widgetUnreadCount`, and
  `getDashboardMetrics`. Added targeted Android test
  (`NotiflowDatabaseTest.kt`); automated execution and device verification
  remain pending.
- **Verify:** Age a fixture across the cutoff with no new notifications and
  compare all three surfaces and stored rows before cleanup, after it and on restart.

### Android reliability

#### AUD-ANDROID-001 — A time-zone change can leave a live listener using the old release time

**In progress (NF-039) · High · M · Risk · Medium confidence · Source**

- **Trigger and impact:** The listener remains alive with a cached mute window,
  the time zone changes and the same app is still muted. New notifications
  can use an obsolete release time even after existing holds are reconciled.
- **Evidence:** [Clock-change receiver](../android/app/src/main/kotlin/com/notificationhandler/notification_handler/DigestNotifier.kt#L487)
  constructs another store. `native/NativeScheduleStore.kt:699–700,1394–1410`
  clears an instance cache and reuses windows by app/profile and timestamp,
  without checking which time zone produced them.
- **Recommendation:** Invalidate all active stores on a clock/zone change, or
  qualify cache validity with a shared time-zone generation.
- **Status update (`project-audit`, [NF-039](backlog.md#nf-039-harden-android-clock-change-caches-overdue-summary-alarms-and-listener-ordering)):**
  Qualified `NativeScheduleStore.windowCache` entries with time-zone ID, UTC
  offset, and a shared `clockGeneration` counter incremented via
  `NativeScheduleStore.invalidateWindowCaches()` on `ACTION_TIME_CHANGED`,
  `ACTION_TIMEZONE_CHANGED`, and `reconcileHeld`. Added targeted JVM test in
  `SilencedWindowTest.kt`; automated execution and device verification remain
  pending.
- **Verify:** Warm a 09:00–17:00 window in UTC, switch to UTC+2 at 10:00 UTC
  without restarting, and compare old and new holds with a fresh evaluation.

#### AUD-ANDROID-002 — Opening an older Dual notification loses its profile on fallback

**In progress (NF-037) · High · M · Risk · High confidence in identity loss · Source**

- **Trigger and impact:** Open a Dual entry after process death, eviction
  or cancellation of its exact Android action. The fallback can open the
  original account instead. The launch result depends on the device.
- **Evidence:** `screens/activity_screen.dart:2094–2099,3336–3339` and the
  [platform call](../lib/platform/android_notification_platform.dart#L598)
  pass a notification key and package only. `native/PendingIntentCache.kt:95–115`
  holds up to 200 entries in memory. On a miss,
  `native/AndroidNotificationBridge.kt:1006–1014,1025–1033` asks the current
  context for a package launch intent. Related: NF-023 and NF-025.
- **Recommendation:** Keep exact-open first. Carry profile identity through
  fallback and explain when a clone cannot be opened rather than guessing.
- **Status update (`project-audit`, [NF-037](backlog.md#nf-037-protect-dual-app-profile-identity-across-history-apply-rules-backup-and-open)):**
  Added `userId` to `DigestWindow`, `openNotification`, `openApp`, Activity
  detail **Open**, and Digest row taps. Native cache misses for `userId != 0`
  route through `DualAppDetector.launchPackageInProfile` without falling back
  to profile 0, and Flutter shows an informational toast when direct launch is
  unavailable. Added targeted Flutter test; automated execution and device
  verification remain pending.
- **Verify:** Cover both profiles from Activity and Digest with a valid,
  expired, evicted or missing action. No fallback should cross accounts.

#### AUD-ANDROID-003 — Rescheduling can replace an overdue summary alarm

**In progress (NF-039) · High · M · Risk · Medium confidence · Source**

- **Trigger and impact:** A 07:00 inexact alarm has not fired by 07:05.
  Another hold reschedules the same alarm for 19:00. Without a separate
  catch-up opportunity, the morning period can be missed. Weekly scheduling
  has the same distinction between the previous and next eligible slots.
- **Evidence:** `native/NativeScheduleStore.kt:1059–1062,1240,1395` and
  `native/AndroidNotificationBridge.kt:67` request rescheduling.
  `native/DigestNotifier.kt:139–186,402–416` reuses a pending intent per
  summary type. `native/DigestPlanner.kt:58–70,116–129` plans strictly
  future alarms separately from late eligibility. Listener reconnection
  checks due work first (`native/NotificationHandlerListenerService.kt:377–378`).
- **Recommendation:** Before replacing a delayed alarm, account for eligible
  unprocessed work. Avoid recalculating both schedules on unrelated holds.
- **Status update (`project-audit`, [NF-039](backlog.md#nf-039-harden-android-clock-change-caches-overdue-summary-alarms-and-listener-ordering)):**
  Removed unrelated `DigestNotifier.reschedule` calls from per-notification
  hold paths, and updated `rescheduleDailyDigest` and
  `rescheduleWeeklyInsights` to check `DigestPlanner.hasOverdueDailySlot` /
  `hasOverdueWeeklySlot` and dispatch eligible overdue work before scheduling
  the next future alarm. Added targeted JVM tests in `DigestPlannerTest.kt`;
  automated execution and device verification remain pending.
- **Verify:** With a fake clock and alarm registry, interleave a delayed
  callback with a hold, startup and reconnect. Require one eligible submission,
  no stale or duplicate summary and the correct next alarm.

#### AUD-ANDROID-004 — Removal can overtake Insights recording

**In progress (NF-039) · Medium · M · Risk · Medium confidence · Source**

- **Trigger and impact:** A notification disappears while its post is
  queued. Removal can clear nothing, then the worker records a stale active
  key. A later genuine notification reusing that key can be undercounted.
- **Evidence:** `native/NotificationHandlerListenerService.kt:33,259–271,309–321`
  queues posts but forgets non-snoozed keys immediately. `DB:503–509,540–543`
  ignores duplicate active keys. Synchronized database calls do not guarantee
  callback order. The [database test](../android/app/src/androidTest/kotlin/com/notificationhandler/notification_handler/NotiflowDatabaseTest.kt#L935)
  exercises sequential changes.
- **Recommendation:** Order post and removal bookkeeping on the same worker,
  preserving snooze exclusions and Reset All generation checks.
- **Status update (`project-audit`, [NF-039](backlog.md#nf-039-harden-android-clock-change-caches-overdue-summary-alarms-and-listener-ordering)):**
  Updated `NotificationHandlerListenerService.onNotificationRemoved` to run
  both `forgetInsightNotification` (when `reason != REASON_SNOOZED`) and
  `onHeldNotificationRemoved` (when `reason == REASON_APP_CANCEL` or
  `REASON_APP_CANCEL_ALL`) on the single-threaded listener worker under
  `NativeScheduleStore.resetLock` with `resetGeneration` validation.
  Automated execution and device verification remain pending.
- **Verify:** Pause the worker, post, remove, resume and post again with the
  same key. Count two occurrences, but only one for an update or snooze cycle.

#### AUD-ANDROID-005 — Summary state advances before submission succeeds

**In progress (NF-039) · Medium · M · Risk · High confidence in operation order · Source**

- **Trigger and impact:** A database read fails or permission changes just
  before posting. A daily or weekly slot can be consumed without submission;
  daily windows can even be recorded as shown.
- **Evidence:** `native/DigestNotifier.kt:209–227,239–255` saves slot IDs
  before querying and marks `DIGEST_SHOWN` before posting. Lines 384–389
  log a permission exception without returning a failure to the caller.
- **Recommendation:** Distinguish intentional skips, failed attempts and
  successful submission. Bound retries by slot and prevent duplicates.
  Android accepting a request does not establish that a user saw it.
- **Status update (`project-audit`, [NF-039](backlog.md#nf-039-harden-android-clock-change-caches-overdue-summary-alarms-and-listener-ordering)):**
  Changed `notifySafely`, `showDailySummary`, and `showWeeklyInsights` to
  return `Boolean`, moved `KEY_LAST_POSTED_*` and `DIGEST_SHOWN` updates until
  after submission succeeds (while keeping intentional skips distinct), and
  added bounded per-slot retry tracking via `DigestPlanner.evaluateSlotFailure`
  (`MAX_SLOT_RETRIES = 3`, cleared in `DigestNotifier.reset`). Added targeted
  JVM tests in `DigestPlannerTest.kt`; automated execution and device
  verification remain pending.
- **Verify:** Inject read failure, permission revocation and a normal success.
  Check stored state after retry, with summaries disabled and after restart.

### Performance and scalability

#### AUD-PERF-001 — A single update can reload the entire Activity and Digest twice

**In progress (NF-043) · High · L · Risk · High confidence in the work performed · Source + measured**

- **Trigger and impact:** Notification bursts with a long history. Dashboard
  and Activity can both fetch and decode complete histories even when hidden.
  A late-result guard protects displayed state but does not stop the work.
- **Evidence:** `screens/main_navigation_shell.dart:480–511,621–624,662`
  keeps both screens mounted. [Dashboard](../lib/presentation/screens/dashboard_screen.dart#L502)
  registers three update listeners and reduces full lists to counts at
  lines 599–610 and 737–749. [Activity](../lib/presentation/screens/activity_screen.dart#L713)
  fetches both again, then prepares display records and runs `_index.match('')`
  at lines 762–886. [Dart decoding](../lib/platform/android_notification_platform.dart#L656)
  happens before the caller's version guard. The 200 ms debounce covers
  typing, not event refresh.
- **Recommendation:** Fetch aggregate Dashboard metrics, coalesce refreshes
  with at most one in flight and one trailing refresh, and mark inactive tabs
  dirty. Profile before adding paging or incremental indexes.
- **Status update (`project-audit`, [NF-043](backlog.md#nf-043-reduce-redundant-activitydigest-refreshes-permanent-block-scanning-and-n1-digest-queries)):**
  Added native aggregate `getDashboardMetrics` (`NotiflowDatabase` /
  `AndroidNotificationBridge` / `AndroidNotificationPlatform`, falling back
  when unmocked in legacy tests), collapsed Dashboard's three activity
  listeners into one, marked hidden tabs dirty until activated/resumed,
  coalesced Dashboard and Activity refreshes to at most one in flight plus one
  trailing refresh, and avoided redundant reloads in `MainNavigationShell`
  Digest opens. Added targeted Flutter and Android tests
  (`batch7_performance_refresh_test.dart`, `NotiflowDatabaseTest.kt`);
  automated execution and profiling remain pending.
- **Verify:** Count bridge reads for a burst with Settings visible, then
  return to Activity. Compare frame times, memory and latest results against
  a full load, including unread pins, filters and version-safe deletion.

#### AUD-PERF-002 — Permanent blocks can repeat an eight-day scan before hiding a notification

**In progress (NF-043) · High · M · Risk · High confidence in operation count · Source**

- **Trigger and impact:** Repeated notifications for an always-blocked app.
  Each lookup can make 11,520 forward minute probes before Android is asked
  to hide the notification. This is not a measured delay or proof of an ANR.
- **Evidence:** The [listener](../android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotificationHandlerListenerService.kt#L210)
  calls `evaluateFast` under the reset lock before snoozing/cancelling.
  `native/NativeScheduleStore.kt:567–588,889–895,1403–1410,1460–1463`
  scans eight days, does not cache a null end and can repeat the lookup
  during recording. Related: NF-022 and NF-023.
- **Recommendation:** Short-circuit provably permanent cases or evaluate
  actual rule boundaries. Invalidate results on overrides, edits and clock
  changes. Preserve exceptions and Reset All synchronization.
- **Status update (`project-audit`, [NF-043](backlog.md#nf-043-reduce-redundant-activitydigest-refreshes-permanent-block-scanning-and-n1-digest-queries)):**
  Added 24×7 interval-coverage and allow-override overlap checks in
  `NativeScheduleEvaluator.findSilencedWindow` to short-circuit provably
  permanent blocks without minute scanning, updated `CachedWindow` in
  `NativeScheduleStore` to cache provably permanent `null` windows when no
  allow overrides exist, and invalidated shared window caches on Reset All.
  Added targeted JVM tests (`SilencedWindowTest.kt`); automated execution and
  latency measurement remain pending.
- **Verify:** Count evaluations and separately measure callback-to-hide
  latency for permanent, overlapping, overnight and temporary-allow cases.

#### AUD-PERF-003 — Digest issues one additional query per populated window

**In progress (NF-043) · Medium · M · Risk · High confidence in query count · Source + SQLite model**

- **Trigger and impact:** Even at the same event count, spreading messages
  across more rule windows adds cursor setup, sorting and serialization work
  to each full Digest load. This cost remains even with one Flutter request.
- **Evidence:** `DB:1407–1431` loads summary associations and windows, then
  queries events inside the window loop. For 500 eligible windows that is
  500 child queries. The model used the window index but still sorted rows;
  it did not show 500 full table scans.
- **Recommendation:** Compare a single ordered read grouped by window with
  bounded batches. Retain event ordering, per-profile summary links, review
  revisions and unread counts. Measure before adding another index.
- **Status update (`project-audit`, [NF-043](backlog.md#nf-043-reduce-redundant-activitydigest-refreshes-permanent-block-scanning-and-n1-digest-queries)):**
  Batched `NotiflowDatabase.getDigestJson` into 3 constant queries and
  `queryDigestWindows` into 2 constant queries using `LinkedHashMap` grouping,
  preserving ordering, per-profile IDs, unread counts, priority flags, and
  hidden summary versions. Added targeted Android test
  (`NotiflowDatabaseTest.kt`); automated execution and query timing remain
  pending.
- **Verify:** Hold event count constant across 1, 50 and 500 windows. Compare
  query count, elapsed time, peak memory and complete JSON results.

#### AUD-PERF-004 — Routine count updates repeat widget schedule and icon work

**In progress (NF-046) · Medium · M · Risk · High confidence in repeated work · Source**

- **Trigger and impact:** With overview widgets placed, sustained Activity
  changes can repeatedly recompute unchanged schedules and rebuild layouts.
  The 500 ms coalescing already limits bursts. Battery impact is unmeasured.
- **Evidence:** `native/NativeScheduleStore.kt:680–683,1489–1490` requests
  updates. `native/OverviewWidgets.kt:43–51,65–146,175–180` reads counts,
  rebuilds host sizes and, for large widgets, redraws up to three icons.
  `native/WidgetSchedule.kt:24–73` parses the schedule and tests boundaries.
- **Recommendation:** Measure count-only versus schedule updates. Reuse
  stable results only until the next boundary or relevant configuration,
  package, access, time-zone or reset change.
- **Status update (`project-audit`, [NF-046](backlog.md#nf-046-align-privacy-copy-cache-widget-scheduleicons-across-count-bursts-and-expand-roomy-widget-text-scaling)):**
  Added boundary-aware `WidgetScheduleCache` in `WidgetSchedule.kt` and bounded
  `lastUpdateTime`-verified icon caching in `OverviewWidgets.kt`, invalidating
  on schedule/mute boundaries, payload, reset generation, access, clock,
  time-zone, or widget-removal changes. Added targeted JVM test in
  `WidgetScheduleTest.kt`; automated execution and device verification remain
  pending.
- **Verify:** Count evaluations and icon draws during a burst, at midnight,
  on a rule transition and across Reset All. Reject stale published counts.

#### AUD-PERF-005 — The History app list creates every card up front

**In progress (NF-045) · Medium · M · Risk · High confidence in construction pattern · Source**

- **Trigger and impact:** A long Apps → History list builds offscreen cards
  too. This is separate from Activity log size: the cost grows with the
  number of tracked app profiles.
- **Evidence:** `screens/dashboard_screen.dart:1249–1325,2332–2364` puts
  the entire sorted collection in a `Column` within the outer scroll view.
  The outer phone list cannot lazily construct children inside that column.
  Compare `screens/vip_people_screen.dart:233–268` and its builder.
- **Recommendation:** If profiling confirms a material cost, use one lazy
  list or sliver with stable profile keys. Preserve the existing empty state.
- **Status update (`project-audit`, [NF-045](backlog.md#nf-045-align-30-day-retention-cutoffs-explain-filtered-digest-results-and-lazily-build-history-app-cards)):**
  Replaced the eager `Column` in Apps → History (`dashboard_screen.dart`) with
  a `CustomScrollView` + `SliverList.builder` keeping stable
  `history-app-${app.appKey}` keys and the existing empty state. Automated
  execution and profiling remain pending.
- **Verify:** Compare initial card builds, scroll behavior and selection
  after removing an offscreen profile with 10 versus 500 synthetic profiles.

### Responsive design and scaling

#### AUD-SCALE-001 — Seven weekday buttons cannot fit the recurrence pane

**In progress (NF-040) · High · M · Defect · High confidence · Layout arithmetic**

- **Trigger and impact:** A narrow phone or small tablet can put recurrence
  controls outside their allocated width.
- **Evidence:** [Schedule Editor](../lib/presentation/screens/schedule_editor_screen.dart#L1671)
  uses a single row of seven 42 dp controls (lines 1843–1851), requiring
  294 dp before spacing. Lines 1760–1783 leave at most 280 dp at 320 dp
  phone width and about 217 dp in the 5-of-12 timing pane at 600 dp.
- **Recommendation:** Choose the split by available pane width and wrap day
  controls when necessary. Announce full weekday names and selected state.
- **Status update (`project-audit`, [NF-040](backlog.md#nf-040-fix-permission-contrast-weekday-responsiveness-settings-hints-insights-names-activity-clock-and-import-docs)):**
  Raised the two-column split threshold to `760 dp`, wrapped weekday buttons
  via `LayoutBuilder`/`Wrap` when pane width or text scale is tight, and added
  full weekday `Semantics(button: true, selected: active, label: fullDayName)`.
  Added targeted Flutter test (`batch4_usability_accessibility_test.dart`);
  automated execution and device verification remain pending.
- **Verify:** Exercise 320, 360, 600, 720 and 800 dp widths at 1× and 2×
  text. All seven days must remain selectable without overflow.

#### AUD-SCALE-002 — A short tablet window can put Settings out of reach

**In progress (NF-041) · Medium · M · Risk · High confidence in layout constraint · Source**

- **Trigger and impact:** A split window or keyboard leaves a wide but
  shallow body. The bottom of the navigation rail can overflow with no way
  to scroll to its last destination.
- **Evidence:** `screens/main_navigation_shell.dart:477,514–603,833–881`
  switches at 600 dp width alone. The fixed emblem and gaps use 122 dp.
  Four sets of padding, icon and gap use another 192 dp **before labels**.
- **Recommendation:** Adapt to usable height as well as width. Collapse
  decorative spacing first, then allow scrolling while retaining labels,
  selected state and the phone navigation's reduced-motion behavior.
- **Status update (`project-audit`, [NF-041](backlog.md#nf-041-harden-app-details-mute-feedback-switch-touch-targets-tablet-rail-scrolling-and-selection-semantics)):**
  Wrapped the tablet navigation rail in a `LayoutBuilder` and
  `SingleChildScrollView` that collapses decorative spacing below `460 dp`
  height and scrolls vertically while preserving reduced-motion behavior and
  destination labels. Automated execution and device verification remain pending.
- **Verify:** At 800 × 600 dp with a 300 dp keyboard inset, reach all four
  destinations at 1× and 2× text, then dismiss the keyboard and resize.

#### AUD-SCALE-003 — App Details compresses the profile and mute controls too early

**In progress (NF-041) · Medium · M · Risk · High confidence in width constraint · Source**

- **Trigger and impact:** At the 600 dp split, the left pane has about
  217 dp before card padding. Similar long app names can become hard to
  distinguish and mute duration labels can shrink as text size increases.
- **Evidence:** `screens/app_details_screen.dart:259–332,377–405,497–611,1379–1389,1698–1734`
  combines a 52 dp icon, single-line name and switch in the smaller pane.
  Four equally allocated controls use `FittedBox` with `scaleDown`.
- **Recommendation:** Base the split on minimum usable pane content. Permit
  a second header line and wrap presets into a grid rather than shrinking text.
- **Status update (`project-audit`, [NF-041](backlog.md#nf-041-harden-app-details-mute-feedback-switch-touch-targets-tablet-rail-scrolling-and-selection-semantics)):**
  Raised the two-column threshold in `AppDetailsScreen` to `760 dp`, allowed
  2 lines for app names, and replaced `FittedBox(scaleDown)` mute pills with
  a responsive 4-column / 2×2 grid in `_AppQuickMutePresets`. Added targeted
  Flutter test (`batch5_ux_scale_accessibility_test.dart`); automated execution
  and device verification remain pending.
- **Verify:** Compare widths just below and above 600 dp, then 720 and
  800 dp with 2× text, long profile names, custom durations and active status.

#### AUD-SCALE-004 — Launcher controls cap text enlargement even on roomy hosts

**In progress (NF-046) · Medium · M · Risk · High confidence in scaling limits · Source**

- **Trigger and impact:** A user selecting 2× system text gets at most
  1.15× from the font preference for preset labels. Host-size scaling is
  separate. Fitting inside a fixed grid does not guarantee legibility.
- **Evidence:** `native/QuickMuteWidgetProvider.kt:251–257,280–285` and
  `native/OverviewControls.kt:28–34` use density-based sizes and clamp font
  scale. The [small caption](../android/app/src/main/res/layout/quick_mute_widget.xml#L104)
  uses 10 dp text in a 12 dp slot. The compact footprint is intentional.
- **Recommendation:** Use available height for larger type where possible,
  prioritizing duration and stop actions over secondary text. Preserve
  accessible action names and the existing launcher footprints.
- **Status update (`project-audit`, [NF-046](backlog.md#nf-046-align-privacy-copy-cache-widget-scheduleicons-across-count-bursts-and-expand-roomy-widget-text-scaling)):**
  Added room-aware `QuickMuteWidgetProvider.effectiveFontScale` and applied it
  in `QuickMuteWidgetProvider.kt` and `OverviewControls.kt` (along with API 31+
  caption slot scaling on roomy heights) so roomy hosts honor larger system
  text sizes without clipping on compact hosts. Added targeted Android test in
  `QuickMuteWidgetTest.kt`; automated execution and launcher verification
  remain pending.
- **Verify:** Compare minimum and roomy 3×1, 4×2 and 4×4 hosts at default
  and enlarged text, including countdown, disabled and setup states. Launcher
  rendering and TalkBack remain device questions.

### Accessibility

#### AUD-A11Y-001 — Permission recovery uses low-contrast text

**In progress (NF-040) · High · S · Defect · High confidence · Source + color calculation**

- **Trigger and impact:** The permission recovery screen is a necessary step
  for many users, but its main action and numbered steps are hard to read.
- **Evidence:** [Permission screen](../lib/presentation/screens/permission_screen.dart#L471)
  uses white on `primaryTeal` and, at lines 549–560, `primaryTeal` on
  `primaryContainer`. [Theme aliases](../lib/presentation/theme/app_theme.dart#L83)
  at lines 83–86, 112 and 129 resolve to white on `#FCBC76` and `#FCBC76`
  on `#DDA15E`. Their calculated sRGB contrast ratios are **1.67:1** and
  **1.35:1** respectively, not screenshot measurements.
- **Recommendation:** Use the active theme's paired primary/on-primary and
  container/on-container colors. Let the button label wrap beside its icon.
- **Status update (`project-audit`, [NF-040](backlog.md#nf-040-fix-permission-contrast-weekday-responsiveness-settings-hints-insights-names-activity-clock-and-import-docs)):**
  Updated `PermissionScreen` buttons, footer caption, and numbered reconnection
  steps to use active `Theme.of(context).colorScheme` paired tokens with
  wrapping `Flexible` button labels. Added targeted Flutter test
  (`batch4_usability_accessibility_test.dart`); automated execution and device
  verification remain pending.
- **Verify:** Check the resolved foreground/background pairs against 4.5:1
  for normal text in both themes and exercise the action at 2× text.

#### AUD-A11Y-002 — The shared switch exposes a small standalone tap area

**In progress (NF-041) · Medium · M · Risk · High confidence in component bounds · Source**

- **Trigger and impact:** Tapping just above or below a switch can miss it.
  A focused switch may also lack context when its label is a separate sibling.
- **Evidence:** [StitchSwitch](../lib/presentation/widgets/stitch_switch.dart#L39)
  exposes toggled state but its gesture area follows a 48 × 28 dp control.
  `screens/settings_screen.dart:3978–4024` places it beside text. Contrast
  `screens/vip_people_screen.dart:353–357`, which names the action explicitly.
  Parent hit testing and semantics must be checked per use.
- **Recommendation:** Keep the visual track but give it at least 48 dp of
  interactive height and a single labeled toggle action, not two competing taps.
- **Status update (`project-audit`, [NF-041](backlog.md#nf-041-harden-app-details-mute-feedback-switch-touch-targets-tablet-rail-scrolling-and-selection-semantics)):**
  Expanded `StitchSwitch` interactive hit area to `48 × 48 dp` around the
  existing `48 × 28 dp` visual track, added optional `semanticsLabel`, and
  labeled the App Details switch. Added targeted Flutter test
  (`batch5_ux_scale_accessibility_test.dart`); automated execution and device
  verification remain pending.
- **Verify:** Assert hit bounds, accessible name, enabled and toggled state
  in Settings, Apps and App Details. A tap must change the value exactly once.

#### AUD-A11Y-003 — Settings hints use border colors for small text

**In progress (NF-040) · Medium · S · Defect · High confidence · Source + color calculation**

- **Trigger and impact:** Saved Rules and App Categories instructions are
  harder to read, particularly on a dark phone background.
- **Evidence:** `screens/settings_screen.dart:2464–2469,2870–2877,5044–5047`
  applies `outline` to 11.5 dp text. Dark `#4A584E` on `#101412` gives
  **2.47:1**; light `#82756A` on `#FEF8F6` gives **4.25:1**.
- **Recommendation:** Use the existing secondary text colors instead.
  `#A7B2A9` and `#50453B` provide **8.48:1** and **8.85:1** respectively
  against those backgrounds.
- **Status update (`project-audit`, [NF-040](backlog.md#nf-040-fix-permission-contrast-weekday-responsiveness-settings-hints-insights-names-activity-clock-and-import-docs)):**
  Switched Saved Rules hint, App Categories hint, and Settings footer captions
  in `settings_screen.dart` from `p.outline` to `p.textMuted`. Automated
  execution and device verification remain pending.
- **Verify:** Resolve the actual background and text pair for each theme and
  pane. Require 4.5:1 for these normal-size hints and no clipping at 2×.

#### AUD-A11Y-004 — Selected navigation and destructive scope rely on visual styling

**In progress (NF-041) · Medium · M · Risk · High confidence in missing explicit state · Source**

- **Trigger and impact:** Activity's active filter determines which records
  Clear Log targets. Users navigating by spoken feedback may hear labels and
  counts without knowing which filter or tablet destination is selected.
- **Evidence:** `screens/activity_screen.dart:1097–1106,2734–2768,3932–3992`
  styles selection on custom gestures. `screens/main_navigation_shell.dart:833–881`
  does likewise for the rail, unlike the phone's `Semantics` at lines 933–952.
  The confirmation still describes the scope; no actual TalkBack output was recorded.
- **Recommendation:** Supply selected state, control role and meaningful
  labels across both layouts, with touch padding around small pills.
- **Status update (`project-audit`, [NF-041](backlog.md#nf-041-harden-app-details-mute-feedback-switch-touch-targets-tablet-rail-scrolling-and-selection-semantics)):**
  Added explicit `Semantics(button: true, selected: ..., label: ...)` across
  `_TabletNavRailItem` and both phone and tablet Activity filter pills with
  vertical touch padding. Automated execution and device verification remain
  pending.
- **Verify:** Inspect the semantics tree for exactly one selected destination
  and filter. Change filter with search active and compare the announced scope
  with the confirmation, cancelling without deleting anything.

### UI consistency

#### AUD-UI-001 — Insights can display internal app identifiers

**In progress (NF-040) · Medium · S · Defect · High confidence · Source**

- **Trigger and impact:** A missing display name in the last bucket can
  overwrite a valid earlier name in Busiest apps.
- **Evidence:** [Insights](../lib/presentation/screens/insights_screen.dart#L139)
  falls back to the package and renders the stored value at lines 328–334.
  [Activity](../lib/presentation/screens/activity_screen.dart#L772) rejects
  empty and identifier-valued labels. This is also noted in the
  [component inventory](ui-component-inventory.md#known-differences-and-verification-gaps).
- **Recommendation:** Reuse a common display-name resolver and keep the
  last valid name. Otherwise use “App name unavailable”.
- **Status update (`project-audit`, [NF-040](backlog.md#nf-040-fix-permission-contrast-weekday-responsiveness-settings-hints-insights-names-activity-clock-and-import-docs)):**
  Updated `InsightsScreen` Busiest apps aggregation to reject blank/whitespace
  and package-identifier labels, preserve the last valid display name, and fall
  back to `App name unavailable`. Added targeted Flutter test
  (`batch4_usability_accessibility_test.dart`); automated execution and device
  verification remain pending.
- **Verify:** Feed valid, blank, whitespace and identifier-valued labels in
  both orders. Totals must remain unchanged.

#### AUD-UI-002 — Activity changes clock convention when opening details

**In progress (NF-040) · Low · S · Defect · High confidence · Source**

- **Trigger and impact:** With 24-hour time enabled a row can read `14:30`
  while details for the same event say `02:30:00 PM`.
- **Evidence:** `screens/activity_screen.dart:671–710,816–817,2020–2022`
  respects the repository preference in the row and Digest range but always
  constructs a 12-hour value in the detail formatter.
- **Recommendation:** Share one in-app formatter with optional seconds.
  Leave the [widget's device-clock convention](quick-mute-widget.md#L53) separate.
- **Status update (`project-audit`, [NF-040](backlog.md#nf-040-fix-permission-contrast-weekday-responsiveness-settings-hints-insights-names-activity-clock-and-import-docs)):**
  Added optional `includeSeconds` to `ActivityScreen._formatClock` and reused
  it in `_formatFullDateTime`. Automated execution and device verification
  remain pending.
- **Verify:** Compare rows, details and ranges at midnight, noon and 14:30
  in both formats, including a cross-midnight range.

### Navigation and UX

#### AUD-UX-001 — Reconnecting access can stack a second navigation shell

**In progress (NF-040) · Medium · M · Defect · High confidence · Source**

- **Trigger and impact:** From Dashboard, reconnect Notification Access.
  Recovery can leave the original Dashboard below a new shell with another
  set of listeners and startup checks.
- **Evidence:** [Dashboard](../lib/presentation/screens/dashboard_screen.dart#L1892)
  pushes the permission page. [Permission recovery](../lib/presentation/screens/permission_screen.dart#L67)
  replaces only the top route with a new shell. The [cold-start route](../lib/main.dart#L114)
  needs different behavior because no shell is present yet.
- **Recommendation:** Return success to an existing shell, and create one
  only when recovering from startup.
- **Status update (`project-audit`, [NF-040](backlog.md#nf-040-fix-permission-contrast-weekday-responsiveness-settings-hints-insights-names-activity-clock-and-import-docs)):**
  Changed `PermissionScreen._checkPermission` to use
  `pushAndRemoveUntil(..., (route) => false)` so restoring access clears any
  previous shell route and leaves a single `MainNavigationShell` mounted.
  Automated execution and device verification remain pending.
- **Verify:** Test both entry points and system Back. Count mounted shells
  including offstage routes and confirm a single restoration notice.

#### AUD-UX-002 — App Details confirms a mute before Android accepts it

**In progress (NF-041) · High · M · Defect · High confidence · Source**

- **Trigger and impact:** Tap a temporary mute or clear it while persistence
  or native synchronization fails. The immediate success message can lead
  someone to rely on quiet time that is not active, or the reverse.
- **Evidence:** `screens/app_details_screen.dart:500–525,534–557,567–611`
  starts asynchronous work and immediately shows success. `repo:1490–1526,2778–2815`
  awaits storage and can throw a native sync error. Compare the pending and
  failure handling in `widgets/quick_mute_card.dart:280–323`.
- **Recommendation:** Await the change, prevent competing taps and confirm
  only the applied state. Distinguish unsaved changes from saved changes
  awaiting activation. Checking persistence results also needs AUD-DATA-009.
- **Status update (`project-audit`, [NF-041](backlog.md#nf-041-harden-app-details-mute-feedback-switch-touch-targets-tablet-rail-scrolling-and-selection-semantics)):**
  Replaced fire-and-forget override calls in `AppDetailsScreen` with
  `_AppQuickMutePresets` (and guarded `_showCustomMuteDialog`) to await
  persistence/sync, disable competing taps while updating, and show an error
  toast on failure. Added targeted Flutter test
  (`batch5_ux_scale_accessibility_test.dart`); automated execution and device
  verification remain pending.
- **Verify:** Delay, reject and retry both mute and clear. Assert no premature
  success, no duplicate request and agreement with effective native state.

#### AUD-UX-003 — A widget tap can change a hidden tab or show a filtered Digest

**In progress (NF-045) · Medium · M · Risk · Medium confidence · Source**

- **Trigger and impact:** Tap an overview widget while a Settings subpage
  covers the shell, or after leaving Activity with a nonmatching search.
  The requested destination may stay behind the current route or look empty
  despite a nonzero widget count.
- **Evidence:** `native/MainActivity.kt:42–66` forwards the destination.
  `screens/main_navigation_shell.dart:284–308,358–382` switches tabs without
  checking the covering route and unfocuses rather than clears search.
  `screens/activity_screen.dart:624–628,2961–2970` preserves that scope.
  Tab refresh plus immediate and post-frame Digest selection can also start
  three loads on a warm switch. The [existing test](../test/presentation/new_screens_test.dart#L5310)
  covers straightforward startup and warm navigation.
- **Recommendation:** Deliver the destination once when safe, without
  discarding unsaved edits. Explain retained filters and offer a way to see
  all results. Keep ordinary tab switching and its saved search unchanged.
- **Status update (`project-audit`, [NF-045](backlog.md#nf-045-align-30-day-retention-cutoffs-explain-filtered-digest-results-and-lazily-build-history-app-cards)):**
  Eliminated redundant Digest reloads on warm switches (NF-043) and updated
  `ActivityScreen._buildDigestList` empty state to explain when retained search
  or filters hide Digest groups with a one-tap **Show all Digest** action.
  Automated execution and device verification remain pending.
- **Verify:** Exercise cold launch, warm tap, open editor, cancellation and
  a nonmatching query. Check destination, one refresh and unchanged read state.

#### AUD-UX-004 — A failed app scan can look like an empty app list

**In progress (NF-044) · Medium · M · Risk · High confidence in failure path · Source**

- **Trigger and impact:** Initial app discovery fails and there is no package
  change sequence. Reopening Add Apps or Apply Rules can keep showing no
  matches even after the platform recovers.
- **Evidence:** [Platform discovery](../lib/platform/android_notification_platform.dart#L191)
  can return an empty list or null on failure (lines 191–208, 250–267).
  [InstalledAppsCache](../lib/data/services/installed_apps_cache.dart#L45)
  retains the completed load, marks it loaded and returns early without a
  sequence at lines 71–79. `screens/bulk_apply_screen.dart:586–593` then
  shows the empty state. A clone-specific retry is not a general rescan.
- **Recommendation:** Distinguish unavailable from successfully empty,
  retain a last good list and allow retry. Use a bounded full rescan when
  incremental tracking is unavailable.
- **Status update (`project-audit`, [NF-044](backlog.md#nf-044-harden-app-discovery-retries-dormant-vault-activation-and-reset-all-coordination)):**
  Tracked `lastLoadFailed` separately from `isLoaded` in `InstalledAppsCache`,
  retained the last good app list on refresh failure, allowed `ensureLoaded`
  and `refreshChanges` to retry after failure, and added a bounded 30-second
  rescan when sequence tracking is unavailable. Added targeted Flutter test
  (`batch8_ux_resilience_test.dart`); automated execution and device
  verification remain pending.
- **Verify:** Fail initial discovery, recover without restarting, then fail
  a refresh after success. Compare empty search, permission error and retry.

#### AUD-UX-005 — Parked rules can stay inactive after the app is installed

**In progress (NF-044) · Medium · M · Risk · High confidence in activation paths · Source**

- **Trigger and impact:** Install an app while Notiflow is backgrounded,
  or restore a parked app to a phone where it is already installed. Rules
  can remain excluded from native activation until another startup.
- **Evidence:** `screens/settings_screen.dart:3178–3182` promises automatic
  application. `repo:2076–2089,2823–2829` can retain an incoming dormant flag
  and excludes dormant apps from native sync. Activation runs during startup
  (`repo:843–854,2398–2429`). `screens/main_navigation_shell.dart:119–144`
  refreshes installation status on resume, not dormant rules.
- **Recommendation:** Reconcile after successful discovery, restore and
  relevant package changes. Confirm the specific profile, not just the
  package, and distinguish unavailable discovery from a missing app.
- **Status update (`project-audit`, [NF-044](backlog.md#nf-044-harden-app-discovery-retries-dormant-vault-activation-and-reset-all-coordination)):**
  Cleared stale `isDormantVault` flags for installed apps during import, made
  `ScheduleRepository.checkAndActivateDormantApps` profile-aware using
  `appKey`, and invoked dormant reconciliation on resume in
  `MainNavigationShell` after successful app discovery. Added targeted Flutter
  test (`batch8_ux_resilience_test.dart`); automated execution and device
  verification remain pending.
- **Verify:** Import a previously parked app already present, install while
  backgrounded and test an absent Dual copy. Activate only eligible rules once.

#### AUD-UX-006 — Reset All can overlap a backup action and dismiss another route

**In progress (NF-044) · Medium · M · Risk · Medium confidence · Source**

- **Trigger and impact:** Confirm Reset All, then start import or export
  during a slow reset. The operations can overlap and the completion pop on
  a phone can dismiss a newer dialog instead of the originating page.
- **Evidence:** `screens/settings_screen.dart:842–854,890–898,3052–3121`
  closes confirmation before resetting and checks `canPop`, not route identity.
  Backup callbacks are not gated by reset. Lines 782–793 guard only repeat
  imports. `screens/import_rules_screen.dart:487–504` also pops for progress.
- **Recommendation:** Coordinate mutually exclusive data operations and
  dismiss only the route each operation owns. Keep partial-reset warnings.
- **Status update (`project-audit`, [NF-044](backlog.md#nf-044-harden-app-discovery-retries-dormant-vault-activation-and-reset-all-coordination)):**
  Added a shared `_isDataOperationBusy` guard across Reset All, Export, and
  Import in `SettingsScreen`, and checked `originRoute.isCurrent` before
  popping after Reset All completes. Automated execution and device
  verification remain pending.
- **Verify:** Hold each operation open, start another, navigate Back, cancel
  and retry after failure. No unrelated route should close or stale data return.

### Optional feature improvements

These are product choices. Neither implies a change to matching or deletion
rules without a separate decision.

#### AUD-FEAT-001 — Warn when two VIPs share a matching name

**In progress (NF-047) · Low · M · Enhancement · High confidence in possible overlap · Source**

- **Trigger and impact:** Two people share an alias. Activity opens the first
  matching entry, although a different enabled entry could allow the sender.
  Disabling one may not have the effect the user expects.
- **Evidence:** `repo:298–308,2206–2219` saves and merges by ID. The
  [VIP model](../lib/domain/models/global_vip.dart#L15) trims and ignores
  case. `screens/activity_screen.dart:1678–1683` returns the first match.
- **Recommendation:** Offer a nonblocking conflict notice with a way to
  review matches. Do not silently merge distinct people or change delivery.
- **Status update (`project-audit`, [NF-047](backlog.md#nf-047-add-non-blocking-vip-duplicate-name-warning-and-category-manual-assignment-impact-counts)):**
  Added `findOverlappingVips` in `global_vip.dart` and a live non-blocking
  overlap notice (`ValueKey('global-vip-overlap-warning')`) in
  `global_vip_sheet.dart` listing matching entries (including disabled ones)
  without blocking Save or merging entries. Added targeted Flutter tests in
  `batch11_vip_overlap_and_category_impact_test.dart`; automated execution and
  device verification remain pending.
- **Verify:** Cover name-to-alias and alias-to-alias overlaps, case, spaces,
  disabled entries, imports and edits to the same entry. Cancel without writes.

#### AUD-FEAT-002 — Show the impact of deleting or resetting categories

**In progress (NF-047) · Low · S · Enhancement · High confidence in current copy · Source**

- **Trigger and impact:** The confirmation describes fallback behavior but
  gives no indication of how many manual assignments will be removed.
- **Evidence:** `screens/settings_screen.dart:3013–3045` uses generic copy.
  `repo:353–368,470–482,575–626` distinguishes installed app counts from
  manual assignments. Those numbers are not interchangeable.
- **Recommendation:** Show the number of affected manual assignments in the
  existing confirmation, not a new step. Use display names if listing apps.
- **Status update (`project-audit`, [NF-047](backlog.md#nf-047-add-non-blocking-vip-duplicate-name-warning-and-category-manual-assignment-impact-counts)):**
  Added `manualAssignmentCountForCategory` and
  `manualAssignmentCountRemovedOnRestoreDefaults` on `ScheduleRepository` and
  surfaced the exact affected manual assignment count in the existing Delete
  Category and Restore Default Categories dialogs in `settings_screen.dart`.
  Added targeted Flutter tests in
  `batch11_vip_overlap_and_category_impact_test.dart`; automated execution and
  device verification remain pending.
- **Verify:** Compare zero, one and many assignments, including inferred
  categories and uninstalled apps. Cancel retains the original assignments.

### Architecture and maintainability

#### AUD-TECH-001 — One malformed preference can prevent the app from opening

**In progress (NF-042) · High · M · Risk · High confidence in startup path · Source**

- **Trigger and impact:** Damaged category or VIP data can stop initialization
  before any Flutter recovery screen, including access to backup import.
- **Evidence:** [Startup](../lib/main.dart#L98) awaits repository initialization
  before `runApp`. `repo:653–670,698–711,785–806` can throw on invalid data.
  Sort preferences have a separate fallback at lines 675–695. The [VIP test](../test/data/global_vip_repository_test.dart#L103)
  correctly requires malformed state not to be overwritten.
- **Recommendation:** Preserve original data and surface a recoverable
  startup state with retry and controlled restore. Do not silently replace
  VIPs or rules with defaults or sync an empty configuration.
- **Status update (`project-audit`, [NF-042](backlog.md#nf-042-add-startup-recovery-screen-ci-native-jvm-test-gate-and-accurate-native-timing-wording)):**
  Added `StartupRecoveryScreen` and `resolveStartupHome` in `lib/main.dart` to
  catch malformed preference initialization errors without overwriting stored
  data, logging private values, or syncing an empty configuration to native.
  Added targeted Flutter test (`startup_recovery_test.dart`); automated
  execution and device verification remain pending.
- **Verify:** Corrupt one synthetic record at a time. Check recovery without
  losing healthy records, logging private values or changing active rules.

#### AUD-TECH-002 — Settings and Activity mix independent responsibilities

**Identified · Medium · L · Debt · High confidence · Source**

- **Trigger and impact:** A settings change can require tracing screen fields,
  preferences, repository state and native writes. The Overnight discrepancy
  in AUD-DATA-006 is an example. Activity similarly combines refresh, search,
  version-aware deletion and two filter presentations.
- **Evidence:** `screens/settings_screen.dart:497–570,762–900,2663–3045`
  mixes persistence, portability, reset and category editing.
  `screens/activity_screen.dart:366–419,713–886,1097–1113,2734–2768,3932–3992`
  spans data loading, action scope and duplicated control behavior.
  [VIP People](../lib/presentation/screens/vip_people_screen.dart#L87) and
  the [shared search header](../lib/presentation/widgets/animated_search_header.dart#L57)
  offer existing extraction patterns.
- **Recommendation:** Extract by responsibility as related fixes land:
  one settings owner, one Activity refresh coordinator and shared control
  semantics with layout variants. Avoid a simultaneous screen rewrite.
- **Verify:** Preserve route state, cancellation, search and scoped deletion
  with focused tests at each boundary. Assert one listener and write per action.

### Tests and CI

#### AUD-TEST-001 — PR automation does not exercise native rule tests

**In progress (NF-042) · Medium · M · Debt · High confidence · Source**

- **Trigger and impact:** An Android behavior regression can compile and
  pass the Flutter checks while breaking native schedule handling.
- **Evidence:** The [workflow](../.github/workflows/build-apk.yml#L37)
  runs Flutter tests and a debug build on PRs. Neither invokes native JVM
  tests or compiles the instrumentation test source set. The [test protocol](test-protocol.md)
  already describes targeted native selectors.
- **Recommendation:** Add affected JVM selectors and Android-test compilation
  to the proposed PR gate. Keep emulator/device verification separate.
- **Status update (`project-audit`, [NF-042](backlog.md#nf-042-add-startup-recovery-screen-ci-native-jvm-test-gate-and-accurate-native-timing-wording)):**
  Added `./gradlew :app:testDebugUnitTest :app:compileDebugAndroidTestKotlin --no-daemon`
  to `.github/workflows/build-apk.yml` (no release signing required). Live CI
  run verification remains pending.
- **Verify:** Check the job reports a selected native test count, fails on
  a failing fixture and does not require release signing for PRs.

### Documentation

#### AUD-DOC-001 — The app guide still recommends pasting plain JSON

**In progress (NF-040) · Low · S · Defect · High confidence · Source**

- **Trigger and impact:** Following the tablet import instructions leads
  users to provide a format the app rejects.
- **Evidence:** `APP_FEATURES.md:79,104,237` contradict one another.
  [The import UI](../lib/presentation/screens/import_rules_screen.dart#L437)
  says “Or Paste Encoded Backup” and the [backup contract](selective-backup.md#L9)
  rejects plain JSON.
- **Recommendation:** Align both obsolete instructions with the encoded
  `.notiflow` workflow, retaining the explanation that encoding is not encryption.
- **Status update (`project-audit`, [NF-040](backlog.md#nf-040-fix-permission-contrast-weekday-responsiveness-settings-hints-insights-names-activity-clock-and-import-docs)):**
  Updated both `APP_FEATURES.md` modal and Page 4 import instructions to match
  the encoded `.notiflow` workflow and explicitly note that encoding is not
  encryption and plain JSON is rejected.
- **Verify:** Check the file picker, paste label and invalid-format message
  against one set of instructions.

#### AUD-DOC-002 — Native timing claims lack a defined workload

**In progress (NF-042) · Low · S · Debt · High confidence in wording · Source**

- **Trigger and impact:** The guide can be read as promising that evaluation
  always finishes in under 5 ms or prevents a banner. Callback dispatch,
  rule evaluation and Android acting on a cancellation are different intervals.
- **Evidence:** `APP_FEATURES.md:76` and the [Android flow](android-notification-flow.md#L79)
  cite different millisecond figures. Neither identifies a device, rule set,
  percentile or cache state. AUD-PERF-002 identifies a worst-case path to time.
- **Recommendation:** Present these as goals unless supported by a repeatable
  workload. Report evaluation and callback-to-hide latency separately.
- **Status update (`project-audit`, [NF-042](backlog.md#nf-042-add-startup-recovery-screen-ci-native-jvm-test-gate-and-accurate-native-timing-wording)):**
  Updated `APP_FEATURES.md` and `docs/android-notification-flow.md` to describe
  fast native evaluation as a design goal and distinguish rule evaluation from
  Android callback dispatch and cancellation latency.
- **Verify:** Trace each number to measurements including cold and warm
  permanent, overlapping and timed rules. Do not use Dart search timings.

## Performance evidence

Local Dart 3.14.0 on macOS ARM64. Each cell is the median of five timed
iterations after two warm-ups per size. Synthetic display-shaped rows used
20 app identities, 100 topics, 37 senders and one search hit per 100 rows.
Each iteration decoded JSON and copied the maps, constructed the actual
[`ActivitySearchIndex`](../lib/domain/engine/activity_search.dart#L28) with
no Digest rows and matched the empty query, then awaited `search('needle')`.
All hit counts were checked. The stages were timed separately.

| Rows | Decode + map copy | Build index + empty match | Search prepared index |
| ---: | ---: | ---: | ---: |
| 1,000 | 1.3 ms | 0.6 ms | 0.3 ms |
| 10,000 | 16.1 ms | 3.2 ms | 1.3 ms |
| 30,000 | 53.0 ms | 9.4 ms | 4.0 ms |
| 100,000 | 179.6 ms | 58.0 ms | 13.1 ms |

These are **not** end-to-end or Android benchmarks. They exclude SQLite,
the platform channel, display formatting, Digest hydration, the typing
debounce and Flutter rendering. They do not establish frame drops, memory
limits or an app hang on any phone. For future comparison, preserve the
synthetic shape and check the actual refresh pipeline as well as search.
The [search unit test](../test/domain/activity_search_test.dart#L5) exercises
1,500 rows for correctness, not a device performance budget.

### Isolated data and layout checks

SQLite 3.50.4 in memory, synthetic identities only. Checks used the relevant
schema, predicates and insert projections rather than running the complete
Android backup pipeline. The summary check included the revision triggers.

| Scenario | Observed in the model | What still needs verification |
| --- | --- | --- |
| History deletion, same app in two profiles | Both History rows matched the package-only predicate | End-to-end profile selection and unrelated rows |
| Allowed replacement spanning a primary event | Primary and Dual rows inside the interval were eligible | Remapped backup profiles and old backup compatibility |
| Suppressed summary, no sibling | 0 visible before export, selected for Silenced, 1 visible after fresh insertion | Full file round trip, changed revisions and other categories |
| Silenced first, then Digest with the same backup ID | 1 row, 0 window links, original unread flag retained despite incoming read state | Real merge report, repeat import and preservation of newer reviews |
| Digest child query with current event indexes | Window index lookup and temporary sort in the empty-schema query plan | Populated Android database plan and measured cost |

Contrast ratios use relative luminance of the declared opaque sRGB pairs.
Layout bounds use source dimensions, not screenshots. They establish color
and space constraints, not actual readability, focus order or OEM rendering.

### Existing work to account for

- [NF-010](backlog.md#nf-010-add-an-in-app-privacy-policy-link) describes
  a missing link, but `screens/settings_screen.dart:1630–1634,1728–1730` and
  `native/AndroidNotificationBridge.kt:940–951` now provide one. Reconcile
  this evidence before scheduling work. The hosted page was not verified.
- [NF-013](backlog.md#nf-013-verify-android-device-to-device-backup-exclusions)
  already tracks device transfer. The [manifest](../android/app/src/main/AndroidManifest.xml#L18)
  disables backup and [extraction rules](../android/app/src/main/res/xml/data_extraction_rules.xml)
  distinguish cloud and device transfer. No transfer outcome is inferred.
- [NF-017](backlog.md#nf-017-review-digest-metadata-retained-by-clear-log)
  concerns retained rule-window metadata. Recheck the current versioned
  deletion path (`screens/activity_screen.dart:1458–1470,1584–1615`) rather
  than assuming the older scoped clear at `DB:1254–1263` is still the UI path.
  This is separate from restoring hidden summaries in AUD-DATA-004.

## Recommended implementation order

1. **Protect profile boundaries.** Start with History deletion and Activity
   Replace, then Apply Rules and notification opening. Use the same two-profile
   fixture for all four, but verify each final operation.
2. **Make changes recoverable.** Address hidden summaries, import activation,
   Overnight ownership and startup recovery. Confirm per-app mute feedback
   reflects the actual write. Include repeat merges and failed writes.
3. **Protect notification delivery.** Exercise clock changes, late alarms,
   submission failures and callback ordering. Measure permanent blocks
   separately from Activity refresh. Add focused native checks alongside fixes.
4. **Remove barriers to core tasks.** Permission contrast and weekday layout
   need not wait for storage work. Follow with switch targets, tablet height,
   navigation recovery, large text and discovery retries.
5. **Profile before optimizing further.** Reduce redundant full reads first,
   then compare database, widget and list costs. Review privacy wording with
   the release it describes. Decide on optional improvements separately.

## Audit history and resolution tracking

| Date | Revision | Decision |
| --- | --- | --- |
| 2026-12-29 | `1595baf` | Initial draft for review. No finding is approved or scheduled. |
| 2026-12-29 | `b01804c` | Completed the source audit on merged `main` with the same tree. Expanded evidence, priorities and proposed verification. All findings remain Identified. |
| 2026-12-30 | `project-audit` (NF-037) | Moved `AUD-DATA-001`, `AUD-DATA-002`, `AUD-DATA-003`, and `AUD-ANDROID-002` to **In progress (NF-037)** with profile-identity fixes and targeted tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-038) | Moved `AUD-DATA-004` through `AUD-DATA-009` to **In progress (NF-038)** with backup/write recoverability fixes and targeted tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-039) | Moved `AUD-ANDROID-001`, `AUD-ANDROID-003`, `AUD-ANDROID-004`, and `AUD-ANDROID-005` to **In progress (NF-039)** with Android reliability fixes and targeted JVM tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-040) | Moved `AUD-A11Y-001`, `AUD-A11Y-003`, `AUD-SCALE-001`, `AUD-UI-001`, `AUD-UI-002`, `AUD-UX-001`, and `AUD-DOC-001` to **In progress (NF-040)** with accessibility, responsive layout, UI consistency, and doc fixes plus targeted Flutter tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-041) | Moved `AUD-UX-002`, `AUD-A11Y-002`, `AUD-A11Y-004`, `AUD-SCALE-002`, and `AUD-SCALE-003` to **In progress (NF-041)** with App Details mute feedback/layout, switch hit bounds, tablet rail scrolling, and selection semantics plus targeted Flutter tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-042) | Moved `AUD-TECH-001`, `AUD-TEST-001`, and `AUD-DOC-002` to **In progress (NF-042)** with startup recovery screen, CI native JVM test gate, and timing doc wording plus targeted Flutter tests awaiting automated/CI verification. |
| 2026-12-30 | `project-audit` (NF-043) | Moved `AUD-PERF-001`, `AUD-PERF-002`, and `AUD-PERF-003` to **In progress (NF-043)** with coalesced tab refreshes, aggregate Dashboard metrics, permanent-block short-circuiting/null caching, and batched Digest queries plus targeted JVM/Android/Flutter tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-044) | Moved `AUD-UX-004`, `AUD-UX-005`, and `AUD-UX-006` to **In progress (NF-044)** with discovery failure retry, profile-aware dormant vault activation on resume/import, and mutually exclusive Reset All/backup route safety plus targeted Flutter tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-045) | Moved `AUD-PRIV-002`, `AUD-UX-003`, and `AUD-PERF-005` to **In progress (NF-045)** with 30-day cutoff alignment across Digest/widgets, filtered Digest empty-state notice/action, and lazy History sliver list plus targeted Android test awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-046) | Moved `AUD-PRIV-001`, `AUD-PERF-004`, and `AUD-SCALE-004` to **In progress (NF-046)** with onboarding/backup/privacy copy alignment, boundary-aware widget schedule and icon caching, and room-aware launcher widget text scaling plus targeted JVM/Android tests awaiting automated/device verification. |
| 2026-12-30 | `project-audit` (NF-047) | Moved `AUD-FEAT-001` and `AUD-FEAT-002` to **In progress (NF-047)** with non-blocking VIP duplicate-name overlap warnings and category manual-assignment impact counts in delete/restore dialogs plus targeted Flutter tests awaiting automated/device verification. |

**Lifecycle:** Identified → Approved → Backlogged → In progress → Resolved.
Deferred and Rejected are explicit decisions, not deletion. Keep IDs stable.
After approval, link the finding to its NF ticket and link back from that
ticket. Record the fixing revision and verification before marking Resolved.
Reopen the same ID on regression and retain the earlier resolution history.
For a finding that overlaps an existing ticket, update its evidence after
review rather than duplicating it. Recount the dashboard when statuses change.
