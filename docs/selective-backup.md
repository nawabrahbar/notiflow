# Selective backup and restore

## Compatibility policy

App categories uses the same body-medium option labels and body-small
supporting text as the export sheet's other optional choices. Import category
and unavailable-section rows use the same typography.

- Accept existing `NOTIFLOW2` encoded files, including older payload schemas.
  Plain JSON files are intentionally no longer supported. Do not modify source
  backup files or local data during inspection.
- Inspect independent sections separately. Unsupported or invalid sections are
  unavailable with an explicit reason; valid sections remain selectable.
  Unreadable containers and unrecognized outer formats still stop import.
- Unknown sections and unsupported section versions are reported, not restored.
  Missing sections never clear local data. Dependent rules require valid apps.
- Primary and Dual Apps must not be matched by package name alone. Missing
  `userId` identifies the primary profile; unmatched Dual copies must not be
  silently restored into a primary app.
- App categories are an optional export/import section. Categories and manual
  assignments remain shared between copies, as in current local storage.
  Import merges without deleting local categories: matching names reuse the
  local category and icon, conflicting IDs are remapped, and existing manual
  assignments win. It does not reproduce deletions of built-in categories.
- Global VIP names, aliases and enabled states are included in exports.
  Importing them is optional and initially unchecked. When selected, the Rules
  Merge/Replace choice also applies to the complete global VIP list: Merge
  updates matching IDs and adds others; Replace replaces the entire list,
  including with an empty list. This is independent of selected Rules apps.
  Older non-selective restore paths leave existing global VIPs unchanged.
  Removed per-app sender rules and signal-importance preferences are not
  included in this backup format.
- A single source Dual copy maps to a single detected destination copy of the
  same app, even if their profile numbers differ. Missing or ambiguous copies
  and their rules are disabled. Activity containing an unmatched profile is
  unavailable as a section because its linked coverage cannot be safely split;
  independent rules, settings, categories and Insights remain available.
- These rules cannot change import behavior in already-installed older apps.
- The legacy rules file-picker helper decodes the same encoded export before
  importing it; plain JSON files are rejected without applying changes.

Focused regressions cover older encoded files, plain JSON rejection,
unsupported/invalid independent sections, categories-only restoration, category
merge persistence and Reset All, native-failure rollback, primary/Dual rule
separation, destination-profile mapping, unmatched copies and selection/review
UI. These checks do not establish process-death atomicity or all OEM profile
layouts. File inspection never changes the source backup.

**Status:** Selective flows are connected in Settings and onboarding. Version-2
exports encode only selected optional sections; import validates files before
showing per-section/app choices, merge/replace controls and confirmation. Rules
and Settings persist through Flutter; Activity and Insights restore through one
SQLite transaction. Device/emulator execution and end-to-end failure/restart
recovery have not been verified. A process death between preference persistence
and the native SQLite transaction can leave the two stores at different restore
stages; this remains a known limitation.

**Documentation protocol:** [documentation-protocol.md](documentation-protocol.md).

## Goal

Let users choose what to include in a portable `.notiflow` backup and what to
restore, without silently replacing unrelated data. Support both Settings and
first-time onboarding.

## Scope and non-goals

The feature adds selective export, file inspection, selective import and
conflict reporting. It must preserve existing rule restore and dormant-vault
behavior. It does not add passwords, secure encryption, automatic cloud
backup, notification replay, or a new main navigation tab.

Existing encoded imports remain readable; plain JSON imports are unsupported.
The flow imports only selected app
rules and data. Insights are exportable only when explicitly selected; source
coverage is not applied on restore because the database tracks only
destination-wide collection coverage.

Sensitive-content detection applies to newly recorded notifications, not
restored Activity. Older records and backups may contain sensitive text;
imports retain that text, and future exports include the stored content.
See [Privacy](privacy.md) for detection limits.

App category definitions and manual assignments are included only when
**App categories** is selected, independently of Settings. Import leaves
categories unchanged when that section is absent or unchecked.

## Entry points and interaction

These are functional requirements; exact visual styling and wording are
proposals to fit existing phone/tablet, light/dark and accessibility patterns.

| Place | Control or action | Expected behavior |
| --- | --- | --- |
| Settings → Backup & Data | Export backup | Open export choices first, then the system save picker after confirmation. |
| Settings → Backup & Data | Import backup | Open the system file picker, inspect the file, then show import choices before changing anything. |
| First-time onboarding | Import backup | Use the same inspection, selections, merge/replace semantics and result summary, while preserving the onboarding continuation. |
| Export choices | Required rules and saved rules | Checked, visibly locked, with an explanation; the user cannot uncheck them. |
| Export choices | Optional Settings, Insights, Activity categories and App categories | Initially unchecked; selecting one does not silently select unrelated content. Explain Activity category overlap. |
| Import choices | Required sections available in file | Show as required if present, with per-app rule selection as described below. An absent section is not invented. |
| Import choices | Optional sections and categories | Initially unchecked; show only available data or clearly disable unavailable choices. Provide separate app selection for rules and optional data. |
| Selections | Select all / deselect individual apps | Provide bulk selection and individual control. Select-all for rules is a proposal, not an approved default. An empty selection must never mean “all.” |
| Import choices | Merge or Replace | Make the choice and scope visible for each selected section; do not silently apply a default that deletes data. |
| Confirmation | Confirm or Cancel | Describe effects before committing; cancel, Back, dismissal or picker cancellation changes nothing. |
| Result | Summary / Done | Show imported, retained, skipped and conflicting items and reasons; let the user leave normally without exposing message contents. |

Use scrollable, screen-reader-accessible controls, visible keyboard focus,
clear disabled states and labels that do not depend on color. Respect small
screens, larger text, safe areas, tablet widths, dark/light themes and normal
system Back behavior. Don't expose a destructive action as the only way out.

## Data selection examples

| Example | Selection | Expected result |
| --- | --- | --- |
| History-only notification that was silenced | History and Silenced | Export one event, with both its History source and silenced status preserved. |
| Same notification | History only, or Silenced only | Export it once: either matching selection is sufficient. |
| Silenced event in a Digest | Digest and Silenced | Export one event and the necessary Digest association; do not count it twice. |
| Rules plus Insights, no logs | Insights only among optional sections | Export aggregate counts and coverage, not notification text. |
| Rules plus logs, no Insights | Relevant Activity categories only | Export selected events; do not derive and add aggregate Insights totals. |
| Backup contains a section that user leaves unchecked on import | Section not selected | Do not import it, delete existing data in it, or change its settings. |
| Backup has no saved-rule section | Rules are available | Import selected available rules; don't clear local saved rules merely because the section is absent. |

Activity categories are shown as independent unchecked options; there is no
parent checkbox. The import sheet also identifies when Activity is absent or
has no available categories; absent data cannot be selected. Replacement is
limited to per-profile (`packageName` + `userId`), per-category first-to-last
event times represented in the backup and preserves records belonging to other
profiles or unselected categories. Older backups whose Activity `ranges` omit
`userId` cannot safely perform destructive replacement, so the import sheet
disables **Replace** and restricts them to non-destructive **Merge** (enforced
in both Dart and native restore). Empty represented ranges do not clear local
data.

The Insights Apps section follows Activity and identifies when Insights was
not included. If present, Insights can be selected independently by app. Empty represented ranges do not clear local data. Do not

The selection and review sheets use the import summary's themed icon,
rounded section surfaces and action styling. They remain scrollable, and
review groups the selected scope into independently expandable cards while
keeping replacement and privacy warnings outside them. Back on review
returns to the selection sheet with the previous choices intact; dismissing
either sheet cancels the import without changing data. Sections without an
effective selection say "None selected" without suggesting a merge or replace. Empty represented ranges do not clear local data. Do not
assume that selecting Digest exports only a detached copy of data: its
underlying event and relationship are required for an accurate restore.
Digest exports retain each included event's read state. Older backups without
that field use the window's reviewed state. Digest export continues to include
ended windows only; an active window is not included until its release minute.
Suppressed group-summary revisions are excluded from exported Activity events
and coverage ranges so previously hidden summaries do not reappear on restore,
while genuinely newer revisions export normally. Merging Digest from the same
backup after an earlier Silenced-only import reconnects an existing unlinked
event (`window_id IS NULL`) to its restored Digest window without overwriting
existing links or newer local review state. Optional Activity and Insights
writes commit before Flutter rule activation so a failed optional restore does
not prematurely cancel or release live notifications, and Settings keys are
written only when Settings is selected for import.

Backup sheets share their heading, section heading, panel, and action styles
with the applicable Clear Activity and Move In sheet elements.
The import-complete and Apply Rules result sheets share their result heading.

App selections, review lists, replacement ranges, and completion sections show
the app icon beside its display name. Icons come from the current device; when
an icon is unavailable, an initial (or `?` for an unavailable name) is shown.
Completion lists identify selected apps, not per-app restoration results.
In Review restore, saved rules and selected Activity categories appear as
individual icon-led rows, and mode labels use the same font size as app names.

## Export

Before opening the system save picker, show a selection bottom sheet with checkboxes:

- **Rules, managed apps and saved rules:** selected and required; users cannot
  uncheck these. Include the app information needed to restore rules and handle
  apps not installed on the destination.
- **Global VIPs:** always included in exports, with names and aliases. The
  confirmation warns that backups can reveal these names.
- **Settings:** optional and unchecked by default. The current backup includes
  unmanaged-app behavior, VIP bypass, the default schedule mode and 12/24-hour
  preference. Treat these four as one selection; when selected for import,
  replace their current values together.
- **Insights:** optional and unchecked by default. Include the retained
  per-app, hourly counts and enough coverage information to describe gaps
  honestly, subject to the 30-day retention limit.
- **Activity log:** optional and unchecked by default. Let users choose
  History, Digest, Silenced and Allowed. Show the selectable categories clearly
  under the Activity option.

The backup categories overlap: a History event can also be Silenced or Allowed,
and Digest uses underlying silenced Activity events. The Activity screen's
Allowed filter excludes History entries. Include a matching event once
if **any** selected category includes it. Include the information needed to
reconstruct selected Digest entries without exporting the same event twice.
The selection sheet must explain that an item can belong to multiple
categories; do not imply they are independent sets.

Explain that notification logs can contain private text and sender information,
and that users are responsible for keeping the backup safe. Canceling the
sheet or file picker must not create a backup or change local data.

## File format and privacy

- The user does **not** want a backup password. Use a portable, Notiflow-readable,
  non-plain-text format so exported JSON is not immediately readable.
- This is **obfuscation, not secure encryption**. A person with the file and
  knowledge of the format or app can recover its contents. Do not promise
  confidentiality, describe it as password-protected, or claim only Notiflow
  can decode it. Display a concise privacy warning before exporting sensitive
  data.
- The file must be restorable on another phone without relying on a device-only
  key. Never embed a shared key and market it as secret.
- Encrypting the local Activity, Digest and Insights database does not encrypt
  an exported `.notiflow` file. Treat exported backups as sensitive.
- Keep existing encoded `.notiflow` backups importable. Version the new
  envelope and data sections, and report unsupported or malformed versions
  clearly. Validate before applying any changes.
- The encoded file limit is 5 MiB and decoded JSON limit is 20 MiB. Android's
  picker enforces the encoded limit while reading, including providers that
  don't report file size. Selected export that exceeds a limit fails before
  opening the save picker.
- A user-chosen destination or cloud storage provider may upload the file.
  Notiflow does not itself need a server or automatic upload.

## Import

Use the same choices in Settings and onboarding:

1. Pick a file, decode it and validate it without changing local data.
2. Show what sections are available. Rules and saved rules are required **if
   present**. Optional Settings, Insights and Activity categories are unchecked
   initially and cannot be selected if absent.
3. Allow app selection for rules. Select-all is the proposed default. Separately
   allow independent app selections for Activity and Insights; rule selection
   must not silently determine either optional-data selection.
4. Let the user choose **Merge** or **Replace** for rules and for each selected
   optional data section. Explain the scope before confirming. Nothing outside
   the sections and apps explicitly selected for import may be deleted.
5. Continue to offer the existing choice for uninstalled apps, including the
   dormant vault where applicable. Explain what happens to selected optional
   data for those apps; do not silently discard it.
6. Show a final confirmation describing selected sections, apps, merge or
   replacement, and any destructive changes. After import, summarize restored,
   skipped and conflicting items, including old data and overlap.

An existing rules-only backup should remain usable, with no optional sections
invented. Preserve the existing import summary and vault behavior while
extending it to describe the new results.

### Rules and saved rules

- **Merge:** keep existing rules and add only non-conflicting imported rules.
  Treat schedules whose active times overlap for the same app as conflicting,
  skip them and report the conflicts. Users can exclude individual apps from
  the import.
- **Replace:** replace rules for selected apps only, after confirmation; leave
  other apps untouched.
- For saved rules, even when replacing app rules, keep existing saved rules and
  add only non-conflicting ones; report skipped conflicts.
- Report saved-rule conflicts as well. Define stable identities and conflict
  detection for apps, schedules and templates before implementation. In
  particular, do not depend solely on device-local IDs or create duplicates
  on repeated imports.
- A section absent from an older file must not cause existing local data to be
  cleared. Treat genuinely empty, explicitly selected sections separately from
  absent sections and make destructive consequences clear.

### Activity and Digest

- Import only selected categories and apps, deduplicating overlaps between the
  selected categories. Restored records should retain their source, status,
  timestamps and relevant Digest associations.
- Restore old Digest entries **silently**: do not schedule or emit new Digest
  notifications merely because historical entries were imported. Do not revive
  active snoozes or change current notification delivery.
- Skip records older than 30 days and report them. Handle uninstalled apps
  without pretending their notifications are currently active.
- Merging the same backup repeatedly must not duplicate records when a stable
  identity is available. Define and document how to handle legacy records
  without reliable identities; matching message text alone can mistake two
  real messages for one. Skip uncertain items and report them rather than
  silently dropping or duplicating data.
- Replacement must delete only the explicitly selected app/category scope.
  Because categories overlap, define which records and Digest relationships
  will be affected and show this before confirmation. If an event also belongs
  to an unselected category, keep it to protect that unselected category.
  Limit replacement to the time range represented in the backup and explain
  that range before confirmation; do not clear the entire retained log.

### Insights

- Import only buckets within the last 30 days; report older buckets skipped.
- On **merge**, if the device and backup both contain a bucket for the same app
  and hour, **keep the device's bucket** and report the skipped backup bucket.
  Adding both might count the same activity twice. This conservative policy may
  also skip genuinely different activity, so explain the tradeoff.
- On **replace**, replace only hours present in the backup for the chosen
  apps, after confirmation; keep all other hours and unselected apps.
- Preserve truthful collection coverage. Imported counts do not prove continuous
  collection on the destination or fill unknown gaps. Keep timestamps and
  time-zone behavior consistent with the Insights report.
- Importing logs must not automatically generate Insights totals, and importing
  Insights must not recreate notification details. They are separate sections.

## Safety and compatibility

- Review the entire file and selection before modifying the database, rules or
  preferences. Use transactional or staged restoration with explicit error
  reporting so a failure does not silently leave a partial import.
- Do not import backup data into settings or log sections that the user did not
  select. Applying imported rules must not trigger an immediate Digest or
  otherwise replay old notifications.
- Account for existing temporary overrides, running rule windows and held
  notifications when rules or logs are replaced. Preserve current behavior
  unless the user explicitly selects a relevant change.
- Never display full message contents in the import summary or logs; show
  section names, app names, counts and conflicts instead.
- Update privacy wording and existing Insights documentation: Insights counts
  become **optionally exportable**, replacing the previous decision that they
  are never included in backups.

## Resolved choices and remaining constraints

**Confirmed choices now implemented:** Activity and Insights have separate
app pickers; all optional sections/categories start unchecked; rules and saved
rules remain included; Settings are grouped; replacement protects unselected
Activity categories and is bounded to represented app/category ranges; the
encoded/decoded limits are 5/20 MiB; malformed selected sections block import.
Historical Digest windows use a skipped/handled state and do not enqueue a
notification.

The completion sheet reports restored apps and rules, saved rules, selected
Settings, Activity and Insights results, including skipped conflicts and
source-device coverage that could not be applied. Activity and Insights app
names identify the selection, not per-app restoration counts. A successful
import does not show a toast; a failed import shows a controlled format error
when available, otherwise “Import failed”. Unavailable sections are explained
before confirmation and are not treated as a failed import of valid selections.

**Known limitations requiring follow-up:** Preferences and SQLite are separate
stores. Runtime SQLite failure rolls back the just-written preferences, and the
SQLite operation itself is transactional, but abrupt process death between
stores is not journal-recovered. Imported Insights bucket counts are restored,
but source coverage is reported as skipped to avoid asserting collection on
this device. Older backups without persistent event identities cannot be
reliably deduplicated; events missing an identity are skipped and counted.
Activity and Insights backup/restore are Android-only; other platform
implementations report unsupported optional-data operations instead of silently
discarding the user's selection.

## Implementation map

- `lib/data/repositories/schedule_repository.dart`: creates encoded v2 exports
  with only selected optional sections and coordinates validated, selected
  imports. A missing schedules section cannot trigger replacement. Settings
  preferences are restored only when selected; native optional-data failure
  rolls the Flutter configuration back at runtime.
- `lib/data/services/backup_codec.dart`: implements the `NOTIFLOW2:` portable
  compressed encoding, decoded and encoded size limits, and older encoded
  decoding. The format is not encryption.
- `lib/data/services/backup_inspection.dart`: independently validates sections,
  records unavailable-section reasons, and validates rule dependencies and
  optional Activity, Digest, Settings and Insights sections before any changes.
- `lib/domain/engine/backup_rule_planner.dart`: plans selected-app merge or
  replace, conflict reporting, overnight overlap and saved-rule preservation.
- `lib/presentation/screens/settings_screen.dart`,
  `lib/presentation/screens/import_rules_screen.dart` and
  `lib/presentation/widgets/selective_backup_dialogs.dart`: provide export
  choices and privacy warning, shared Settings/onboarding import selection,
  merge/replace controls, a scope confirmation and a result summary.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt`:
  Activity, Digest and Insights storage; history and Digest records are
  interrelated. Database version 5 assigns each Activity row and Digest window
  an opaque persistent backup identity, including existing rows during upgrade.
  These identities persist across updates on the originating device, and
  exported identities allow repeated imports of the same backup to deduplicate.
  Legacy rows receive a new identity only on the source device; separate
  historical exports without identities cannot be reliably deduplicated. The
  snapshot includes only requested optional sections, bounded to retained data,
  and includes selected Activity records once. It records per-app/category
  first and last exported event times as replacement bounds; empty selections
  produce no bounds and do not clear records. Bounds do not prove continuous
  collection. Digest windows are included only when Digest is selected and have
  ended; held notifications are excluded. Imported source coverage is not
  merged into the destination-wide collection record.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/AndroidNotificationBridge.kt`:
  connects the system file picker and snapshot/restore APIs; picker reads are
  bounded to 5 MiB even when the provider does not report a file size.
- `docs/weekly-focus-insights.md`, `README.md` and `PRIVACY_POLICY.md`: document
  optional Insights backups, Activity privacy implications and the fact that
  exported files are encoded but not encrypted.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt`:
  Activity, Digest and Insights storage; history and Digest records are
  interrelated. Database version 5 assigns each Activity row and Digest window
  an opaque persistent backup identity, including existing rows during upgrade.
  These identities persist across updates on the originating device, but
  the user-facing export and import preserve these identities, allowing
  repeated imports of the same backup to deduplicate. Legacy rows receive a
  new identity only on the source device; separate historical exports without
  identities cannot be reliably deduplicated. The snapshot includes only
  requested optional sections, bounded to retained data, and includes
  selected Activity records once. It records per-app/category first and last
  exported event times as proposed replacement bounds; empty selections produce
  no bounds and must not clear records. Bounds do not prove continuous
  collection. Digest windows are included only when Digest is selected and
  have ended; held notifications are excluded. Imported source coverage is not
  merged into the destination-wide collection record.
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/AndroidNotificationBridge.kt`:
  system file picker, current 5 MB read limit and internal snapshot bridge.
- `docs/weekly-focus-insights.md`: current Insights retention and coverage.

## Verification status and remaining device checks

The focused Flutter backup logic tests, Settings import-flow widget test across
light/dark phone/tablet layouts, Android debug APK build and Android
instrumentation-test compilation have passed. Instrumentation tests have not
been run on a device or emulator, as device testing was deferred. These checks
do not establish cross-device restore or abrupt-process-death recovery.

- Test both entry points and old encoded rules-only files, plus new files with
  every optional section absent, present, selected and unselected.
- Test overlaps between History, Silenced, Allowed and Digest, including
  repeated imports, selected apps, absent sections, and uninstalled apps.
- Test rule and saved-rule conflicts, merge versus replace, and confirm
  unselected apps and sections remain untouched.
- Test overlapping Insights buckets, retention boundaries and incomplete
  coverage; verify log import does not inflate Insights.
- Test malformed, unsupported, truncated and oversized files; cancellation
  and failed SQLite writes must leave existing data intact. Process-death
  recovery between stores is a known gap, not a verified guarantee.
- Verify portable cross-device restore, warnings about readable/decodable data,
  silent Digest restoration, accessible checkboxes, and clear results.

## Detailed scenario matrix

These are known acceptance and failure scenarios, not a claim that every
possible scenario has been identified. Examples use invented app names and no
real notification content.

### Export selection, file writing and privacy

| Scenario | Action / condition | Expected outcome |
| --- | --- | --- |
| Required defaults | Open export with configured apps and saved rules. | Required entries are checked and locked; optional entries are unchecked. |
| Rules only | Leave all optional entries unchecked and save. | File contains required data only; no logs, Insights or optional settings. |
| Optional sections | Select Settings, Insights or an Activity category individually. | Only explicitly selected optional data and required relational metadata are included. |
| Overlap | Select History and Silenced for an event in both. | Event appears once with correct classification, not twice. |
| Digest relationship | Select Digest for a silenced event, with or without Silenced selected. | Restore has the necessary window association and no duplicate event. |
| No activity | Select a valid but currently empty category. | Export succeeds with a clearly representable empty section; it is not misrepresented as data. |
| Cancel choices | Dismiss, press Back or Cancel before saving. | No file is written and nothing changes on-device. |
| Cancel file picker | Confirm selections, then cancel system picker. | No success message or app-data mutation. |
| Save failure | Provider denies access, runs out of space or fails while writing. | Show failure; do not report success or leave an apparently valid partial backup. |
| Large export | Selected data exceeds the supported import limit. | Warn or prevent creation of an unimportable file; don't truncate silently. |
| Privacy | Select Activity containing message content. | Warn that the file can be decoded, may contain sensitive text and is the user's responsibility to protect. |
| Portability | Export on one device and import on another. | No password or device-only key is needed; content and selected sections are preserved. |
| Unchecked data | Search decoded test file after a rules-only export. | No unselected message text, Insights counts or optional settings are present. |

### Import inspection and controls

| Scenario | Action / condition | Expected outcome |
| --- | --- | --- |
| Old encoded backup | Select a valid existing encoded rules-only file. | Detect available sections and restore through the choices flow without inventing optional content. |
| Plain JSON | Select an old plain JSON file. | Show an unsupported-format message without writing local data. |
| Partial compatibility | Include a malformed or unsupported optional section alongside valid rules. | Disable that section with its reason; valid sections remain selectable. |
| App categories | Select categories with conflicting names, IDs and assignments. | Merge, preserve existing names/icons/assignments, remap colliding IDs and persist the result. |
| New backup | Select a valid new file with optional sections. | Show only its available sections; optional choices begin unchecked. |
| Bad file | Empty, truncated, malformed, corrupt or unrelated file. | Explain failure; make no changes and retain existing data. |
| Unsupported version | Select a newer, unrecognized format. | Explain incompatibility; do not reinterpret or partially apply it as an older format. |
| Oversized input | Select a file beyond the supported limit, including one with no declared size. | Stop safely, report the limit, and leave all existing data unchanged. |
| Missing versus empty | Section absent versus explicitly present but empty. | Absence cannot clear local data; any destructive empty replacement must be explicitly understood and confirmed. |
| Deselect all apps | User excludes every app from a picker. | Never treat an empty selection as “all”; follow the resolved UI decision and show the outcome clearly. |
| Uninstalled app | Backup contains an app missing on the destination. | Offer existing vault/exclusion handling; summarize the choice and preserve selected optional data according to the resolved policy. |
| Cancellation | Cancel picker, inspection, selection, conflict handling or final confirmation. | No changes, no success summary and no background restore. |
| Invalid selection | Select a section unavailable in the file or attempt a prohibited combination. | Prevent the action and explain why; don't substitute another selection. |
| Onboarding | Complete or cancel import during onboarding. | Use the same data choices without losing the normal onboarding path or creating duplicate navigation. |

### Merge, replace and consistency

| Scenario | Action / condition | Expected outcome |
| --- | --- | --- |
| Rule merge | Selected app has existing and new non-conflicting rules. | Preserve existing rules, add eligible new rules, report conflicts. |
| Rule replace | Select one app and choose Replace. | Replace only the explicitly confirmed rules for that app; other apps remain unchanged. |
| Rule conflict | Existing and incoming rule represent the same rule but differ. | Keep the local rule on merge; report the incoming conflict. |
| Saved-rule conflict | Incoming saved rule conflicts with local saved rule. | Report it; follow the resolved template conflict policy without silent global deletion. |
| Optional app selection | Choose different app sets for rules and optional data. | Each selection applies only to its own scope. |
| Repeat import | Import the same data twice using Merge. | Do not duplicate records when reliable identities are available; report unresolved identity conflicts. |
| Distinct equal text | Two genuine notifications have identical text. | Do not automatically collapse them solely because their text matches. |
| Insight overlap | Device and backup both have one app/hour bucket. | Retain device bucket and report skipped backup data; do not add them. |
| Insight non-overlap | Backup has a recent app/hour absent locally. | Import selected bucket once and preserve applicable coverage limitations. |
| Retention | Backup contains records or buckets outside 30 days, including the boundary. | Apply a defined cutoff consistently, skip and report old data; never silently extend retention. |
| Shared records | Replace one Activity category whose events also belong to another. | Apply only the agreed replacement scope, warn about affected shared events/Digest, and preserve everything outside it. |
| Digest restore | Import historical Digest into a device with a running rule. | Restore silently; don't post a new Digest or replay old notifications. |
| Concurrent event | A notification arrives while import is being prepared or applied. | Do not silently overwrite it; serialize or detect the change and preserve it according to the confirmed scope. |
| Cross-store failure | Rules apply but database write fails, or the process dies mid-restore. | Recover or report the exact outcome; never present partial application as complete success. |
| Restore summary | Any conflict, skipped old item or overlap occurs. | Summarize counts and reasons without exposing private message contents. |
| Clear after restore | Clear Activity or Insights independently after successful restore. | Follow each existing clear action's documented scope; don't erase the other section accidentally. |
| Reset and backup | Export optional Insights, then Reset All or restore. | Reset follows its own confirmation; restore only imports sections selected for that operation. |

### Compatibility and presentation

| Scenario | Action / condition | Expected outcome |
| --- | --- | --- |
| Android versions/providers | Use supported system document providers, including unknown size and permission denial. | File operations follow provider contracts and surface errors. |
| Time change | Import near midnight, a time-zone change or repeated DST hour. | Use a documented bucket identity and cutoff; don't silently merge distinct hours. |
| Accessibility | Keyboard, screen reader, large text, narrow phone or tablet. | Labels, states, selections and actions remain usable; no inaccessible clipped controls. |
| Theme | Open every flow in light and dark mode. | Text and state indicators remain legible. |
| Format integrity | Modify or truncate an obfuscated file. | Detect invalid data as far as the format permits; do not claim cryptographic authenticity without it. |
| Regressions | Export/import existing configuration and vault cases. | Existing supported rules, onboarding, summary and uninstalled-app behavior remain correct. |
