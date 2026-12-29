# Settings Layout and Navigation

**Status:** Implemented and widget-tested with mocked `com.notificationhandler/bridge` calls. Final verification results and remaining device checks are recorded in [Testing](testing.md). TalkBack checks remain pending.

**Documentation protocol:** [documentation-protocol.md](documentation-protocol.md).

---

## 1. Status and purpose

The Settings tab previously rendered all sections (Focus Shield, Saved Rules, Rules Backup & Portability, Triage & Automation, Catch-up Digest, Weekly Insights, On-Device Integrity, What's new, Rate Notiflow, Danger Zone, and version/diagnostics) in one long scrolling column. As sections grew, locating specific controls required significant scrolling on phones and portrait tablets.

- **Intended audience:** Contributors maintaining `SettingsScreen`, related feature documentation, and Settings widget or integration tests.
- **Goal:** Organize Settings into a WhatsApp-style **Hub → Sub-Pages** hierarchy on phones and portrait tablets (`< 900 dp`), and a **Master-Detail Split View** on wide tablets (`>= 900 dp`), while keeping Focus Shield access visible at the top and adapting every surface to Notiflow's light and dark themes.
- **Explicit non-goals:**
  - Changing underlying rule, backup, digest, insights, rating, update, or Reset All business logic.
  - Adding a search bar, extra bottom-navigation tab, or user account/profile section.
  - Removing or renaming existing inner-control `ValueKey` identifiers used by automated tests.

---

## 2. Decisions

- **Breakpoint split at `900 dp` (`LayoutBuilder` `constraints.maxWidth`):**
  - `< 900 dp` uses the single-column Root Hub and pushes `_SettingsCategoryPage` via `MaterialPageRoute` when a category row is tapped.
  - `>= 900 dp` uses a two-pane Master-Detail Split View (`340 dp` left master pane, `1 dp` vertical divider, `Expanded` right detail pane).
  - Within `< 900 dp`, `isTablet` (`constraints.maxWidth >= 600`) still selects tablet card styling, spacing (`32 dp` vs `20 dp` horizontal padding), circular icon containers, and the tablet `About & Updates` cards (`Diagnostics & System Metrics` and the detailed version card).
- **Seven top-level categories (`enum SettingsCategory`):**
  `savedRules`, `appCategories`, `notifications`, `appearance`, `backupAndData`, `privacy`, `about`.
- **`initialCategory` parameter:** `SettingsScreen` accepts `SettingsCategory initialCategory = SettingsCategory.savedRules` (and `openInitialCategory`), initializing `_selectedCategory` in `_SettingsScreenState` for wide-tablet initial selection or opening the category sub-page directly on phone.
- **App Categories management:** All Categories → Manage opens the same category page and header used by Settings → App Categories below 900 dp, or selects it in the existing wide-tablet split view. The count sits beside the heading, with an anchored Sort dropdown on the right. Add category stays first. Each category's menu shows icons before Move In, Edit and Delete. Custom order swaps the menus for drag handles and Sort for Cancel and Save. See [App Categories](app-categories.md).
- **Focus Shield pinned on the root/master surface:** Notification Access status (`Focus Shield Active` / `Focus Shield Paused`) and `Manage Notification Access` remain visible immediately upon opening Settings rather than buried inside a category.
- **Social links at the root/master bottom:** A centered, single-line row of Instagram and Threads brand icons appears after the category selector on phones, portrait tablets, and the wide-tablet master pane, with **Follow for updates!** centered below. Each icon sits in a 36 dp tile with a 48 dp touch target. The icons have accessible names/tooltips and open their corresponding allowlisted profiles through the Android bridge; a launch failure is reported with a warning toast. No profile URLs are shown, and the icons do not appear on category sub-pages.
- **Privacy audit:** The audit sheet explains that new recorded content is checked locally, detection cannot catch everything, and existing Activity and imported backups are not changed.
- **Privacy information cards:** Three separate cards explain sensitive-content
  detection and its limits, Activity retention and deletion, and unencrypted
  portable backups. **Open Activity** switches the existing shell to Activity's
  All filter, or opens a shell on Activity when Settings is standalone. It does
  not delete data; the user must choose and confirm a Clear Log action.
- **Privacy Policy:** The About & Updates card opens the public policy at
  `https://nawabrahbar.github.io/notiflow/` using an external app. If no app can
  open it or Android blocks the launch, a warning toast is shown.
- **Attention dot without duplicate badge text:** When `POST_NOTIFICATIONS` permission is missing and either summary notification toggle is active (`_digestSettings != null && !_digestSettings!.permissionGranted && (_digestSettings!.enabled || (_digestSettings!.weeklyInsightsEnabled && (_insightsEnabled ?? true)))`), the **Notifications & Behavior** category row shows an `8×8` circular error-colored dot (`p.error`). The **Daily Catch-up Summary** and **Sunday Insights Summary** rows show only `NEEDS PERMISSION` when permission is missing; neither shows an `ALLOWED` badge. The conditional `settings-digest-allow` action appears only where permission is needed.
- **Version entry placement:**
  - The `< 900 dp` Root Hub contains the Focus Shield card and category rows, with no version/update footer.
  - Phone (`< 600 dp`) **About & Updates** sub-page shows **What's new**, **Rate Notiflow**, **Privacy Policy**, **Open-source Licenses** (`settings-licenses`), and the compact `_buildPhoneFooter` (`settings-version-footer`) with app version, update action / conditional **Open Google Play**, and the privacy tagline.
  - Tablet (`>= 600 dp`) **About & Updates** detail view shows **What's new**, **Rate Notiflow**, **Privacy Policy**, **Diagnostics & System Metrics**, and `_buildVersionCard` (`settings-check-updates`, `settings-licenses`, app version, privacy details, and conditional **Open Google Play**).
- **Version footer wrapping at large text scales:** `_buildPhoneFooter` uses a centered `Wrap(spacing: 6, runSpacing: 2)` for `Notiflow` and `_versionLabel` instead of a `Row`, preventing right-edge `RenderFlex` overflow at `2.0x` text scale on `390 dp` phones when `_versionLabel` is `'Version unavailable'`.
- **Pending verification:** Physical Android phone/tablet checks, TalkBack navigation order, and `360 dp` phone widths at `1.4x`+ text scaling remain to be tested on real devices.

---

## 3. Entry points and layout

### Entry point
- Hosted as Tab 4 (`Settings`) inside `MainNavigationShell` (`lib/presentation/screens/main_navigation_shell.dart`), or opened standalone with `showBackButton: true` (renders `StitchHeader(title: 'Settings')`).

### Layout 1: Phone & Portrait Tablet Root Hub (`constraints.maxWidth < 900`)
Top-to-bottom `ListView` inside `HeaderScrollTransition` (padding `20, 12, 20, 32` on phone `< 600 dp`; `32, 16, 32, 40` on portrait tablet `600–899 dp`):
1. Conditional `AppUpdateNotice(controller: _updates)` (when `widget.updateController == null`).
2. Focus Shield card (`_buildEngineSection(p)`):
   - Phone (`< 600 dp`): compact card with shield status icon, `Focus Shield Active` / `Focus Shield Paused`, `ACTIVE` / `NEEDS ACCESS` pill, explanatory text, and `Manage Notification Access` (`settings-manage-access`).
   - Portrait tablet (`600–899 dp`): labeled `ENGINE & BACKGROUND SERVICES`, full-width card with `System IPC connection nominal` / `offline` indicator and `Manage Notification Access` (`settings-manage-access`).
3. Grouped Category Card (`_cardDecoration(p)`, `clipBehavior: Clip.antiAlias`) containing the 7 category rows separated by `16 dp` inset horizontal dividers.
4. Centered Instagram and Threads brand buttons on one line, with **Follow for updates!** below. Their accessible labels identify the platform; tapping opens the profile.
### Layout 2: Pushed Category Sub-Page (`_SettingsCategoryPage`, `< 900 dp`)
Pushed via `Navigator.of(ctx).push(MaterialPageRoute<void>(...))` when tapping any category row on `< 900 dp`:
- Borderless `60 dp` app bar (plus status-bar top padding) matching the screen background:
  - Back `IconButton` (`ValueKey('settings-subpage-back')`, tooltip `'Back'`)
  - Category title (`GoogleFonts.newsreader`, `22`, `FontWeight.w600`)
- `HeaderScrollTransition` wrapping the selected category's scroll view (`20, 12, 20, 32` on phone; `32, 16, 32, 40` on portrait tablet). App Categories uses one `CustomScrollView` in both modes so dragging a row scrolls the page rather than a smaller list inside the card. Other categories use `ListView`.

### Layout 3: Wide Tablet Master-Detail Split View (`constraints.maxWidth >= 900`)
Horizontal `Row` with two independent scrolling panes separated by a `1 dp` vertical divider (`p.divider`):
- **Left Master Pane (`width: 340`, padding `24, 16, 16, 32`):**
  1. Conditional `AppUpdateNotice(controller: _updates)` (when `widget.updateController == null`).
  2. Compact Focus Shield (`_buildEngineSection(p, compact: true)`): `ENGINE & BACKGROUND SERVICES` label, status icon + title + pill, explanatory body, and full-width `Manage Notification Access` (`settings-manage-access`) button stacked to fit `340 dp` without overflow.
  3. Grouped 7-category card (`isSplit: true`). The active category (`_selectedCategory`) is highlighted with `p.secContainer.withValues(alpha: p.isDark ? 0.45 : 0.7)` and matching accent icon/chevron colors.
  4. Centered Instagram and Threads brand buttons on one line, with **Follow for updates!** below, after the category selector.
- **Right Detail Pane (`Expanded`, scroll view keyed `ValueKey('settings-detail-${_selectedCategory.name}')`, padding `28, 16, 32, 40`):**
  - Category title (`GoogleFonts.newsreader`, `26`, `FontWeight.w600`) and subtitle, followed by that category's sections.

### Theme support
`_SettingsPalette.of(isDark: ..., isTablet: ...)` supplies light/dark and
phone/tablet colors from `AppTheme`. **Appearance** offers System, Light, and
Dark; the selected mode applies immediately and is saved using the existing
theme preference and synchronized with Android's launch appearance. System
follows the device. Its single-choice rows use the Settings card's icon,
padding and divider styles, with radio buttons at the trailing edge. An update
failure is shown with Retry. Headers no longer contain theme controls.

Below Theme, **Animations** is a separate switch. It defaults to On, applies
immediately, persists across restarts, and resets to On with Reset All.
If saving fails, the setting is restored from storage where possible and a
Retry action appears. It controls the presentation effects listed in the
[animation protocol](animation-protocol.md), not loading or timed progress.
Device reduced-motion settings remain in effect independently.

---

## 4. Controls and flow

### Category rows and destinations

| Category | Row `ValueKey` | Icon | Title | Subtitle | Detail sections |
| --- | --- | --- | --- | --- | --- |
| `savedRules` | `settings-category-saved-rules` | `Icons.bookmark_outline_rounded` | **Saved Rules** | `<count> saved rule(s) · Reusable templates` | **Saved Rules** list (fixed `DEFAULT` Focus Hours rule, custom templates with **Edit** / **Delete**, and **Add rule** `settings-add-saved-rule`) |
| `notifications` | `settings-category-notifications` | `Icons.notifications_outlined` | **Notifications & Behavior** | Dynamic: `'Summaries at <morning> & <evening> · Weekly Insights · Triage'` when Daily Catch-up Summary is on; `'Daily summaries off · Weekly Insights · Triage'` when off; `'Unmanaged apps, Catch-up Digest, Weekly Insights, time format'` while loading (+ `8×8` `p.error` dot if either active summary lacks permission) | **Triage & Automation Preferences** (`toggle-unmanaged` **Keep Unmanaged Apps Untouched**, `toggle-24h` **24-Hour Time Format**); **Catch-up Digest** (`toggle-digest` **Daily Catch-up Summary**; only shows `NEEDS PERMISSION` when permission is missing; time cards with time-based daypart labels, `settings-digest-morning-time` / `settings-digest-evening-time` pickers, and one `settings-digest-reset` button in the card's upper-right corner that resets both times); **Overnight Quick Mute** (`settings-overnight-card` with **Start** `settings-overnight-start-time` / **End** `settings-overnight-end-time` pickers, defaults `9:00 PM`–`6:00 AM`, and upper-right reset button `settings-overnight-reset`); **Weekly Insights** (`insights-collection` **Collect Insights**, `toggle-weekly-insights-notify` **Sunday Insights Summary**, plus `NEEDS PERMISSION` and `settings-digest-allow` only when permission is missing and Daily Catch-up Summary is off) |
| `appearance` | `settings-category-appearance` | `Icons.palette_outlined` | **Appearance** | `Theme and animations` | Theme: **System**, **Light**, **Dark**; **Animations** switch |
| `backupAndData` | `settings-category-backup-data` | `Icons.backup_outlined` | **Backup & Data** | `Export, import, Dormant Vault (<N>), Insights data, reset` (omits `(<N>)` when `0`) | **Rules Backup & Portability** (`settings-export` **Export Rules** / **Export Rules Backup**, `settings-import` **Import Rules** / **Import Rules Backup**, `settings-dormant-vault` **Dormant Vault**); **Insights Data** (**Weekly Insights Data**, `clear-insights` **Clear Insights data**); **Danger Zone** (`settings-reset` **Reset All**) |
| `privacy` | `settings-category-privacy` | `Icons.lock_outline_rounded` | **Privacy & Security** | `On-device storage, zero telemetry, audit report` | **On-Device Integrity & Storage** (**Encrypted Locally** / **Encrypted Local Storage** with `AES-256` pill, **Zero Telemetry Guarantee**, `settings-audit-report` **View Security & Privacy Audit Report**); **Sensitive content** (`settings-sensitive-content-card`, `settings-sensitive-content-toggle`), **Activity retention** (`settings-open-activity`), and **Backup privacy** cards |
| `about` | `settings-category-about` | `Icons.info_outline_rounded` | **About & Updates** | `What's new, Rate Notiflow, app version & licenses` | `settings-whats-new` (**What's new**); `settings-rate-app` (**Rate Notiflow**); `settings-privacy-policy` (**Privacy Policy**); on phone `< 600 dp`: `settings-licenses` (**Open-source Licenses**) and compact version/update/privacy footer (`settings-version-footer`); on tablet `>= 600 dp`: **Diagnostics & System Metrics** + detailed version card (`settings-check-updates`, conditional **Open Google Play**, `settings-licenses`) |

### Navigation, confirmation, and feedback flows
- **Saved Rules:** **Add rule** and **Edit** push `ScheduleEditorScreen`; **Delete** opens `AppConfirmationDialog` (**Delete Saved Rule?**) anchored to the active `BuildContext`.
- **Notifications & Behavior:**
  - Toggling `toggle-unmanaged` or `toggle-24h` updates `ScheduleRepository` immediately; `toggle-24h` also live-updates formatted times on the **Daily Catch-up Summary** cards, **Overnight Quick Mute** cards, **Sunday Insights Summary** description, and Hub subtitle.
  - **VIP People** pushes a dedicated page from both the phone sub-page and
    the tablet detail pane. It shares the App Categories header, count badge
    and first-row Add pattern. The info button opens a dismissible **How VIPs
    work** bottom sheet. Lists of five or more offer name and alias search.
    Add and Edit open the editor sheet. Row menus use the same pencil for Edit and red
    trash icon for Delete as App Categories. Delete requires confirmation. Global
    entries apply to Rules-managed app profiles, not History-only or
    unconfigured apps. See [VIP breakthrough](sender-rules-and-signal-digest.md)
    for matching and breakthrough details.
  - The VIP People card explains breakthrough and shows the configured count
    separately. Signal Importance settings and importance-only Digest delivery
    are no longer available.
  - Toggling `toggle-digest` (**Daily Catch-up Summary**) calls `AndroidNotificationPlatform.setDigestEnabled`; enabling when notification permission is missing requests permission and refreshes `_digestSettings`.
  - When **Daily Catch-up Summary** is enabled, a responsive `LayoutBuilder` displays two time cards side by side (`>= 280 px`) or stacked (`< 280 px`), each showing its elapsed range hint (`<evening> – <morning>` / `<morning> – <evening>`). Their labels and icons follow the selected time: **Morning** (`5:00 AM`–`11:59 AM`), **Afternoon** (`12:00 PM`–`4:59 PM`), **Evening** (`5:00 PM`–`9:59 PM`), or **Night** (`10:00 PM`–`4:59 AM`). One reset icon (`settings-digest-reset`) is aligned with the **Daily Catch-up Summary** title at the card's upper-right, directly above its switch; it resets both times to `7:00 AM` and `7:00 PM` and is disabled when both are already at their defaults. Tapping either time card opens `showAppTimePicker` (`lib/presentation/widgets/app_time_picker.dart`), wrapping Flutter's Material `showTimePicker` and enforcing `widget.repository.use24HourFormat` via `MediaQueryData.alwaysUse24HourFormat` regardless of the device's OS clock format. Valid picks and reset update `_digestSettings` and call `AndroidNotificationPlatform.setDigestTimes`.
  - Below Catch-up Digest, the **Overnight Quick Mute** card (`settings-overnight-card`) displays responsive **Start** (`settings-overnight-start-time`, default `9:00 PM`) and **End** (`settings-overnight-end-time`, default `6:00 AM`) time cards reusing the Catch-up Digest time-card style. Tapping either opens `showAppTimePicker` (enforcing `widget.repository.use24HourFormat` via `MediaQueryData.alwaysUse24HourFormat` regardless of the device's OS clock format) and validates a circular separation of at least 1 hour (`>= 60` minutes). One upper-right reset icon (`settings-overnight-reset`) restores `9:00 PM` and `6:00 AM` and is disabled when already at defaults. Preferences persist in `pref_overnight_start_minutes` / `pref_overnight_end_minutes` and refresh immediately after Reset All. Long-pressing **Overnight** on the Dashboard invokes `MainNavigationShellState.openOvernightSettings()`, triggering `scrollToOvernightTrigger` to open the **Notifications & Behavior** sub-page (`< 900 dp`) or select `SettingsCategory.notifications` (`>= 900 dp`) and scroll the Overnight card into view via `Scrollable.ensureVisible`.
  - Toggling `insights-collection` (**Collect Insights**) disables the control while `_insightsBusy` is true; failures show a warning toast (`'Could not change Insights collection.'`). Turning **Collect Insights** off disables/dims (`AbsorbPointer` + `0.5` opacity) **Sunday Insights Summary** (`toggle-weekly-insights-notify`) and suppresses its notification.
  - Toggling `toggle-weekly-insights-notify` (**Sunday Insights Summary**) calls `AndroidNotificationPlatform.setWeeklyInsightsEnabled`; enabling when permission is missing requests permission and refreshes `_digestSettings`. When **Daily Catch-up Summary** is off and both **Collect Insights** and **Sunday Insights Summary** are on, the **Weekly Insights** card shows `NEEDS PERMISSION` and conditional `settings-digest-allow` (**Allow Notiflow Notifications**) only if permission is missing; it never shows `ALLOWED`.
- **Backup & Data:**
  - **Export** opens `showBackupExportDialog`, writes the `.notiflow` file, and shows a toast (`'Backup saved to: ...'`) or error toast.
  - **Import** opens the system picker via `restoreBackupFromFile` and presents the import summary sheet on completion.
  - **Dormant Vault** opens `showDormantVaultSheet`.
  - **Clear Insights data** uses the theme's red destructive color for its text and icon, and opens `AppConfirmationDialog` (`'Clear Insights data?'`); confirming clears aggregate counts while keeping Activity and settings. Its card and location remain distinct from Reset All.
  - **Reset All** opens `AppConfirmationDialog` (`'Reset All?'`) listing all erased stores (`APPS`, `SCHEDULES`, `SAVED RULES`, `OVERRIDES`, `ACTIVITY`, `DIGEST`, `INSIGHTS`).
    - Cancel leaves data unchanged and stays on the current page.
    - Failure shows warning toast (`'Reset could not finish. Some data may already be cleared. Please try again.'`) and keeps the sub-page open for retry.
    - Success resets `themeModeNotifier.value = ThemeMode.system`, clears repository/native stores and update reminders, shows warning toast (`'App data cleared and settings reset.'`), and pops `_SettingsCategoryPage` back to the hub when `popOnResetSuccess` is `true` (`< 900 dp`).
- **Privacy & Security:**
  - **View Security & Privacy Audit Report** opens the modal bottom sheet (`'Local Privacy & Security Audit'`) with a **Close Audit** button.
  - **Sensitive content** (`settings-sensitive-content-card`) includes `StitchSwitch` (`settings-sensitive-content-toggle`), On by default. Turning it Off opens a destructive `AppConfirmationDialog` (`'Turn off sensitive-content protection?'`) warning that future OTPs, passwords, and payment details will be saved as plain text in Activity and backups, and previously hidden records cannot be restored; canceling leaves it On, confirming saves Off, turning On saves immediately, and unavailable/error states show retry (`settings-sensitive-content-retry`) or a warning toast without implying success. Reset All restores it to On.
- **Activity retention:** **Open Activity** leaves a pushed phone/portrait
  Settings sub-page and opens the All filter in Activity. On wide tablets it
  switches tabs without a pushed sub-page. In standalone Settings it opens a
  navigation shell on Activity. Clear Log remains a separate, scoped and
  confirmed user action; Insights and exported backups are not cleared.
- **About & Updates:**
  - **What's new** opens `showWhatsNewSheet`. If the user selects a destination (`WhatsNewDestination`) while on a pushed sub-page (`popSubPage: true`), the sub-page pops before invoking `onWhatsNewDestination` (or pushing `MainNavigationShell` in standalone mode).
  - **Rate Notiflow** opens Google Play via `AppRatingController.openStoreForRating()`, showing `'Could not open Google Play.'` warning toast on failure.
  - **Privacy Policy** opens the hosted policy externally, showing `'Could not open Privacy Policy.'` if Android cannot launch it.
  - **Open-source Licenses** opens Flutter's `showLicensePage` with `applicationName: 'Notiflow'` and `applicationVersion` (when loaded).
  - **Version footer / Check for updates** triggers `_handleCheckForUpdate` (or `_updates.act()` when an update is available/downloaded).
- **Back behavior:** System Back or `settings-subpage-back` pops `_SettingsCategoryPage` to the Root Hub; on the Root Hub or wide tablet Split View inside `MainNavigationShell`, Back returns to the Dashboard tab.

---

## 5. Data and invariants

- **Session-cached Notification Access & Digest settings:** `ScheduleRepository.refreshNotificationAccess()` and `refreshDigestSettings()` cache Notification Access and `DigestNotificationSettings` in memory (`cachedNotificationAccessGranted`, `cachedDigestSettings`), populated during startup routing (`resolveStartScreen`) and refreshed on `AppLifecycleState.resumed` or setting mutations. `SettingsScreen` reads both cached values synchronously on mount so Focus Shield and the **Notifications & Behavior** summary subtitle render immediately without flickering placeholder states.
- **Local state reactivity (`_SettingsStateNotifier`):** `_SettingsScreenState` notifies `_SettingsCategoryPage`'s `ListenableBuilder` (`Listenable.merge([widget.repository, _updates, _stateNotifier])`) whenever `_mutateState` runs—covering Notification Access status, `_digestSettings`, `_insightsEnabled`/`_insightsBusy`/`_insightsLoadFailed`, `_installedVersion`/`_versionError`, `_isResetting`, `_selectedCategory`, and `_updates` notifications.
- **Active context anchoring:** All dialogs, bottom sheets, toasts, license pages, and navigations launched from inside `_SettingsCategoryPage` receive the sub-page's active `BuildContext ctx` rather than the underlying hub's `BuildContext`, preventing orphaned sheets or wrong-route pops.
- **Version source:** `pubspec.yaml` is the single app-version source. Flutter passes its version and build number to Android's package metadata; app pages use `AndroidNotificationPlatform.fetchAppVersion()` to read the installed value, showing `'Loading version...'` while pending or `'Version unavailable'` on failure rather than a hardcoded string. Explicit version labels in release-note matching, historical test fixtures, and Markdown describe releases; they do not set the app version.
- **1.6.7 release (build 17):** What's new includes the Quick Mute widget, Weekly Insights, Digest and social-link highlights, and the 1.6.4 and 1.6.5 highlights that were not released separately on the Play Store. The sheet follows the existing show-once-per-version preference and Reset All behavior; unknown versions retain the unavailable-notes fallback.
- **Privacy and Reset All:** Catch-up Digest and Weekly Insights notification preferences (`digest_notifications_enabled`, `digest_morning_minutes`, `digest_evening_minutes`, `last_posted_digest_slot_id`, `weekly_insights_notifications_enabled`, `last_posted_insights_week_id`) are stored natively in `notiflow_digest` `SharedPreferences` and cleared by Reset All (alongside active notifications and scheduled alarms) as governed by [reset-all-protocol.md](reset-all-protocol.md).
- **Retention and backup copy:** Activity older than 30 days is pruned when
  cleanup runs, not necessarily at the exact cutoff while the service is idle.
  Detection may miss content and does not change older entries or imports.
  Optional Activity exports can contain private text; portable backups are
  encoded, not encrypted, and a selected provider may upload them. Local
  database encryption does not cover every setting or exported file.

---

## 6. Interactions and risks

- **Rotation / viewport resize across `900 dp`:** Rotating or resizing a tablet across the `900 dp` boundary switches between Hub → Sub-Pages and Master-Detail Split View. `_selectedCategory` stays preserved in `_SettingsScreenState`, though an already-pushed `_SettingsCategoryPage` remains on the navigator stack until popped.
- **Narrow wide-tablet detail pane (`900–1024 dp`):** With a `340 dp` master pane and `1 dp` divider, the detail pane starts at `~559 dp` (`~499 dp` inside horizontal padding). The tablet version card uses `Flexible` around version header text and `Wrap` for action buttons and badge grids (`2` columns below `720 dp`, `4` columns at `>= 720 dp`) to avoid `RenderFlex` overflow.
- **Sub-page staleness risk (mitigated by design):** Moving sections into pushed `MaterialPageRoute`s can freeze UI when repository or async state changes unless the pushed route listens to both `widget.repository` and `_SettingsScreenState` changes. Keep `_mutateState` used for all local state updates in `_SettingsScreenState`.

---

## 7. Implementation context

- `lib/presentation/screens/settings_screen.dart`:
  - `SettingsCategory`, `SettingsScreen` (`initialCategory`), `_SettingsScreenState`, `_SettingsStateNotifier`, `_SettingsCategoryPage`, `_SettingsPalette`.
- `lib/presentation/widgets/app_time_picker.dart`:
  - `showAppTimePicker` wraps Flutter's Material `showTimePicker` and enforces `ScheduleRepository.use24HourFormat` via `MediaQueryData.alwaysUse24HourFormat` across Catch-up Digest (morning/evening), Overnight Quick Mute (start/end), and Schedule Rule Editor (start/end) time pickers regardless of the phone's OS clock format.
- Related entry/overlay files (unmodified by this layout):
  - `lib/presentation/screens/main_navigation_shell.dart`
  - `lib/presentation/screens/schedule_editor_screen.dart`
  - `lib/presentation/widgets/app_update_notice.dart`
  - `lib/presentation/widgets/whats_new_sheet.dart`
  - `lib/presentation/widgets/selective_backup_dialogs.dart`
  - `lib/presentation/widgets/stitch_header.dart` (`HeaderScrollTransition`)

---

## 8. Verification

### Verified in automated checks (from `#66` and `#70`)
- `flutter analyze --no-fatal-infos` on `lib/platform/android_notification_platform.dart`, `lib/presentation/screens/main_navigation_shell.dart`, `lib/presentation/screens/settings_screen.dart`, and `test/presentation/new_screens_test.dart`: 0 errors and 0 warnings; 21 info-level notices remain.
- Full Flutter widget suite (`flutter test --reporter expanded`, with `com.notificationhandler/bridge` mocked in widget tests): **318/318 passed, 0 failed**, covering:
  - **Daily Catch-up Summary** (`toggle-digest`), no `ALLOWED` badge on either summary toggle, reset icon placement in the Catch-up Digest card's upper-right corner, time-based card labels and range hints for reversed dayparts, `toggle-24h` live formatting (`07:00` / `19:00`), `showTimePicker` selection calling `setDigestTimes`, and the single reset icon restoring both defaults.
  - Phone About & Updates version footer placement and app-version loading, update status and privacy text; tablet About & Updates version card placement.
  - **Sunday Insights Summary** (`toggle-weekly-insights-notify`), `Collect Insights` (`insights-collection`) gating, `NEEDS PERMISSION` and `settings-digest-allow` behavior without an `ALLOWED` badge, and combined Hub attention dot.
  - `MainNavigationShell` Insights deep-linking (`consumePendingInsightsOpen` cold start and live `openInsights` MethodChannel dispatch) and `1.3x` text scale on the `Notifications & Behavior` sub-page with zero exceptions.
  - All existing Hub, Split View (`>= 900 dp`), Portrait tablet (`800×1200`), and Settings flows.

### Pending verification (not covered by automated widget tests)
- **Physical-device & accessibility checks:**
  - Zero `RenderFlex` overflow at `360 dp` phone width with `1.4x`+ text scaling and across live rotation/resizing across the `900 dp` breakpoint.
  - TalkBack focus order and semantic announcements across hub rows, sub-page headers, and split-view panes on physical Android phone and tablet hardware.

---

## 9. Maintenance

- Keep this document aligned with `lib/presentation/screens/settings_screen.dart` whenever categories, keys, breakpoints, or sub-page behaviors change.
- Update verification status once widget and device checks for the categorized layout are completed.
