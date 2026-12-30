# Notiflow backlog

Planning backlog for development agents. Items describe requested work, not
implemented behavior. IDs remain stable when items are updated or regrouped.
New items start as **To do**; development agents update status as work
progresses. Available statuses: **To do**, **In progress**, **Done**, **Blocked**,
**Deferred**. **Deferred** means the work remains open but is postponed until
the user chooses to revisit it. Preserve existing statuses when editing other
fields. Priorities marked **Unconfirmed** need a user decision.

## Dashboard and Android home screen

### NF-001: Quick Mute home-screen widget

- **Status:** Done
- **Priority:** High
- **Request:** Offer an Android home-screen widget for the Dashboard's
  all-app Quick Mute. The current widget presets are 15m, 30m and 1hr.
- **Context:** The existing Dashboard control uses a shared temporary mute;
  paused apps and recognized call notifications have exceptions. See
  [Dashboard and Activity UI](dashboard-activity-ui.md) and
  [App Features](../APP_FEATURES.md).
- **Dependencies:** Existing Quick Mute behavior and Android widget/launcher
  support; OEM background timing and live interactions need verification.
- **Confirmed behavior:** A 3x1 Android widget with resizing disabled, subject
  to launcher support.
  Show 15m, 30m and 1hr presets while inactive. NF-033 restored the one-hour
  option without changing Dashboard presets. Remove the widget
  heading and subtitle. Keep the countdown in the End now action beside
  +15m while active, without a seek bar. The widget now draws its own
  **Quick Mute** caption when space permits. Share state with Dashboard in both
  directions and preserve existing Quick Mute exceptions. Missing Notification Access guides
  to setup rather than reporting a successful mute.
  NF-033 updates the small layout to use a single paused-bell badge and
  a red stop control, both on rounded squares.
  The widget is notification-only and does not change the phone's sound mode.
- **Implementation:** Widget and shared native persistence are integrated and
  documented in [Quick Mute Android widget](quick-mute-widget.md). Full Flutter
  and native JVM gates passed, with two real-device renderer tests. The
  verified release is installed; live launcher/Dashboard interaction,
  notification exceptions, background timing and accessibility checks remain
  outstanding.
- **Verification considerations:** Check each preset against the Dashboard,
  active and expired state, existing exceptions, permission failures and
  accessibility on an Android device or emulator.

## Phone sound and rules

### NF-004: Scheduled phone silent and ring modes

- **Status:** Done
- **Priority:** High
- **Request:** Remove the phone-sound feature and its "Silence phone too"
  controls everywhere.
- **Implementation:** Removed phone-sound controls and platform interfaces,
  permissions, and active-feature tests. Older backups ignore the retired
  setting; local schedule and native payload migrations remove obsolete
  phone-sound fields and cancel its obsolete boundary alarm while preserving
  notification schedules and Quick Mute state.
- **Preserve:** Notification-only Quick Mute and existing call-notification
  exceptions remain. Notiflow does not change the phone's sound mode or reset
  unrelated data.
- **Verification:** Backup, repository and Quick Mute Flutter checks passed.
  The Quick Mute native unit test, Android source compilation and release
  packaging passed. Version 1.6.6+16 was installed in place and launched.
  See [Testing](testing.md).

## Weekly Insights

### NF-002: Visual previous-week comparison

- **Status:** Done
- **Priority:** Medium
- **Request:** Make **Weekly Insights → Previous week** more visual and less
  text-heavy; explore suggestions rather than assuming a chart is required.
- **Context:** The card presents recorded totals for the current seven-day
  period and prior seven days. Today is incomplete, and
  insufficient collection history prevents a comparison. See
  [Weekly Focus Insights](weekly-focus-insights.md).
- **Confirmed scope:** Make the comparison attractive, visual and glanceable;
  retain accessible values and insufficient-coverage messaging. Use labeled
  bars and a neutral difference indicator that explicitly names last week.
  Today remains labeled partial at the top of the report.
- **Dependencies:** Existing Insights totals and collection coverage.
- **Verification:** Focused widget checks cover equal, zero and unequal totals,
  incomplete coverage, phone/tablet layouts, both themes and enlarged text.
  Device visual and accessibility checks remain pending.
- **Verification considerations:** Check equal, zero and unequal totals,
  incomplete collection, partial today, accessibility and both themes; do not
  imply the figures count all notifications or measure productivity.

## Settings: Backup & Data

### NF-003: Consistent destructive-action presentation

- **Status:** Done
- **Priority:** Medium
- **Request:** Make **Clear Insights data** red and consider making it look
  similar to **Reset All**, since both remove data.
- **Context:** Clear Insights removes aggregate counts while retaining
  Activity and settings; Reset All has a wider scope. Each currently has a
  confirmation. See [Settings layout](settings-layout.md) and
  [Weekly Focus Insights](weekly-focus-insights.md).
- **Confirmed scope:** Use the theme's red destructive color for the existing
  Clear Insights button; retain its card, location and confirmation.
- **Dependencies:** Existing Settings styling and confirmation flows.
- **Verification:** Focused widget checks cover both themes, phone/tablet
  layouts and existing confirmation behavior. Device visual, contrast and
  accessibility checks remain pending.
- **Verification considerations:** Check both themes, contrast, responsive
  layout and accessibility; cancellation and each action's deletion scope
  must remain distinct.

## Notification privacy

### NF-005: Prevent recording OTPs and sensitive content

- **Status:** Done
- **Priority:** Unconfirmed
- **Request:** Protect newly recorded notification content against OTPs and
  other sensitive information before it is stored.
- **Context:** This concerns notification recording, not blocking delivery.
  Detection scope and completeness are unverified; do not promise that every
  sensitive notification can be identified.
- **Confirmed:** Automatically redact detected content for all apps already
  recorded for rules or history, while retaining the event. Leave existing
  records and imported backups unchanged. Detection is not guaranteed.
- **Implementation:** Redaction and ephemeral repeat detection are implemented.
  Automated and isolated Android database checks passed; live notification
  capture/delivery checks remain. See [Testing](testing.md).
- **Dependencies:** Review capture and storage paths shared by rule-based and
  History-only recording, Activity/Digest, diagnostics, and optional Activity
  backup/export. See [History-only tracking](history-only.md),
  [Selective backup](selective-backup.md) and [Privacy](privacy.md).
- **Open question:** What priority should this have?
- **Verification considerations:** Use synthetic examples only. Check OTP
  variants, ordinary numbers mistaken for OTPs, notification updates and
  grouped content, and sensitive content in titles as well as bodies. Verify
  the agreed handling before storage across capture, logs, Digest and export;
  document missed detections and false positives. Check delivery/snooze
  behavior remains unchanged. Apply the [Reset All protocol](reset-all-protocol.md)
  if settings or stored data change.

### NF-008: Sensitive-content protection toggle

- **Status:** Done
- **Priority:** High
- **Request:** Add a toggle under **Settings → Privacy & Security** for the
  sensitive-content protection introduced in NF-005.
- **Confirmed behavior:** Protection is on by default: detected sensitive
  content is redacted before recording (safe sender names/context in titles
  remain readable while matched OTP/code/password/financial tokens are masked;
  message and sub-text are stored as `Sensitive content hidden`, and the
  extracted sender is masked before storage). When the user
  turns it off after confirming the warning dialog, newly recorded sensitive
  content is stored unredacted.
- **Implementation:** Added `SensitiveContent.redactTitle`, persisted
  `sensitive_content_protection_enabled` (default `true`) in
  `NotiflowDatabase.privacy_settings` (reset to `true` in `resetAllData()`),
  added `AndroidNotificationBridge` and `AndroidNotificationPlatform` methods,
  updated `groupActivityEvents` to keep sensitive events separate by
  `notifMessage`, and added `settings-sensitive-content-toggle` with
  `AppConfirmationDialog` warning in `SettingsScreen`.
- **Verification:** Kotlin `SensitiveContentTest` (`redactTitle`),
  `activity_grouping_test.dart`, and `sensitive_content_toggle_test.dart`
  cover masking, grouping, default On, cancel/confirm Off, turn On, Reset All,
  and error states. Real-device notification capture and TalkBack checks
  remain pending.

## Apps navigation

### NF-006: Separate rule-based and History-only app lists

- **Status:** Done
- **Priority:** Unconfirmed
- **Goal:** Make both rule-managed and History-only apps discoverable and
  manageable from **Apps**, without duplicating tracking configuration or
  changing how notifications are handled.
- **Previous behavior:** Apps listed rule-managed apps. History-only apps were
  managed through **Activity → History → Manage apps**. The general Add Apps
  flow asked whether to set up rules or record History only. The History
  manager showed installed apps with selection controls, rule-managed status
  and a per-app management menu. See
  [Dashboard and Activity UI](dashboard-activity-ui.md) and
  [History-only tracking](history-only.md).

#### Discussion and proposed direction

The user prefers **Rules** and **History** tabs within Apps, without an
additional All filter, and context-specific Add flows that avoid the current
rules-versus-history choice sheet. **Apply rules** belongs only on Rules.
The existing bulk-rule flow can still select History-only apps and promote
them when rules are applied.

The user confirmed selected History apps first, alphabetically, followed by
other apps alphabetically, and removing the per-app Manage control from the
History picker. The Activity entry point remains an add/remove picker.

#### Implementation plan

1. Add **Rules** and **History** tabs inside Apps; do not add an All tab or
   another main navigation destination. Use the existing repository's
   rule-managed and History-only classifications, with separate counts and
   appropriate empty states. Keep paused rule-managed apps distinct from
   History-only apps. Handle managed apps with no rules according to their
   existing mode rather than silently converting them.
2. Keep the existing rule-management actions and **Apply rules** on Rules.
   Hide rule-specific bulk controls on History. Make Add open the appropriate
   flow directly: rule setup from Rules and History selection from History.
   Avoid the rules-versus-history choice sheet when the entry point already
   determines the mode; preserve any other entry points until reviewed.
3. Keep **Activity → History → Manage apps** as a shortcut to History
   selection. Show selected History apps first, sorted by display name A–Z,
   followed by unselected apps sorted A–Z. Preserve search and category
   filtering. Checkboxes start or stop recording; stopping must retain
   previously recorded notifications. Remove the per-app Manage control
   from this picker; selection changes immediately regroup the list.
4. Make an Apps → History row tappable to access **Add rules**, **Stop
   recording** and **Delete recorded history**. Keep deletion separately
   confirmed and scoped to History-source entries.
5. Prevent duplicate app configurations or silent mode changes. Rule-managed
   apps should not also be selectable as History-only; show them as
   non-selectable **Using rules** entries. When promoting a
   History-only app, preserve its identity and recorded history and promote
   only when a rule is actually saved or applied. Canceling rule setup must
   leave History-only mode intact. Preserve bulk-apply undo behavior.
6. Preserve current dormant/uninstalled-app behavior, app display names,
   responsive phone/tablet layouts, theme support, accessibility and navigation.
   Do not add a new data store or setting unless a separate decision requires
   it. Update the relevant existing documentation and targeted tests.

#### Confirmed decisions

- Open Rules by default without saving the tab selection between visits.
- Open the rule editor directly from Rules → Add; canceling without saving
  leaves a newly selected app untracked.
- Preserve existing dormant/uninstalled-app behavior and last-rule deletion:
  deleting the last rule removes the app from the managed list rather than
  switching it to History-only.
- Priority remains unconfirmed.

#### Verification plan

- Exercise both tabs and empty states, entry-point-specific Add behavior,
  search/category filters and selected-first A–Z ordering, including ties,
  missing icons and uninstalled apps.
- Verify start/stop preserves History, deleting History requires its own
  confirmation, and rule-managed apps cannot be duplicated as History-only.
- Check rule setup save and cancel, removal of the last rule, paused apps,
  bulk apply and undo, navigation/Back behavior, and Activity shortcut parity.
- Run focused repository and widget checks for the affected flows, including
  phone/tablet sizes, both themes, larger text, keyboard and screen-reader
  labels. Inspect device behavior without uninstalling or resetting Notiflow.
  Full test suites require separate user approval.

#### Implementation and verification

The confirmed tabs and context-specific flows are implemented. The History
picker immediately regroups selected apps and keeps rule-managed apps
non-selectable. Adding a rule to a new app saves the app and rule together;
History promotion retains the existing identity. No new setting or storage
location was introduced.

Focused widget checks passed for Apps, History and rules; focused repository
checks passed for History persistence, promotion, bulk undo and Reset All.
The debug APK was installed in place and launched. Live notification capture,
TalkBack and manual device interaction were not exercised in this pass.

## Catch-up Digest

### NF-007: Digest stays unread after being opened

- **Status:** Done
- **Priority:** Unconfirmed
- **Request:** Investigate an intermittent issue where opening and expanding
  a Digest entry leaves its orange unread dot visible and the Dashboard still
  reports notifications pending review.
- **Context:** User-observed symptom; the previous implementation optimistically
  marked whole ended windows reviewed while suppressing write errors. See
  [Catch-Up Digest](catch-up-digest.md).
- **Confirmed requirements:** Show active and ended windows in Digest and
  Dashboard Catch-up. Opening a window marks its currently seen notifications
  read, even while the rule is active. New notifications in that window make
  it unread again; the Dashboard count includes only unseen notifications.
  At the time this ticket was completed, clearing Digest preserved Activity,
  Insights and held notifications. The newer Activity deletion behavior removes
  matching Activity records across tabs while preserving Insights and held
  notifications; later notifications can still appear again.
- **Dependencies:** Existing rule-window eligibility, persisted reviewed state,
  Digest indicators and Dashboard pending counts; no dependency on another
  backlog item is established.
- **Open question:** What priority should this have?
- **Implementation:** Active and ended windows use per-event
  review state and version-checked writes. Scheduled summaries count unread
  ended events. Automated and isolated Android database checks passed,
  including migration, partial-read backup/restore and numeric release
  boundaries. Live notification and scheduled-summary checks remain. See
  [Testing](testing.md).
- **Verification considerations:** Check active and ended windows; opening
  a card updates the dot and unseen count and persists across navigation and
  restart. Check multiple windows, new arrivals during review, and
  review-write failures without falsely reporting success. Use synthetic
  notifications, not private message content.

## Privacy, compliance and data lifecycle

### NF-009: Align privacy and backup claims across public channels

- **Status:** Deferred
- **Priority:** High
- **Assessment:** Confirmed disclosure mismatch.
- **Request:** Reconcile the hosted privacy policy, repository policy and
  Google Play listing with current notification capture, retention and
  user-selected backup behavior.
- **Evidence:** The live policy at
  [nawabrahbar.github.io/notiflow](https://nawabrahbar.github.io/notiflow/)
  says notification data and `.notiflow` backups stay exclusively on the
  device, calls the policy "Zero Data Collection", and describes an obsolete
  **Reset All Rules** action. The Play listing says "Notification content is
  not included in the backup." However, the app offers optional Activity
  export, including notification text; the Markdown policy also says a
  selected file provider may upload a backup. See
  [Selective backup and restore](selective-backup.md),
  [Privacy](privacy.md), [Google Play listing](https://play.google.com/store/apps/details?id=com.notificationhandler.notification_handler)
  and [Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en).
- **Impact:** Users may misunderstand what a backup contains, where it can be
  saved, and what local deletion does. Inconsistent or absolute claims may
  also misrepresent the app's data practices.
- **Suggested next steps:** Update each policy and listing copy against the
  actual export choices, provider handoff, 30-day retention, encryption
  boundaries, current **Reset All** and deletion limitations. Distinguish
  Notiflow's own transmission from a user-selected file destination; do not
  promise physical erasure or blanket "no data collection" without defining
  the claim.

### NF-010: Add an in-app privacy policy link

- **Status:** Deferred
- **Priority:** High
- **Assessment:** Confirmed missing in the inspected app source.
- **Request:** Provide a direct, usable link to Notiflow's public privacy
  policy from within the app.
- **Evidence:** The Settings **Privacy & Security** section exposes a local
  audit report but no policy link; a search of `lib/` found no policy URL or
  privacy-policy link. Google Play's [App content guidance](https://support.google.com/googleplay/android-developer/answer/9859455?hl=en)
  requires a policy link both in the store listing and within the app.
- **Impact:** Users cannot conveniently access the policy from the product
  when deciding whether to grant access or use data features.
- **Suggested next steps:** Add a clearly labeled link to the current,
  globally accessible HTTPS policy page in an appropriate in-app location;
  verify it opens successfully and remains consistent with NF-009.

### NF-011: Complete the Notification Access disclosure

- **Status:** Deferred
- **Priority:** High
- **Assessment:** Confirmed disclosure omissions; policy applicability and
  required consent flow need review.
- **Request:** Explain the full Notification Access data flow before users
  enable access, including local recording and user-initiated export.
- **Evidence:** Onboarding currently says access is needed to filter
  notifications during schedules (`lib/presentation/screens/onboarding_screen.dart`);
  the reconnection screen says it filters notifications and that message
  content is never sent online (`lib/presentation/screens/permission_screen.dart`).
  Neither explains that the listener can inspect notifications from all apps,
  that selected events can store app identity, title, text and metadata in
  Activity/Digest, the 30-day retention, or that users can export Activity
  content to a selected provider. Google's [User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en)
  requires prominent disclosure and affirmative consent where data access or
  use is outside reasonable user expectations.
- **Impact:** A user may grant broad background access without understanding
  what is inspected, what can be stored, or how exported copies may leave the
  device.
- **Suggested next steps:** Have the disclosure and consent sequence reviewed
  against the current Play policy and applicable law. Before the system access
  screen, plainly describe the accessed data, purposes, local storage,
  retention, sharing/exports and limits; use an explicit affirmative action
  where required. Keep copy accurate for unmanaged apps and history-only
  recording.

### NF-012: Provide a safer privacy-support contact route

- **Status:** Deferred
- **Priority:** Medium
- **Assessment:** Confirmed public contact path; legal requirements not assessed.
- **Request:** Give users a private way to raise privacy or deletion requests,
  or clearly warn them not to include sensitive material in public issues.
- **Evidence:** `PRIVACY_POLICY.md`, `docs/privacy-policy.html` and the live
  policy direct privacy questions to the repository's public GitHub Issues
  page. Notification content and `.notiflow` backups can contain sensitive
  data; the compliance overview itself advises against posting them publicly.
- **Impact:** Users following the policy may publish notification content,
  backup files or personal request details where they are visible to others.
- **Suggested next steps:** Establish and verify an appropriate private
  contact route, or add an explicit warning and safe request instructions to
  the policy and issue templates. Obtain advice on any applicable response
  deadlines and recordkeeping duties.

### NF-013: Verify Android device-to-device backup exclusions

- **Status:** Deferred
- **Priority:** Medium
- **Assessment:** Configuration risk confirmed; actual OEM transfer behavior
  needs device verification.
- **Request:** Ensure Android device-to-device transfer matches Notiflow's
  documented backup exclusions.
- **Evidence:** The manifest sets `android:allowBackup="false"`. The
  `device-transfer` section of
  `android/app/src/main/res/xml/data_extraction_rules.xml` excludes the native
  schedule and database/key files, but does not exclude all other app data.
  Android's [Auto Backup guidance](https://developer.android.com/identity/data/autobackup)
  warns that on some Android 12+ manufacturers, `allowBackup="false"` stops
  cloud backup but not device-to-device transfers; by default, most app data,
  including shared preferences, is included.
- **Impact:** On affected devices, preferences or other app state may transfer
  even though [Privacy](privacy.md) states that device-to-device extraction is
  disabled. The transfer behavior and user expectations may differ.
- **Suggested next steps:** Decide whether all app state must be excluded from
  device-to-device transfer. Configure explicit exclusions or update the
  disclosure to match intended behavior, then test on representative Android
  12+ devices and verify that no database key or sensitive state transfers.

### NF-014: Verify Google Play Console declarations

- **Status:** Deferred
- **Priority:** Medium
- **Assessment:** Requires Play Console verification; no violation confirmed.
- **Request:** Review the current Data safety and App content declarations
  against the shipped app, dependencies and user-initiated data flows.
- **Evidence:** The public listing currently displays **No data collected**
  and **No data shared**. Google says published apps generally must complete
  the Data safety form, including apps declaring no collection, and developers
  are responsible for accurate declarations. Its [Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en)
  excludes on-device-only processing from "collection" and describes an
  exception for certain user-initiated transfers; the correct answers cannot
  be inferred from source code alone.
- **Impact:** Incorrect Console declarations can make public privacy
  information misleading or expose the release to Play policy action.
- **Suggested next steps:** In Play Console, verify the live privacy-policy
  URL, Data safety answers and their submitted status; reconcile them with
  every active artifact, library/SDK and the optional backup export flow.
  Also verify target audience, ads and content-rating declarations and retain
  non-sensitive review evidence. Do not infer the form answers solely from
  the absence of an `INTERNET` permission.

### NF-015: Assess applicable jurisdictions and privacy-request duties

- **Status:** Deferred
- **Priority:** Unconfirmed
- **Assessment:** Requires developer facts and qualified legal advice.
- **Request:** Determine which privacy frameworks apply to Notiflow's actual
  distribution, audience, developer and support activities, then document
  the resulting user-rights and request-handling requirements.
- **Evidence:** The repository overview identifies no completed
  jurisdiction-by-jurisdiction assessment or legal review. Repository and
  store materials do not establish developer circumstances, target markets,
  or all support-provider practices.
- **Impact:** Required notices, lawful bases, rights, deadlines, retention and
  transfer safeguards may differ by applicable jurisdiction; no conclusion
  follows merely from local-first storage.
- **Suggested next steps:** Establish distribution markets, intended
  audience, developer/business facts, data purposes and actual providers.
  Have qualified counsel assess applicability and document the advice,
  unresolved questions and review date. Do not mark any market compliant
  without evidence.

### NF-016: Enforce 30-day retention when no new events arrive

- **Status:** Deferred
- **Priority:** Medium
- **Assessment:** Confirmed opportunistic cleanup behavior; idle-duration
  impact needs verification.
- **Request:** Ensure aged notification records are pruned on a time-based
  schedule, not only when the listener is initialized or records another
  event.
- **Evidence:** `NativeScheduleStore` forces pruning at initialization and
  calls `pruneIfDue()` after recording an event; the 24-hour interval is
  checked only at those call sites. There is no independent scheduled cleanup
  in the inspected code. Activity queries filter out records older than the
  cutoff, but filtering does not erase their database rows.
- **Impact:** If the listener remains alive without recording eligible
  events, sensitive rows may remain stored beyond the documented 30 days,
  even when no longer visible in Activity.
- **Suggested next steps:** Add or identify a reliable cleanup trigger that
  runs without new notification arrivals, and verify database contents after
  the cutoff while the service is idle and across process restart. Keep
  retention claims explicit that logical deletion does not guarantee physical
  storage erasure.

### NF-017: Review Digest metadata retained by Clear Log

- **Status:** Deferred
- **Priority:** Medium
- **Assessment:** Confirmed residual rows; intended operational need requires
  verification.
- **Request:** Make the scope of **Clear Log** explicit and remove any
  nonessential Digest metadata that the action promises to clear.
- **Evidence:** `NotiflowDatabase.deleteAllActivityDetails(scope = "all")`
  deletes `notification_events` and returns without deleting
  `rule_windows`. `getDigestJson()` hides windows with no remaining events,
  but their app/rule names and time bounds remain in the database. The
  Activity confirmation says that all notification details and related
  Digest entries are permanently removed.
- **Impact:** A user can clear the visible log while related Activity/Digest
  metadata remains locally stored and hidden from the UI.
- **Suggested next steps:** Decide which active-window metadata must remain
  for correct scheduling. Delete eligible orphaned rows transactionally,
  preserve any required live schedule state, and test that cleared metadata
  is absent after reopening the database without disturbing notification
  delivery or Insights.

## App categories

### NF-018: User-created app categories

- **Status:** Done
- **Priority:** Completed
- **Request:** Let users create their own app categories and choose an icon.
- **Implemented behavior:**
  - **Settings → App Categories:** Added a dedicated management section (matching Saved Rules) where users can create custom categories with a curated icon, edit or delete both custom and built-in categories (except `All apps`), and restore default categories.
  - **Top Chips + `More` Bottom Sheet (`AppCategoryChips`):** Replaced the long horizontally scrolling chip row in Add Apps and Apply Rules with up to 3 quick chips (`All apps` + top categories, surfacing any active `More` selection) plus a `More (N)` chip that opens a 2-column grid bottom sheet with `Manage` (navigating directly to Settings → App Categories). Creation and editing use Settings' category bottom sheet; All Categories has no `+ New` action.
  - **Persistence & Safety:** Stored custom/edited categories in `pref_managed_app_categories`, cleaned up orphaned `pref_app_categories` assignments on delete and startup (`initialize()`), and reset both on **Reset All**. Pending real-device verification.
  - **Specification:** See [App Categories](app-categories.md).

### NF-035: Move apps and sort categories across Notiflow

- **Status:** Done
- **Priority:** Unconfirmed
- **Request:** Manage app assignments and the global category display order
  from Settings → App Categories. See [App Categories](app-categories.md).
- **Checklist:**
  - [x] Keep Add category first, group the count with the header and show installed-app counts with icon-led Move In, Edit and Delete menus.
  - [x] Reuse Move In from Settings, including search, multi-select and the selected count.
  - [x] Anchor the Sort dropdown to its button with Default, Name A–Z, Name Z–A, Most apps, Fewest apps and inline Custom order with Cancel and Save.
  - [x] Apply the saved order in Settings, Add Apps, History management, Apply Rules and More, keeping All apps first.
  - [x] Document and verify persistence, Reset All, affected screens and the in-place phone update.
- **Verification:** 47 focused Flutter tests passed, including restart and
  Reset All with isolated preferences. The verified debug APK was installed
  in place and launched. No real phone data was reset.

## Rules, editor and time format

### NF-019: Fix app disappearing after deleting last rule and adding a new one

- **Status:** Done
- **Priority:** High
- **Request:** Fix the bug where deleting an app's only rule and then adding a
  new rule from App Details leaves the schedule orphaned and removes the app
  from the Apps list; also make schedule saving idempotent on retry and
  distinguish local-save vs native-sync failures.
- **Confirmed behavior:** Preserve NF-006 behavior (deleting the last rule
  removes `ManagedApp`), and make `ScheduleRepository.saveRule` atomically
  upsert `ManagedApp` when saving a rule for an app not currently in
  `_managedApps`. Clean up orphaned schedules on load. Use a stable rule ID per
  editor session so retrying after a sync failure never creates duplicates.
- **Implementation:** Implemented in `schedule_repository.dart` (`ensureApp`
  upsert, orphan cleanup in `initialize()`, `NativeSyncException`) and
  `schedule_editor_screen.dart` (stable `_draftRuleId`, distinct sync-retry
  warning). Automated tests added in `schedule_repository_test.dart`; local
  execution pending user run.

### NF-020: Default 24-hour time format to device locale

- **Status:** Done
- **Priority:** High
- **Request:** Default Notiflow's 24-hour time format to the device's system
  24-hour preference when the user has not explicitly chosen a setting in
  Settings → Notifications & Behavior.
- **Confirmed behavior:** Preserve explicit user overrides stored in
  `SharedPreferences`. On Reset All, clear the override so the app falls back
  to the system 24-hour format again.
- **Implementation:** Implemented in `schedule_repository.dart`
  (`_defaultUse24HourFormat()` via `PlatformDispatcher.instance.alwaysUse24HourFormat`
  with injectable provider for tests). Automated tests added; local execution
  pending user run.

### NF-021: Stay in App Details after adding an app's first rule

- **Status:** Done
- **Priority:** High
- **Request:** When adding a new app from Add Apps and saving its first rule,
  open that app's App Details screen instead of closing back to Add Apps, so
  the user can immediately add a second rule or tap Done.
- **Confirmed behavior:** Navigate to `AppDetailsScreen` for the newly saved
  app; canceling the editor without saving still leaves the app untracked.
- **Implementation:** `ScheduleEditorScreen._handleSave` pops with `true`, and
  `AddAppsScreen._addApp` opens `AppDetailsScreen` for the saved app when
  `saved == true`.

### NF-022: Permanent / Always Block mode and 24/7 snooze-pile protection

- **Status:** Done
- **Priority:** High
- **Request:** Support per-app Permanent / Always Block without requiring a
  time range, handle `00:00–00:00` gracefully, and protect against unbounded
  snooze piles on `held_notifications`.
- **Confirmed behavior:** Add an **All day, every day (Permanent)** toggle in
  the Schedule Rule Editor under Block mode (hiding time/day pickers) and
  surface a one-tap hint/switch when `00:00–00:00` Everyday is chosen.
  Permanently blocked notifications are cancelled immediately and recorded in
  Activity (`All` & `Silenced`) and Insights, without creating endless Digest
  windows. Add `held_notifications` caps (max 200 total / 50 per app) and a
  clear UI note when an app's rules cover 24/7.
- **Implementation:** Added `ScheduleMode.allDayBlock` in Dart/Kotlin evaluators
  and `ScheduleEditorScreen`, Permanent rule formatting across App Details and
  Saved Rules, 24/7 coverage info note on `AppDetailsScreen`, immediate cancel
  without endless Digest windows for permanent blocks, and `held_notifications`
  caps (`MAX_HELD_TOTAL = 200`, `MAX_HELD_PER_PACKAGE = 50`). Automated tests
  added. App Details greys out and disables **Add Schedule Rule** while
  enabled blocking rules cover every minute of every day. Existing rules
  remain, and the button is enabled when coverage becomes incomplete.

## Notification interception and Activity actions

### NF-023: Heads-up pop-up fast-path and exact-open PendingIntent cache

- **Status:** Done
- **Priority:** High
- **Request:** Shrink the heads-up pop-up race window for blocked notifications
  (e.g., Twitch) by deciding and hiding synchronously from memory before
  running extras extraction, app-name lookup and SQLite writes; also allow
  tapping an Activity/Digest entry to open the exact original notification in
  the same session.
- **Confirmed behavior:** Split `onNotificationPosted` into fast-path
  decide-and-hide first, background worker recording second, and extend
  `checkHeldAfterConnect` to adopt unknown snoozed keys after process death.
  Maintain a bounded in-memory LRU `PendingIntent` cache (max 200) for
  same-session exact open, falling back to `openApp(packageName)` after
  restart; clear on Reset All / Clear Log / swipe-delete.
- **Implementation:** Split `NotificationHandlerListenerService.onNotificationPosted`
  into synchronous in-memory `evaluateFast` + hide and worker-thread
  `recordFastPathNotification` (with rule-change re-evaluation and shared
  `heldKeys` tracking on `NativeScheduleStore.companion`), added
  `PendingIntentCache` (LRU max 200, API 34+ BAL `ActivityOptions`, cleared on
  delete/clear/reset), and wired Activity/Digest exact-open with app-home
  fallback. Unit tests added (`PendingIntentCacheTest.kt`); local test execution
  and device verification pending user run.

## Quick Mute and Dual Apps

### NF-024: Overnight Quick Mute with customizable Settings and long-press shortcut

- **Status:** Done
- **Priority:** Medium
- **Request:** Add an **Overnight** preset to Dashboard Quick Mute (not the
  3×1 home-screen widget), with customizable start/end
  times (default `9:00 PM` – `6:00 AM`) under Settings → Notifications &
  Behavior, and long-pressing the Overnight button jumping straight to that
  setting.
- **Confirmed behavior:** Tapping Overnight during the window (`9:00 PM – 5:59
  AM`) mutes immediately until end time; tapping during the day schedules it
  for tonight's window with a Cancel action on Dashboard. Times must be at
  least 1 hour apart, respect 12h/24h format, reset to `9:00 PM`–`6:00 AM` on
  Reset All, and export/import with Settings.
- **Implementation:** Added pure window math (`lib/domain/engine/overnight_schedule.dart`
  + `test/domain/overnight_schedule_test.dart`), Dashboard **Overnight** preset
  and scheduled banner with Cancel in `quick_mute_card.dart`, **Overnight Quick
  Mute** time-customization card and `scrollToOvernightTrigger` deep-link in
  `settings_screen.dart` / `main_navigation_shell.dart`, and repository
  persistence, scheduling, backup, and Reset All integration. Local test
  execution and device verification pending user run.

### NF-025: Dual Apps separate settings and clone-detection sheet

- **Status:** Done
- **Priority:** Medium
- **Request:** Support separate rules, Activity/Digest attribution and
  History-only tracking for Dual/Cloned apps (e.g., Xiaomi 2× WhatsApp).
- **Confirmed behavior:** Key rules by `(packageName, userId)` with `userId = 0`
  default for backwards compatibility. Detect accessible cloned apps via
  `LauncherApps.getProfiles()` and non-zero `sbn.user`. Unconfigured cloned
  apps remain unmanaged (allowed) by default and are listed separately in
  Add Apps. Detection does not interrupt users. When Add or Add rules is
  selected for a clone whose original has rules, preview those rules and offer
  **Copy rules**, **Create different rules**, or **Cancel**. Existing
  History-only clones can be promoted this way without deleting Activity.
  If the original has no rules, open the editor directly. History-only
  recording remains separately selectable in Manage history apps.
- **Implementation:** Added `DualAppDetector.kt` (profile + `sbn.user`
  detection, prompt-count persistence, Reset All clearing), `(packageName, userId)`
  app-key routing in `NativeScheduleStore.kt` and `ScheduleRepository`, bridge
  methods, and the
  `showDualAppRulesSheet` (`dual_app_sheet.dart`) in Add Apps. Copying creates
  independent rules; changes to the original rules while the sheet is open
  prevent applying a stale preview. Previously dismissed clones remain visible
  in Add Apps. Known
  removals clear discovery/prompt state but retain saved rules; inaccessible
  profiles remain unknown rather than being treated as removed. Android and
  OEM profile visibility limits what can be detected and confirmed; a visible
  original app is required to distinguish a clone from a profile-only app.
  Activity,
  Digest and held records retain
  profile IDs; records without one default to the primary profile. Dual-app
  behavior still requires device verification. Profile-boundary fixes across
  History deletion, Apply Rules, Activity backup replacement, and notification
  opening are tracked in `NF-037` below.

### NF-037: Protect Dual App profile identity across History, Apply Rules, Backup, and Open

- **Status:** In progress
- **Priority:** High
- **Audit findings:** [AUD-DATA-001](project-audit.md#aud-data-001--deleting-one-apps-history-can-delete-its-other-profiles-history),
  [AUD-DATA-002](project-audit.md#aud-data-002--apply-rules-can-target-the-original-instead-of-a-dual-copy),
  [AUD-DATA-003](project-audit.md#aud-data-003--activity-replace-can-remove-rows-from-a-profile-missing-from-the-backup),
  [AUD-ANDROID-002](project-audit.md#aud-android-002--opening-an-older-dual-notification-loses-its-profile-on-fallback)
- **Implemented on `project-audit`:**
  - `AUD-DATA-001`: Threaded `userId` through Dashboard History deletion
    confirmation, platform channel, `AndroidNotificationBridge`,
    `NativeScheduleStore`, and `NotiflowDatabase.deleteHistoryForApp`.
  - `AUD-DATA-002`: Keyed `BulkApplyTarget`, `ScheduleRepository` preview/apply,
    and `BulkApplyScreen` candidates, keys, and review rows by `(packageName, userId)`
    while surfacing detected unmanaged Dual clones and labeling Dual profiles in
    the result sheet.
  - `AUD-DATA-003`: Added `userId` to exported Activity backup `ranges`, mapped
    and validated `ranges` alongside `events` and `windows`, keyed Activity
    import selection/review by profile, scoped `restoreBackupSnapshot` deletion
    and restore by `(package_name, user_id)`, and restricted legacy backups
    lacking `userId` on `ranges` to non-destructive Merge.
  - `AUD-ANDROID-002`: Added `userId` to `DigestWindow`, `openNotification`, and
    `openApp`, routed non-zero profile fallbacks through
    `DualAppDetector.launchPackageInProfile` without falling back to profile 0,
    and added an explanatory toast when a Dual app cannot be opened directly.
- **Verification:** Targeted Flutter and Android database tests were added.
  Automated execution and device verification remain pending because the remote
  environment has no package-registry/device access.

### NF-038: Improve backup and preference write recoverability

- **Status:** In progress
- **Priority:** High
- **Audit findings:** [AUD-DATA-004](project-audit.md#aud-data-004--a-suppressed-group-summary-can-reappear-after-restore),
  [AUD-DATA-005](project-audit.md#aud-data-005--failed-imports-can-already-have-changed-live-notifications),
  [AUD-DATA-006](project-audit.md#aud-data-006--overnight-edits-can-be-lost-during-an-unrelated-import),
  [AUD-DATA-007](project-audit.md#aud-data-007--a-second-merge-cannot-restore-a-missing-digest-association),
  [AUD-DATA-008](project-audit.md#aud-data-008--category-deletion-and-restoration-can-partially-persist),
  [AUD-DATA-009](project-audit.md#aud-data-009--configuration-writes-can-be-acknowledged-after-a-failed-preference-write)
- **Implemented on `project-audit`:**
  - `AUD-DATA-004`: Filtered suppressed group-summary revisions out of
    `NotiflowDatabase.getBackupSnapshot` events and coverage ranges while
    keeping genuinely newer revisions eligible.
  - `AUD-DATA-005`: Reordered `_importSelectiveBackup` so optional native
    Activity/Insights commits run before persisting or activating rules,
    reconciling native schedules once after commit, and introduced
    `BackupRollbackException` surfaced distinctly in `ImportRulesScreen`.
  - `AUD-DATA-006`: Routed Settings Overnight edits through
    `ScheduleRepository.setOvernightTimes` directly, limited import settings
    writes to `selection.importSettings`, and preserved absent preference keys
    (such as implicit 24-hour clock format) on import and rollback.
  - `AUD-DATA-007`: Updated `NotiflowDatabase.restoreBackupSnapshot` to fill
    missing `window_id` and compatible `digest_read` metadata when a repeat
    Digest merge matches an existing unlinked silenced event by `backup_id`,
    without overwriting existing links or local review state.
  - `AUD-DATA-008`: Serialized `deleteAppCategory` and
    `restoreDefaultAppCategories` with preference rollback on partial failure
    and added error toasts with **Retry** in Settings.
  - `AUD-DATA-009`: Checked every `SharedPreferences` boolean return in
    `_writeConfigurationPrefsUnlocked` (with rollback) and settings setters
    before calling `notifyListeners()` or syncing to native.
- **Verification:** Targeted Flutter (`backup_and_write_recoverability_test.dart`)
  and Android (`NotiflowDatabaseTest.kt`) tests were added. Automated execution
  and device verification remain pending.

### NF-039: Harden Android clock-change caches, overdue summary alarms, and listener ordering

- **Status:** In progress
- **Priority:** High
- **Audit findings:** [AUD-ANDROID-001](project-audit.md#aud-android-001--a-time-zone-change-can-leave-a-live-listener-using-the-old-release-time),
  [AUD-ANDROID-003](project-audit.md#aud-android-003--rescheduling-can-replace-an-overdue-summary-alarm),
  [AUD-ANDROID-004](project-audit.md#aud-android-004--removal-can-overtake-insights-recording),
  [AUD-ANDROID-005](project-audit.md#aud-android-005--summary-state-advances-before-submission-succeeds)
- **Implemented on `project-audit`:**
  - `AUD-ANDROID-001`: Qualified `NativeScheduleStore.windowCache` entries with
    time-zone ID, UTC offset, and a shared `clockGeneration` counter incremented
    by `NativeScheduleStore.invalidateWindowCaches()` on `ACTION_TIME_CHANGED`,
    `ACTION_TIMEZONE_CHANGED`, and `reconcileHeld`.
  - `AUD-ANDROID-003`: Removed unrelated `DigestNotifier.reschedule` calls from
    per-notification hold paths, and updated `rescheduleDailyDigest` and
    `rescheduleWeeklyInsights` to check `DigestPlanner.hasOverdueDailySlot` /
    `hasOverdueWeeklySlot` and dispatch due work before scheduling the next
    future alarm.
  - `AUD-ANDROID-004`: Moved `forgetInsightNotification` in
    `NotificationHandlerListenerService.onNotificationRemoved` onto the
    single-threaded listener worker alongside `onHeldNotificationRemoved`,
    guarded by `NativeScheduleStore.resetGeneration` under `resetLock`.
  - `AUD-ANDROID-005`: Changed `notifySafely`, `showDailySummary`, and
    `showWeeklyInsights` to return `Boolean`, moved slot advancement and
    `DIGEST_SHOWN` updates until after submission succeeds (or intentional skip),
    and added bounded per-slot retry tracking (`MAX_SLOT_RETRIES = 3`, cleared
    in `DigestNotifier.reset`).
- **Verification:** Targeted JVM unit tests (`DigestPlannerTest.kt`,
  `SilencedWindowTest.kt`) were added. Automated execution and device
  verification remain pending.

### NF-040: Fix permission contrast, weekday responsiveness, Settings hints, Insights names, Activity clock, and import docs

- **Status:** In progress
- **Priority:** High
- **Audit findings:** [AUD-A11Y-001](project-audit.md#aud-a11y-001--permission-recovery-uses-low-contrast-text),
  [AUD-A11Y-003](project-audit.md#aud-a11y-003--settings-hints-use-border-colors-for-small-text),
  [AUD-SCALE-001](project-audit.md#aud-scale-001--seven-weekday-buttons-cannot-fit-the-recurrence-pane),
  [AUD-UI-001](project-audit.md#aud-ui-001--insights-can-display-internal-app-identifiers),
  [AUD-UI-002](project-audit.md#aud-ui-002--activity-changes-clock-convention-when-opening-details),
  [AUD-UX-001](project-audit.md#aud-ux-001--reconnecting-access-can-stack-a-second-navigation-shell),
  [AUD-DOC-001](project-audit.md#aud-doc-001--the-app-guide-still-recommends-pasting-plain-json)
- **Implemented on `project-audit`:**
  - `AUD-A11Y-001`: Switched `PermissionScreen` primary/secondary buttons,
    footer caption, and numbered reconnection step circles to active
    `Theme.of(context).colorScheme` paired tokens (`primary`/`onPrimary`,
    `primaryContainer`/`onPrimaryContainer`, `onSurfaceVariant`) with
    wrapping `Flexible` button labels.
  - `AUD-A11Y-003`: Switched Saved Rules hint, App Categories hint, and
    Settings footer captions in `settings_screen.dart` from `p.outline` to
    `p.textMuted`.
  - `AUD-SCALE-001`: Raised `ScheduleEditorScreen` two-column split threshold
    to `760 dp`, wrapped the 7 weekday buttons via `LayoutBuilder`/`Wrap`
    when pane width or text scale is tight, and added full weekday
    `Semantics(button: true, selected: active, label: fullDayName)`.
  - `AUD-UI-001`: Updated `InsightsScreen` Busiest apps aggregation to reject
    blank/package-identifier labels, preserve the last valid display name,
    and fall back to `App name unavailable`.
  - `AUD-UI-002`: Added optional `includeSeconds` to `ActivityScreen._formatClock`
    and reused it in `_formatFullDateTime` so Event Details matches the
    in-app 12h/24h setting.
  - `AUD-UX-001`: Changed `PermissionScreen._checkPermission` to clear the
    route stack with `pushAndRemoveUntil(..., (route) => false)` instead of
    `pushReplacement` so reconnecting from Dashboard cannot stack a second
    `MainNavigationShell`.
  - `AUD-DOC-001`: Aligned `APP_FEATURES.md` modal list and Page 4 tablet
    import instructions with the encoded `.notiflow` backup workflow.
- **Verification:** Targeted Flutter regression tests
  (`batch4_usability_accessibility_test.dart`) were added. Automated execution
  and device verification remain pending.

### NF-041: Harden App Details mute feedback, switch touch targets, tablet rail scrolling, and selection semantics

- **Status:** In progress
- **Priority:** High
- **Audit findings:** [AUD-UX-002](project-audit.md#aud-ux-002--app-details-confirms-a-mute-before-android-accepts-it),
  [AUD-A11Y-002](project-audit.md#aud-a11y-002--the-shared-switch-exposes-a-small-standalone-tap-area),
  [AUD-A11Y-004](project-audit.md#aud-a11y-004--selected-navigation-and-destructive-scope-rely-on-visual-styling),
  [AUD-SCALE-002](project-audit.md#aud-scale-002--a-short-tablet-window-can-put-settings-out-of-reach),
  [AUD-SCALE-003](project-audit.md#aud-scale-003--app-details-compresses-the-profile-and-mute-controls-too-early)
- **Implemented on `project-audit`:**
  - `AUD-UX-002`: Replaced fire-and-forget temporary mute/clear calls in
    `AppDetailsScreen` with `_AppQuickMutePresets` (and guarded the custom mute
    dialog) to await persistence/sync, prevent competing taps while updating,
    and show an error toast rather than success on failure.
  - `AUD-A11Y-002`: Expanded `StitchSwitch` interactive hit bounds to
    `48 × 48 dp` around the `48 × 28 dp` visual track and added optional
    `semanticsLabel`.
  - `AUD-A11Y-004`: Added explicit `Semantics(button: true, selected: ...)`
    labels across `_TabletNavRailItem` and both phone/tablet Activity filter
    pills with touch padding.
  - `AUD-SCALE-002`: Made the tablet navigation rail adapt spacing on short
    heights (`< 460 dp`) and scroll vertically (`SingleChildScrollView`) so
    Settings stays reachable when the keyboard or split window shrinks height.
  - `AUD-SCALE-003`: Raised `AppDetailsScreen` two-column threshold to
    `760 dp`, allowed 2 lines for long app names, and replaced
    `FittedBox(scaleDown)` mute pills with a responsive 4-column / 2×2 grid.
- **Verification:** Targeted Flutter regression tests
  (`batch5_ux_scale_accessibility_test.dart`) were added. Automated execution
  and device verification remain pending.

### NF-042: Add startup recovery screen, CI native JVM test gate, and accurate native timing wording

- **Status:** In progress
- **Priority:** High
- **Audit findings:** [AUD-TECH-001](project-audit.md#aud-tech-001--one-malformed-preference-can-prevent-the-app-from-opening),
  [AUD-TEST-001](project-audit.md#aud-test-001--pr-automation-does-not-exercise-native-rule-tests),
  [AUD-DOC-002](project-audit.md#aud-doc-002--native-timing-claims-lack-a-defined-workload)
- **Implemented on `project-audit`:**
  - `AUD-TECH-001`: Added `StartupRecoveryScreen` and `resolveStartupHome` in
    `lib/main.dart` to catch malformed preference initialization errors without
    overwriting stored data, logging private values, or syncing an empty
    configuration to native, with a **Retry Startup** action.
  - `AUD-TEST-001`: Added `./gradlew :app:testDebugUnitTest :app:compileDebugAndroidTestKotlin --no-daemon`
    to `.github/workflows/build-apk.yml` so PR builds exercise native JVM unit
    tests and compile instrumentation tests without requiring release signing.
  - `AUD-DOC-002`: Updated `APP_FEATURES.md` and `docs/android-notification-flow.md`
    to present fast native evaluation as a design goal and distinguish rule
    evaluation from Android callback-to-hide latency.
- **Verification:** Targeted Flutter regression test (`startup_recovery_test.dart`)
  was added. Automated execution and CI run verification remain pending.

### NF-043: Reduce redundant Activity/Digest refreshes, permanent-block scanning, and N+1 Digest queries

- **Status:** In progress
- **Priority:** High
- **Audit findings:** [AUD-PERF-001](project-audit.md#aud-perf-001--a-single-update-can-reload-the-entire-activity-and-digest-twice),
  [AUD-PERF-002](project-audit.md#aud-perf-002--permanent-blocks-can-repeat-an-eight-day-scan-before-hiding-a-notification),
  [AUD-PERF-003](project-audit.md#aud-perf-003--digest-issues-one-additional-query-per-populated-window)
- **Implemented on `project-audit`:**
  - `AUD-PERF-001`: Added native aggregate `getDashboardMetrics` (silenced,
    allowed, and unread Digest counts) and `DashboardMetrics` platform helper
    with legacy fallback for existing tests. Consolidated Dashboard's three
    activity listeners into one, deferred hidden-tab refreshes as dirty until
    resumed/activated, coalesced both Dashboard and Activity reloads to at most
    one in flight plus one trailing refresh, and removed redundant Digest
    reloads in `MainNavigationShell`.
  - `AUD-PERF-002`: Added 24×7 interval-coverage and allow-override checks in
    `NativeScheduleEvaluator.findSilencedWindow` to short-circuit provably
    permanent blocks without 8-day minute scans, cached provably permanent
    `null` windows in `NativeScheduleStore.CachedWindow` (when no allow
    overrides exist), and invalidated shared window caches on Reset All.
  - `AUD-PERF-003`: Batched `NotiflowDatabase.getDigestJson` (3 constant
    queries) and `queryDigestWindows` (2 constant queries) using
    `LinkedHashMap` grouping while preserving window/event ordering, profile
    IDs, unread counts, priority flags, and hidden summary versions.
- **Verification:** Targeted JVM (`SilencedWindowTest.kt`), Android
  (`NotiflowDatabaseTest.kt`), and Flutter (`batch7_performance_refresh_test.dart`)
  tests were added. Automated execution and profiling on device remain pending.

### NF-044: Harden app discovery retries, dormant vault activation, and Reset All coordination

- **Status:** In progress
- **Priority:** Medium
- **Audit findings:** [AUD-UX-004](project-audit.md#aud-ux-004--a-failed-app-scan-can-look-like-an-empty-app-list),
  [AUD-UX-005](project-audit.md#aud-ux-005--parked-rules-can-stay-inactive-after-the-app-is-installed),
  [AUD-UX-006](project-audit.md#aud-ux-006--reset-all-can-overlap-a-backup-action-and-dismiss-another-route)
- **Implemented on `project-audit`:**
  - `AUD-UX-004`: Tracked `_lastLoadFailed` separately from `_loaded` in
    `InstalledAppsCache`, allowed `ensureLoaded()` and `refreshChanges()` to
    retry after failure while retaining the last good app list, and added a
    bounded 30-second full rescan fallback when package-change sequence
    tracking is unavailable.
  - `AUD-UX-005`: Cleared stale `isDormantVault` flags when importing apps
    already installed on the device, made `checkAndActivateDormantApps`
    profile-aware using `appKey`, and invoked dormant reconciliation on resume
    in `MainNavigationShell` after successful app discovery.
  - `AUD-UX-006`: Added a shared `_isDataOperationBusy` guard across Reset All,
    Export, and Import in `SettingsScreen`, and verified `originRoute.isCurrent`
    before popping after Reset All completes.
- **Verification:** Targeted Flutter unit tests (`batch8_ux_resilience_test.dart`)
  were added. Automated execution and device verification remain pending.

### NF-045: Align 30-day retention cutoffs, explain filtered Digest results, and lazily build History app cards

- **Status:** In progress
- **Priority:** Medium
- **Audit findings:** [AUD-PRIV-002](project-audit.md#aud-priv-002--age-cutoffs-differ-between-activity-digest-and-cleanup),
  [AUD-UX-003](project-audit.md#aud-ux-003--a-widget-tap-can-change-a-hidden-tab-or-show-a-filtered-digest),
  [AUD-PERF-005](project-audit.md#aud-perf-005--the-history-app-list-creates-every-card-up-front)
- **Implemented on `project-audit`:**
  - `AUD-PRIV-002`: Applied the 30-day retention cutoff (`nowMs - RETENTION_MS`)
    consistently to `NotiflowDatabase.getDigestJson`, `widgetUnreadCount`, and
    `getDashboardMetrics` so Activity, Digest, Dashboard, and overview widgets
    stay aligned even before idle cleanup runs.
  - `AUD-UX-003`: Updated `ActivityScreen._buildDigestList` empty state to
    detect when retained search or filters hide Digest groups and provide a
    **Show all Digest** action button to clear search and filters in one tap.
  - `AUD-PERF-005`: Replaced the eager `Column` in Apps → History
    (`dashboard_screen.dart`) with a `CustomScrollView` + `SliverList.builder`
    preserving stable `history-app-${app.appKey}` keys and the existing empty
    state on phone and tablet.
- **Verification:** Targeted Android instrumentation test
  (`NotiflowDatabaseTest.kt`) was added. Automated execution and device
  verification remain pending.

### NF-046: Align privacy copy, cache widget schedule/icons across count bursts, and expand roomy widget text scaling

- **Status:** In progress
- **Priority:** Medium
- **Audit findings:** [AUD-PRIV-001](project-audit.md#aud-priv-001--grant-time-and-backup-explanations-cover-different-data),
  [AUD-PERF-004](project-audit.md#aud-perf-004--routine-count-updates-repeat-widget-schedule-and-icon-work),
  [AUD-SCALE-004](project-audit.md#aud-scale-004--launcher-controls-cap-text-enlargement-even-on-roomy-hosts)
- **Implemented on `project-audit`:**
  - `AUD-PRIV-001`: Clarified on-device inspection vs local encrypted
    recording before Notification Access grant in `onboarding_screen.dart`,
    explicitly listed global VIP names and aliases and file-provider handling
    in `selective_backup_dialogs.dart`, and added a next-release public policy
    checklist in `docs/privacy.md`.
  - `AUD-PERF-004`: Added boundary-aware `WidgetScheduleCache` in
    `WidgetSchedule.kt` and bounded `lastUpdateTime`-verified icon caching in
    `OverviewWidgets.kt`, invalidating on schedule/mute boundaries, payload,
    reset generation, access, clock, time-zone, or widget-removal changes.
  - `AUD-SCALE-004`: Added room-aware `QuickMuteWidgetProvider.effectiveFontScale`
    and applied it across `QuickMuteWidgetProvider.kt` and `OverviewControls.kt`
    so roomy hosts honor larger system text sizes (plus API 31+ caption slot
    scaling) while keeping compact hosts bounded and clipping-free.
- **Verification:** Targeted JVM (`WidgetScheduleTest.kt`) and Android
  (`QuickMuteWidgetTest.kt`) tests were added. Automated execution and device
  verification remain pending.

### NF-047: Add non-blocking VIP duplicate-name warning and category manual-assignment impact counts

- **Status:** In progress
- **Priority:** Low
- **Audit findings:** [AUD-FEAT-001](project-audit.md#aud-feat-001--warn-when-two-vips-share-a-matching-name),
  [AUD-FEAT-002](project-audit.md#aud-feat-002--show-the-impact-of-deleting-or-resetting-categories)
- **Implemented on `project-audit`:**
  - `AUD-FEAT-001`: Added `findOverlappingVips` in `global_vip.dart` and a live
    non-blocking overlap notice (`ValueKey('global-vip-overlap-warning')`) in
    `global_vip_sheet.dart` when a VIP name or alias matches another entry
    (case-insensitive, trimmed, including disabled entries, excluding self),
    without blocking Save or silently merging entries.
  - `AUD-FEAT-002`: Added `manualAssignmentCountForCategory` and
    `manualAssignmentCountRemovedOnRestoreDefaults` on `ScheduleRepository` and
    surfaced the affected manual assignment count inside the existing Delete
    Category and Restore Default Categories confirmation dialogs in
    `settings_screen.dart`.
- **Verification:** Targeted Flutter unit and widget tests
  (`batch11_vip_overlap_and_category_impact_test.dart`) were added. Automated
  execution and device verification remain pending.

## Feature roadmap (from Feature_To-Do_List)

### NF-029: Focus Sessions With Goal

- **Status:** To do
- **Priority:** Medium
- **Request:** Start timed focus sessions with a goal label and duration presets/custom duration, live countdown on Dashboard and widget, End early option, end-of-session summary report, and daily/weekly streaks in Insights.

### NF-030: Quiet Events

- **Status:** To do
- **Priority:** Medium
- **Request:** Save dated events (birthdays, anniversaries, meetings, exams) with Dashboard countdown, automatic quiet mode during the event window (respecting VIP breakthrough), pre-event reminders, and post-event Digest catch-up.

### NF-032: Smart Auto Rules

- **Status:** To do
- **Priority:** Low
- **Request:** Observe local muting/usage habits on-device and surface at most one non-spammy suggestion at a time (e.g., recurring night Quick Mute -> schedule rule, noisy low-open app -> History-only), with accept, edit, dismiss, and opt-out controls.

### NF-033: Home Screen Widget Upgrade

- **Status:** Implemented for the agreed scope
- **Priority:** Medium
- **Agreed scope:** Three [home-screen widgets](quick-mute-widget.md) share
  Quick Mute presets, countdown, extend and stop. The 3x1 Quick Mute keeps
  the compact rounded card. The 4x2 Quick Overview adds muted managed apps
  and unread Digest counts. The 4x4 Live Dashboard adds today's silenced
  count, muted app details and the next actual mute or resume.
- **Scope change:** Show live status rather than pinned rule toggles. Focus
  Sessions and Quiet Events are separate roadmap items, not widget controls.

## Settings: About & Updates

### NF-034: Share Notiflow

- **Status:** To do
- **Priority:** Unconfirmed
- **Request:** Let people share Notiflow's Google Play listing from Settings,
  including through messaging apps or by sharing the URL.
- **Proposed approach:** Add **Share Notiflow** below **Rate Notiflow** in
  About & Updates. Use Android's share sheet and offer a way to copy the link.
  Available destinations depend on the apps installed and their sharing
  support, including Instagram.
- **Verification considerations:** Check phone and tablet Settings, light and
  dark themes, the shared Play Store URL, copying, unavailable share targets,
  cancellation and launch failures.

## VIP breakthrough and Signal Digest

### NF-026: Signal Digest Only Important

- **Status:** Removed
- **Priority:** High
- **Request:** Classify silenced notifications offline for importance (VIP, OTP, security, payment, delivery, urgent keywords, repeated-message bursts, and local user feedback) and let users filter Digest to important items.
- **Decision:** Removed for now. VIP breakthrough and ordinary Catch-up Digest remain separate. Existing importance metadata is retained but inactive. See [VIP breakthrough](sender-rules-and-signal-digest.md).

### NF-027: VIP People Breakthrough

- **Status:** Done
- **Priority:** High
- **Request:** Allow selected people or groups to break through app schedules, Quick Mute, and Strict Mode across configured Rules apps.
- **Implementation:** VIP names and aliases are managed globally in Settings and matched against notification names on enabled Rules profiles. Live device verification remains pending. See [VIP breakthrough](sender-rules-and-signal-digest.md).

### NF-028: Digest Delivery Notifications

- **Status:** Removed
- **Priority:** High
- **Request:** Add an **Only if important** option to Daily Catch-up Summary notifications so Digest summaries stay silent unless important silenced notifications are waiting.
- **Decision:** The importance-only option is removed. Ordinary scheduled summaries remain available. See [Catch-Up Digest](catch-up-digest.md).

### NF-031: Per-Contact / Group Rules

- **Status:** Removed
- **Priority:** High
- **Request:** Support per-contact and per-group notification schedules (`ALLOW` / `BLOCK` / `Permanent` / `Always Allow`) evaluated ahead of app-level rules.
- **Decision:** Per-app contact/group schedules were removed in favor of centrally managed VIP names and groups. There are no individual contact/group schedules.

### Follow-up: Scheduled rule templates for Sender Rules

- **Status:** Removed
- **Priority:** Medium
- **Request:** Allow applying saved rule templates when creating per-contact or per-group rules.

### Follow-up: Adaptive importance threshold tuning

- **Status:** To do
- **Priority:** Medium
- **Request:** Tune burst thresholds and keyword sensitivity from local user feedback without off-device telemetry.

### Follow-up: Per-app Digest grouping preferences

- **Status:** To do
- **Priority:** Low
- **Request:** Allow configuring whether an app's Digest entries are grouped by sender or by window.

### Follow-up: Quiet-hours VIP strong-alert override

- **Status:** To do
- **Priority:** Medium
- **Request:** Explore custom ring/vibration escalation for global VIP matches on supported Android channels.
