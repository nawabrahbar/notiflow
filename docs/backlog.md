# Notiflow backlog

Planning backlog for development agents. Items describe requested work, not
implemented behavior. IDs remain stable when items are updated or regrouped.
New items start as **To do**; development agents update status as work
progresses. Available statuses: **To do**, **In progress**, **Done**, **Blocked**.
Preserve existing statuses when editing other fields. Priorities marked
**Unconfirmed** need a user decision.

## Dashboard and Android home screen

### NF-001: Quick Mute home-screen widget

- **Status:** Done
- **Priority:** High
- **Request:** Offer an Android home-screen widget for the Dashboard's
  all-app Quick Mute. The final widget presets are 15m and 30m.
- **Context:** The existing Dashboard control uses a shared temporary mute;
  paused apps and recognized call notifications have exceptions. See
  [Dashboard and Activity UI](dashboard-activity-ui.md) and
  [App Features](../APP_FEATURES.md).
- **Dependencies:** Existing Quick Mute behavior and Android widget/launcher
  support; OEM background timing and live interactions need verification.
- **Confirmed behavior:** A 3x1 Android widget with resizing disabled, subject
  to launcher support.
  Show 15m and 30m presets while inactive; the widget's original 1h preset was
  removed by user request without changing Dashboard presets. Remove the widget
  heading and subtitle. Keep the countdown inside the red End now button beside
  +15m while active, and remove the seek bar. The compact card contains no
  title; the launcher decides whether to display its **Notiflow Quick Mute**
  name below it. Share state with Dashboard in both
  directions and preserve existing Quick Mute exceptions. Missing Notification Access guides
  to setup rather than reporting a successful mute.
  Keep paused-bell preset icons when space permits and Dashboard-matched red
  styling for End now.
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

- **Status:** To do
- **Priority:** High
- **Request:** Add a toggle under **Settings → Privacy & Security** for the
  sensitive-content protection introduced in NF-005.
- **Confirmed behavior:** Protection is on by default: detected sensitive
  content is redacted before recording. When the user turns it off, newly
  recorded sensitive content is not redacted by that protection. Show a
  warning and require confirmation before turning protection off.
- **Context:** NF-005 retains notification events with detected sensitive
  content redacted; detection cannot be guaranteed to catch everything.
  Changing the toggle does not imply recovering previously redacted content.
- **Dependencies:** NF-005 redaction and a persisted setting; follow the
  [Reset All protocol](reset-all-protocol.md).
- **Open questions:** Warning wording and presentation.
- **Verification considerations:** Check the default, both toggle states,
  cancellation and confirmation, persistence across restart and Reset All, and new notification capture
  through rule-based and History-only paths. Check updates, Activity, Digest
  and exports; make failures visible and avoid exposing real sensitive data
  in tests. Existing records and notification delivery must not change.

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
  Clearing Digest includes active windows, preserves Activity, Insights and
  held notifications, and permits later notifications to appear again.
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
