# Notiflow — App Features, Page Hierarchy & User Flow

> **Application**: Notiflow  
> **Privacy Philosophy**: 100% On-Device · Zero Telemetry · Zero Internet Permissions  
> **Platform Target**: Android (Release APK)  
> **UI Design System**: Botanical Sanctuary / Botanical Nocturne; see [UI component inventory](docs/ui-component-inventory.md) and `AppTheme` for current tokens.
> **Design Reference**: [Google Stitch UI/UX Redesign](https://stitch.withgoogle.com/projects/14969607890769808827)

---

## Documentation index

This is the main documentation entry point. Detailed feature behavior,
implementation status and known verification gaps are recorded in the linked
documents. Older overview sections below may retain historical terminology;
the current navigation and metric UI are described in
[Dashboard and Activity UI](docs/dashboard-activity-ui.md).

### Features and user flows

- [Planning backlog](docs/backlog.md)
- [Project audit and improvement register](docs/project-audit.md)
- [Dashboard and Activity UI](docs/dashboard-activity-ui.md)
- [Android home-screen widgets: Quick Mute, Quick Overview and Live Dashboard](docs/quick-mute-widget.md)
- [Settings layout](docs/settings-layout.md)
- [Catch-Up Digest](docs/catch-up-digest.md)
- [VIP breakthrough](docs/sender-rules-and-signal-digest.md)
- [History-only notification tracking](docs/history-only.md)
- [Weekly focus insights](docs/weekly-focus-insights.md)
- [Apply rules and saved-rule creation](docs/apply-rules.md)
- [App categories](docs/app-categories.md)
- [Selective backup and restore](docs/selective-backup.md)
- [Installed-apps cache](docs/installed-apps-cache.md)
- [App updates](docs/app-updates.md)
- [App rating prompt](docs/app-rating.md)
- [What's New](docs/whats-new.md)
- [Call-control removal](docs/call-control-removal-plan.md)

### Architecture, privacy and platform support

- [Architecture](docs/architecture.md)
- [Architecture decision](docs/architecture-decision.md)
- [Android notification flow](docs/android-notification-flow.md)
- [Feasibility report](docs/feasibility-report.md)
- [iOS platform limitations](docs/ios-platform-limitations.md)
- [Privacy](docs/privacy.md)
- [Global compliance overview](docs/global-compliance-overview.md)

### Protocols and verification

- [Documentation protocol](docs/documentation-protocol.md)
- [UI design protocol](docs/ui-design-protocol.md)
- [Animation protocol](docs/animation-protocol.md)
- [UI element protocol](docs/ui-element-protocol.md)
- [UI component and screen inventory](docs/ui-component-inventory.md)
- [Bottom-sheet protocol](docs/bottom-sheet-protocol.md)
- [Dialog design protocol](docs/dialog-design-protocol.md)
- [Reset All protocol](docs/reset-all-protocol.md)
- [Test protocol](docs/test-protocol.md)
- [Testing](docs/testing.md)

### UI design references

- [Phone light-mode colors](docs/design-reference/phone/light_mode/ligh_colors.md)
- [Phone dark-mode colors](docs/design-reference/phone/dark_mode/dark_colors.md)

---

## 1. Executive Overview & Core Philosophy

**Installed app version:** Settings reads Android package metadata through `getAppVersion`; the phone footer, tablet version/build card and Licenses use that same result. Update `version` in `pubspec.yaml` for releases; Flutter's `--build-name` / `--build-number` overrides are also reflected automatically. While loading, Settings shows a loading label; metadata failures are logged and show **Version unavailable**, never a stale hardcoded version.

**Notiflow** is an offline, privacy-first notification scheduler and focus manager built with Flutter. It grants users deterministic, schedule-based control over notifications from specific installed apps while leaving unmanaged apps completely untouched.

### Core Pillars
1. **Zero Telemetry & Zero Network Access**: The application completely omits the `android.permission.INTERNET` permission in `AndroidManifest.xml`. Incoming notifications are inspected in volatile local memory in microseconds and never leave the device.
2. **Deterministic Native Triage**: An on-device background service (`NotificationListenerService`) evaluates incoming notifications directly in native Kotlin without booting Flutter. Fast local rule evaluation is a design goal; overall callback-to-hide latency also depends on Android callback dispatch, rule complexity, and OS cancellation handling.
3. **Unmanaged Apps Untouched**: Only apps explicitly chosen by the user are monitored; all other apps pass through without delay.
4. **Resilient Offline Architecture**: Operates reliably through reboots, offline/airplane mode, and without requiring any cloud account.
5. **Rules Portability & Presets**: Export and import encoded `.notiflow` backups with selective restoration, optional app categories, and explicit unavailable-section warnings. Plain JSON import is no longer supported. Curated focus presets include *Deep Work Protocol*, *Mindful Evening*, and *Minimalist Default*.

---

## 2. Page Hierarchy & Total Page Count

The **12 screens and entry points** below cover startup, onboarding and recovery, the main navigation shell, Settings and contextual sub-screens:

| # | Page / Screen Name | Type | Primary Role |
|---|---|---|---|
| **1** | **Startup Routing** (`resolveStartScreen` in `main.dart`) | No UI | Android shows the app icon while initializing, then opens Onboarding, Permission, or the Main Shell (no Flutter splash) |
| **2** | **Onboarding Screen** (`OnboardingScreen`) | First-Time Flow | Value pillars explanation and initial notification permission authorization |
| **3** | **Permission & Health Center** (`PermissionScreen`) | Recovery Screen | Access restoration, OEM battery kill guides, Android 13+ sideload helper |
| **4** | **Import Rules Screen** (`ImportRulesScreen`) | Onboarding Step 3 | Optional `.notiflow` backup import during onboarding |
| **5** | **Main Navigation Shell** (`MainNavigationShell`) | Container Screen | Phone bottom bar / tablet rail: Dashboard, Rules, Activity, Settings |
| **6** | **Dashboard / Rules Screen** (`DashboardScreen`) | Tabs 1 & 2 | `DashboardView.home`: greetings, Intercepted/Permitted metrics, quick pauses, digest overview. `DashboardView.rules`: managed apps list, *Apply rules* button (bulk-apply saved rules to many apps) |
| **7** | **Add Apps Screen** (`AddAppsScreen`) | Sub-Screen (from Rules) | Device app discovery, search filtering, category chips, batch app addition |
| **8** | **App Details Screen** (`AppDetailsScreen`) | Sub-Screen | App master toggle, quick mute pills, schedule list |
| **9** | **Schedule Rule Editor** (`ScheduleEditorScreen`) | Sub-Screen | BLOCK vs ALLOW modes, time pickers with overnight math, 7-day selector pills |
| **10** | **Activity / History Screen** (`ActivityScreen`) | Tab 3 | Chronological 30-day triage feed with All / Digest / History / Silenced / Allowed filters |
| **11** | **Settings Screen** (`SettingsScreen`) | Tab 4 | Categorized Hub (`< 900 dp`) / Split View (`>= 900 dp`): Focus Shield, Saved Rules, App Categories, Notifications & Behavior, Appearance, Backup & Data, Privacy & Security, About & Updates |
| **12** | **VIP People** (`VipPeopleScreen`) | Settings → Notifications & Behavior | Manage people and groups whose matching notifications can bypass quiet time in enabled Rules apps |

### Key Interactive Modals
* **Android 13+ Restricted Settings Sheet (`RestrictedSettingsSheet`)**: 2-step guide modal for sideloaded APK unlocking.
* **Paste Encoded Backup Modal**: In-app modal dialog to paste an encoded `.notiflow` backup directly (encoding is for format integrity, not encryption; plain JSON is not supported).
* **Privacy & Security Audit Sheet**: Transparent on-device audit modal demonstrating zero network egress and zero tracking.
* **Reset All Rules Confirmation Modal**: Destructive data wipe warning dialog with native cache sync.
* **Apply Rules wizard & Rules applied sheet**: Full-screen wizard from the Rules tab's *Apply rules* button, then a result sheet with per-rule, per-app and Undo all actions ([`docs/apply-rules.md`](docs/apply-rules.md)).

---

## 3. End-to-End App Flow

```mermaid
flowchart TD
    Start([App Launched]) -->|First Launch?| Onboarding[2. Onboarding Screen]
    Start -->|Permission Missing?| Perm[3. Permission Screen]
    Start -->|Ready & Authorized| Shell[5. Main Navigation Shell]
    
    %% Onboarding Flow
    Onboarding -->|Step 1: Value Pillars| OnboardingStep2[Step 2: Grant Permission]
    OnboardingStep2 -->|Android 13+ Restricted?| Sheet1[Restricted Settings Sheet]
    OnboardingStep2 -->|Granted| ImportRules[4. Import Rules Screen]
    ImportRules -->|Import / Done| Shell
    
    %% Permission Recovery Flow
    Perm -->|Open Android Settings| SystemPerm[Android Notification Settings]
    Perm -->|Sideloaded APK Blocked?| Sheet2[Restricted Settings Sheet]
    Perm -->|OEM Kill Guide| BatteryTips[OEM Battery Guides]
    SystemPerm -->|Permission Granted| Shell
    
    %% Main Tabs Flow
    Shell --> Tab0[6. Dashboard Tab]
    Shell --> Tab1[6. Rules Tab]
    Shell --> Tab2[10. Activity / History Tab]
    Shell --> Tab3[11. Settings]
    Tab0 -->|Tap digest card| Tab2
    
    %% Dashboard Sub-flows
    Tab1 -->|Tap 'Add app' button| AddApps[7. Add Apps Screen]
    AddApps -->|Select & Save| Tab1
    Tab1 -->|Tap Managed App| AppDetails[8. App Details Screen]
    
    %% App Details & Editor Sub-flows
    AppDetails -->|Tap '+ Add Rule' / Edit| Editor[9. Schedule Rule Editor]
    Editor -->|Save Rule| AppDetails
    AppDetails -->|Back| Tab1
    
    %% Settings Sub-flows
    Tab3 -->|Export Rules| ExportSheet[Android Share Sheet: Save .notiflow]
    Tab3 -->|Import Rules| FilePicker[System File Picker: .notiflow]
```

### Flow Walkthrough
1. **Cold Start Flow**:
   - The user opens Notiflow. Android's launch screen shows the app icon while the app loads preferences, then the right screen opens.
   - If first run: Dispatches to **Onboarding Screen**.
   - If returning user with permissions revoked (or OEM battery killed): Dispatches to **Permission Screen**.
   - If fully configured: Dispatches into the **Main Navigation Shell**.
2. **Permission & Sideloading Flow (Android 13+)**:
   - If Android restricts notification access due to sideloading (APK installation), the user taps the **Restricted Settings** guide.
   - Step 1 opens App Info (`ACTION_APPLICATION_DETAILS_SETTINGS`) $\rightarrow$ user taps `⋮` $\rightarrow$ *"Allow restricted settings"*.
   - Step 2 opens Notification Access (`ACTION_NOTIFICATION_LISTENER_SETTINGS`) $\rightarrow$ user turns Notiflow toggle ON.
   - App automatically detects permission resumption and advances to Step 3 (Rules Import) or Dashboard.
3. **Daily Management Flow**:
   - User views dynamic time greeting and triage counters on the **Dashboard (Rules)** tab.
   - User taps the floating **Add app** button to scan installed apps, selects target apps (e.g. WhatsApp, Slack), and adds them.
   - User taps a managed app to view the **App Details Screen** and sets up rules in the **Schedule Editor Screen** (e.g., Block 09:00 to 17:00 on weekdays).
   - Incoming notifications arriving during the scheduled window are silenced by the native engine.
   - User checks the **Activity** tab to inspect intercepted and permitted alerts.
4. **Backup & Portability Flow**:
   - User opens **Settings → Backup & Data**, chooses **Export Rules** (**Export Rules Backup** on tablet), selects any optional sections (Settings, Insights, Activity categories, App categories), and saves the encoded `.notiflow` file via the system save picker.
   - On a new device or fresh install, the user opens **Settings → Backup & Data → Import Rules** (**Import Rules Backup** on tablet) (or onboarding's Import Rules screen), picks a `.notiflow` file in the system file picker, confirms the sections and apps to restore, and reviews the **Import complete** bottom sheet showing what was imported, what is waiting for install, what was skipped and which saved rules came with it.

---

## 4. Page-by-Page Contents & Detailed Feature Breakdown

---

### Page 1: Startup Routing (no splash screen)

* Notiflow has no Flutter splash. Android's launch screen remains until the first Flutter frame. Startup loads preferences and local repository data before selecting a first screen; notification-access routing runs alongside repository initialization, while dormant-app discovery and native schedule sync are deferred so they don't hold up launch:
  - If `pref_onboarding_completed == false` $\rightarrow$ `OnboardingScreen`.
  - If `isNotificationAccessGranted() == false` $\rightarrow$ `PermissionScreen`.
  - Otherwise $\rightarrow$ `MainNavigationShell`.
* The Android launch window uses the system splash icon on Android 12+ and a plain app-coloured background on older Android versions.
---

### Page 2: Onboarding Screen (`OnboardingScreen`)

* **Purpose**: Guides first-time users through Notiflow's value proposition and assists them in granting notification access.
* **Visual & Functional Elements**:
  * **Step 1: Sovereign Protocol (Value Pillars)**:
    - Step indicator: `STEP 1 OF 3 · COGNITIVE PEACE OF MIND`.
    - Headline: *"Silence digital noise. Preserve your focus."*.
    - Three Value Pillar Cards:
      1. **Precision Time Shields**: Silence distracting notifications during work, study, or sleep without turning off notifications device-wide.
      2. **100% Sovereign & On-Device**: Zero cloud dependencies. No internet access requested. Your notification content never leaves memory.
      3. **Unmanaged Apps Untouched**: Non-configured apps behave normally with zero interception latency.
    - Button: *"Begin Setup"* (advances to Step 2).
  * **Step 2: Notification Access Setup**:
    - Step indicator: `STEP 2 OF 3 · PERMISSION HEALTH`.
    - Headline: *"Notification Access is required"*.
    - Subtitle explaining that Android requires notification listener permission to inspect and silence incoming alerts according to rules.
    - Button: *"Open Android Settings"* (launches `Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS`).
    - Helper Card: *"Having issues enabling on Android 13+?"* which launches the `RestrictedSettingsSheet`.
    - Advances to Step 3 (`ImportRulesScreen`) once permission is granted.

---

### Page 3: Permission & Health Center (`PermissionScreen`)

* **Purpose**: Dedicated recovery hub shown when notification access is revoked, missing, or blocked by the operating system.
* **Visual & Functional Elements**:
  * **Status Card**:
    - Indicator: *"Focus Shield Offline"* or *"Notification Access is paused"*.
    - Visual warning state with action guidance.
  * **3-Step Guided Reconnection Checklist**:
    1. *Open Android Settings*
    2. *Find 'Notiflow' under 'Device & app notifications'*
    3. *Toggle the Notification Access switch to ON*
  * **Direct Action Buttons**:
    - Primary Button: *"Open Android Settings"*.
    - Secondary Link: *"Sideloaded APK blocked? Unlock restricted settings"*.
  * **OEM Background Protection Guides (Collapsible Accordions)**:
    - **OnePlus / Oppo**: Disable battery optimization, enable Auto-launch.
    - **Samsung**: Add to "Never sleeping apps", set battery to Unrestricted.
    - **Xiaomi / Redmi**: Enable "Autostart", set battery saver to "No restrictions".
  * **Live Lifecycle Observer**: Automatically checks permission status when the user returns from Android Settings.

---

### Page 4: Import Rules Screen (`ImportRulesScreen`)

* **Purpose**: Onboarding step three. Lets new users optionally restore a `.notiflow` backup before entering the app.
* **Visual & Functional Elements**:
  * `STEP 3 OF 3` pill, *"Import Rules"* headline, and a dashed `.notiflow` upload card that opens the system file picker (tablet also offers *"Or Paste Encoded Backup"* for encoded `.notiflow` text; encoding is not encryption and plain JSON is rejected).
  * *"Done"* completes onboarding and opens the Main Navigation Shell.
* **Settings import**: Settings → Import does not open this screen; it launches the system file picker directly and restores the selected `.notiflow` file in place.
* **Uninstalled apps choice (before import)**: if the backup has apps that aren't installed, a bottom sheet asks to *Keep in Vault* (rules kept and applied when the app is installed) or *Exclude These Apps*.
* **Import summary sheet (after import)**: a successful import (here or from Settings) opens an **Import complete** modal bottom sheet (`lib/presentation/widgets/import_summary_sheet.dart`) instead of a toast. It shows a summary line ("N apps · N rules · N saved rules") and collapsible sections, all expanded at first, each with a count and a down-arrow:
  * **Imported**: installed apps with their icon and active rule count.
  * **Waiting for install**: vaulted apps; their rules turn on when the app is installed. Each app has a **×** button that asks *"Remove <app>?"* and, on **Remove**, deletes the app and its saved rules from the vault (toast confirms; **Cancel** keeps it).
  * **Skipped**: excluded apps; nothing was imported for them.
  * **Saved rules**: names of the saved rules in the backup.
  * Buttons: **View Rules** (opens the Rules tab) and **Done**. Empty sections are hidden. Max 85% of screen height, scrolls when long; 560 px wide and centred on tablet. Invalid or empty files still show an error toast.
---

### Page 5: Main Navigation Shell (`MainNavigationShell`)

* **Purpose**: Core application scaffold hosting the bottom navigation bar.
* **Visual & Functional Elements**:
  * **Bottom Navigation Bar (phone)**:
    - **Dashboard** — start tab: greeting, metrics, quick pauses and the Catch-Up Digest card.
    - **Apps** — rule-managed and History-only apps.
    - **Activity** — 30-day triage history and the Digest filter.
    - **Settings** — engine health, digest, backups and reset.
  * **Add Apps**: opened as its own page from Apps; system Back returns to the selected Apps tab.
  * **Tablet**: the left rail shows the same four tabs.
  * **Back**: on any tab other than Dashboard, Back returns to Dashboard.
  * **Active Tab Highlighting**: High-contrast amber illumination with smooth indicator pill animation.

---

### Page 6: Dashboard / Apps Screen (`DashboardScreen`)

* **Purpose**: One screen with two views. `DashboardView.home` (Dashboard tab) shows greetings, triage metrics, quick temporary override pills and the Catch-Up Digest card; `DashboardView.rules` (Apps tab) shows rule-managed and History-only applications.
* **Apps tabs**: Rules and History show no counts or selected checkmark; each section displays its own count beside **MANAGED APPS**. Rules is the default on each visit; Apply rules is available only there. History rows open app actions, and Add app opens the History picker.
* **Catch-Up Digest card** (Dashboard): *"N silenced notifications — Review now"* counts unseen notifications in active and ended rule windows, or shows *"All caught up"*. Opening a Digest window marks its displayed notifications read; later arrivals or updates are unread.
* **Visual & Functional Elements**:
  * **Dynamic Time-Based Greeting**:
    - Evaluates the device's clock to render contextual greetings paired with matching vector icons:
      - **05:00 – 11:59**: `"Good morning"` + `Icons.wb_twilight_rounded` (Warm Amber `#F59E0B`)
      - **12:00 – 16:59**: `"Good afternoon"` + `Icons.wb_sunny_rounded` (Solar Gold `#EAB308`)
      - **17:00 – 20:59**: `"Good evening"` + `Icons.brightness_medium_rounded` (Sunset Orange `#F97316`)
      - **21:00 – 04:59**: `"Good night"` + `Icons.bedtime_rounded` (Midnight Cyan `#38BDF8`)
    - Subtitle: *"Focus Shield active · Engine running locally"*.
  * **Restoration Banner**:
    - Dismissible alert card shown upon permission recovery: *"Focus Shield Online — ACCESS RESTORED"*.
  * **Summary Metrics Grid**:
    - **Silenced Notifications Card**: Counter with `Icons.notifications_paused_rounded`.
    - **Allowed Notifications Card**: Counter with `Icons.notifications_active_rounded`.
  * **Quick Mute · All apps** (`QuickMuteAllCard`, `lib/presentation/widgets/quick_mute_card.dart`, phone and tablet). Replaced the old Quick Session Overrides (phone) and Overrides / Mute All (tablet) sections.
    - Header "QUICK MUTE · ALL APPS"; the subtitle explains that call ringing is not controlled.
    - Idle: four Dashboard presets `15m` / `30m` / `1h` / **Overnight** (the compact 3×1 home-screen widget offers `15m` / `30m` / `1hr`). They set the shared `global_mute` override, which silences every app (Rules apps and apps you haven't added). Only paused apps still ring through. Tapping **Overnight** inside the configured window (default `9:00 PM`–`6:00 AM`) mutes immediately until end time; tapping during the day schedules it for tonight with a **Cancel** banner. Long-pressing **Overnight** jumps directly to **Settings → Notifications & Behavior → Overnight Quick Mute**.
    - Active: the presets become a status card *"All apps muted · N min left · until HH:MM"* (refreshed every 15 s) with **+15m** (extends the end time, `ScheduleRepository.extendTemporaryMute`) and **End now** (clears it).
    - Recognized call notifications are left untouched. Call ringing and repeat callers are not controlled; not all calling apps provide recognizable metadata.
  * **[Android home-screen widgets](docs/quick-mute-widget.md)**: Choose Quick Mute (3×1), Quick Overview (4×2) or Live Dashboard (4×4). All share the three Quick Mute presets, countdown, extend and stop actions. The larger two show muted managed apps and unread Digest counts. Live Dashboard adds today's silenced total, up to three app names/icons with mute-end times, and the next scheduled change.
  * **Active Monitoring Cards (Managed Apps List)**:
    - Lists separately configured Dual/Cloned apps (`(packageName, userId)` keying). Add Apps offers to copy an original app's rules when adding its clone; detection never opens an unsolicited sheet. Unconfigured clones remain unmanaged by default.
    - App icon, display name, and current status chip (`SCHEDULED`, `MUTED`, or `ALWAYS ALLOWED`).
    - **Master Switch**: Custom toggle switch to pause/resume monitoring per app.
    - Tap card to open `AppDetailsScreen`.
    - **Multi-select delete**: long-pressing a card shows a selection bar with a select-all checkbox, *"N Selected"* and a red delete icon (icon only, no label or background) that asks *"Delete N Rules?"* before deleting.
    - **Uninstalled apps**: if an app with rules is uninstalled, its card turns grey, shows an `UNINSTALLED` badge instead of the status, and the toggle is disabled. Tapping still opens the details so the rule can be deleted; reinstalling the app restores the card.
  * **Add App (floating button, Rules tab)**: *"Add app"* button (`rules-add-app-fab`, same colours and style as *Apply rules*) stacked above *Apply rules*, bottom-right; opens `AddAppsScreen`. It replaces the old *"+ Add App"* text button in the MANAGED APPS header, shrinks to an icon with *Apply rules* while scrolling down, hides during multi-select, and only shows once at least one app is managed (the empty state keeps its big *Add Apps* button).
  * **Floating-button transitions (phone and tablet)**: Add app and Apply rules animate their width and text opacity together over 250 ms, keeping the right edges anchored; interrupted transitions reverse smoothly. Reduced-motion settings switch immediately instead.
  * **Apply rules (floating button, Rules tab)**: bottom-right *"Apply rules"* button (`rules-apply-fab`) that applies one or more saved rules to many apps in one go. It shrinks to an icon while scrolling down, expands on scroll up, and hides during multi-select; the list has extra bottom space so the last card isn't covered. It opens **Apply Rules** (`BulkApplyScreen`, `lib/presentation/screens/bulk_apply_screen.dart`):
    - **Phone**: 3 steps with a step indicator (1. Rules → 2. Apps → 3. Review) and Back / Next / Apply. Step 1 picks saved rules (each with a summary like *"Block · 9:00 AM - 5:00 PM · Mon-Fri"*), or **New rule** creates one in the Schedule Rule Editor (*New Rule*) and comes back with it selected (a same-schedule rule offers *Use <rule>* instead). Step 2 picks apps (Notiflow apps first, then installed apps), with search, category chips and Select all / Clear. Step 3 reviews *"N rules → M apps"* and *"X new schedules · Y already applied"*, marking apps that will be added with **NEW**.
    - **Tablet**: rules and apps panels side by side with a bottom review bar and **Apply**.
    - Duplicates (same mode, times and days already on the app) are skipped; overlapping times are allowed; apps not yet in Notiflow are added (a vaulted match is restored). Apply is disabled (*"Already applied"*) when nothing is new.
    - Afterwards a **Rules applied** bottom sheet (`BulkApplyResultSheet`, `lib/presentation/widgets/bulk_apply_result_sheet.dart`) lists each app with its new rules. Undo is flexible: **×** on a rule chip removes that rule from that app, **×** on an app undoes the batch for that app, and **Undo all** removes the whole batch. Each undo confirms first and shows a toast. Schedules the apps already had are never touched, and apps you already managed are never removed. Full spec: [`docs/apply-rules.md`](docs/apply-rules.md).

---

### Page 7: Add Apps Screen (`AddAppsScreen`)

* **Purpose**: Discovers installed apps for scheduling or opt-in History-only recording; also hosts the History app manager.
* **Visual & Functional Elements**:
  * **Search bar (bottom, phone and tablet)**: Pill-shaped bar at the bottom of the page with the hint "Search" and a search icon, like the launcher app drawer. Live substring filtering by app label or package name. The bar floats over the list with a frosted blur, the list scrolls underneath it, and the list fades out at its top and bottom edges instead of being cut. Extra space at the end of the list lets the last app scroll fully above the bar.
  * **Category Filter Chips**:
    - **All apps** stays first. Settings → App Categories controls the order of built-in and custom categories in Add Apps, History management and Apply Rules, including the **More** grid. The active filter remains visible.
    - **Move In** overrides automatic classification without changing rules or recording. Unmatched apps remain in All apps as **Uncategorized**. See [App Categories](docs/app-categories.md).
  * **App Discovery List**:
    - Uses the shared installed-apps list (loaded in the background when the dashboard opens), so the list appears instantly.
    - Icons load in screen-sized batches: about two screens first (computed from the real viewport, so a tablet's 2-column grid loads more), then the next batch when the user scrolls about halfway through what's loaded. Fast flings skip fetching; search or category changes fetch the visible matches first.
    - Prefetch windows are serviced in serial batches of at most eight icons, yielding a frame between batches. Only icons whose bytes change rebuild when results arrive, not the whole page or app rows; fixed icon slots preserve the list layout. See the first-pass scrolling investigation in [`docs/installed-apps-cache.md`](docs/installed-apps-cache.md).
    - Displays extracted app icons, app names and category labels. Rules → Add opens the editor directly; a new app is added only when its rule is saved.
  * **History app manager**: Apps → History → **Add app** and Activity → History → **Manage apps** open this picker with recording checkboxes. Selected apps appear first A–Z, then unselected apps A–Z; they regroup immediately. Existing scheduling apps show **Using rules** instead of a checkbox, preserving their current settings.
    - Unchecking or choosing **Stop recording** keeps existing notifications. Missing tracked apps remain manageable.
    - In Apps → History, tapping an app offers **Add rules**, **Stop recording** and **Delete recorded history**. Adding rules promotes the app only when saved; cancellation leaves recording unchanged.
    - **Delete recorded history** requires confirmation, keeps recording on, and deletes only that app's History-source notifications from Activity and Digest.
    - Explanation: *"Save this app's notification history without setting up rules. Quick Mute still applies."* Details: [`docs/history-only.md`](docs/history-only.md).
    - Activity, Digest and Insights database records are encrypted locally; existing database records migrate automatically on first access. Settings and portable backups are not covered by this database encryption. Newly recorded Activity is checked locally for likely sensitive content and hidden when detected. Detection is imperfect; older records and imported backups are not changed. See [`docs/privacy.md`](docs/privacy.md).

---

### Page 8: App Details Screen (`AppDetailsScreen`)

* **Purpose**: Dedicated management hub for an individual application, displaying its rules.
* **Visual & Functional Elements**:
  * **App Header**:
    - Large app icon, app label, category, and master monitoring switch.
  * The live *"Currently Silenced / Currently Permitted"* status card was removed in v1.6.1 (product owner decision). A live-status badge under the app name was tried and also rejected, so the page shows no live status.
  * **Quick Mute Pills**:
    - `15m Mute`, `30m Mute`, `1h Mute`, `Today 24h` buttons with instant override clearing.
  * **Assigned Schedule Rules List**:
    - Visual cards for all rules configured for this app.
    - Shows rule mode (`BLOCK MODE` in amber or `ALLOW MODE` in green, plus **Permanent** all-day blocking), formatted 12h/24h time range, and overnight badges. Shows an informational note when active rules cover 24/7.
    - Quick toggle switch to activate or deactivate individual rules.
    - Delete button to remove rules.
  * **Add Rule FAB (`+ Add Schedule`)**: Navigates to `ScheduleEditorScreen`.
  * **Floating Done button** (`app-details-done-fab`): always-expanded bottom-right action on phone and tablet, replacing the old bottom-of-form *Save Changes* button. Its background and text match the Rules page's Add app button in both themes. App settings already save immediately; Done only returns to the previous page, or Rules if opened as the root page. Bottom padding keeps the final Remove action clear of the button.

---

### Page 9: Schedule Rule Editor (`ScheduleEditorScreen`)

* **Purpose**: Form interface for creating and modifying time-based schedule rules.
* **Modes**: an app's schedule (*Schedule Rule Editor*), editing a saved rule from Settings (*Edit Saved Rule*), or creating a saved rule from the Apply Rules wizard (*New Rule*, `createTemplate: true`, pops with the new `RuleTemplate`). The saved-rule modes hide the Quick Load dropdown.
* **Visual & Functional Elements**:
  * **Rule Name Input**: Text field to assign custom labels (e.g., *"Focus Hours"*, *"Sleep Shield"*).
  * **Interception Behavior (Mode Toggle)**:
    - **BLOCK Mode (Silence alerts)**: Notifications arriving in this interval are silenced. Includes an **All day, every day (Permanent)** toggle (`allDayBlock`) that hides time/day pickers and cancels notifications immediately without endless Digest windows.
    - **ALLOW Mode (Pass through)**: Notifications arriving in this interval pass through; silenced outside.
  * **Time Range Selector**:
    - Interactive Start Time and End Time pickers supporting 12h AM/PM and 24h formats.
    - **Overnight Interval Support**: Full support for windows crossing midnight (e.g., `20:00` to `08:00` next morning).
    - Live duration pill (`Duration: 8 hrs`), plus a `+1 DAY OVERNIGHT` badge for windows past midnight, shown right below the *TIME WINDOW · DAILY SCHEDULE* heading and above the Starts / Ends At cards (phone and tablet).
  * **Recurrence Days Selector**:
    - Quick preset selector chips: `Everyday`, `Weekdays`, `Weekends`.
    - 7 individual day toggle pills (`M`, `T`, `W`, `T`, `F`, `S`, `S`).
  * **Exceptions & Escalation**:
    - The editor explains that notification rules do not control call ringing.
  * **Floating Save action** (`schedule-save-fab`): always-expanded bottom-right button on phone and tablet, visible without scrolling and positioned above the keyboard when open. Replaces the inline *Save Schedule Rule*, *Update Schedule Rule*, *Save Changes* and *Save Rule* buttons. All four modes keep their existing validation, duplicate handling, persistence and navigation/return values; the button disables and shows a spinner while saving. Saved-rule explanatory text remains in the form, and bottom padding keeps the final controls clear.

---

### Page 10: Activity & Triage Log (`ActivityScreen`)

* **Purpose**: Chronological log of recent notifications and the actions taken by Notiflow.
* **Visual & Functional Elements**:
  * **Top Metrics Row**:
    - `Intercepted` counter, `Focus Gain` score, and `Leak Rate` percentage.
  * **Filter Bar**:
    - Filters in order: `All`, `Digest`, `History`, `Silenced`, `Allowed`.
    - **History** shows events captured through History-only tracking, not every event for currently selected apps. A floating **Manage apps** button appears only here, with Rules-style colours and the shared smooth scroll-driven label animation.
    - The header filter sheet selects app profiles, local date ranges and, on Digest, unread records. App/date choices persist across tabs for the app session; **Apply** commits draft choices.
  * **Notification Event Stream**:
    - App icon, notification title, timestamp, and action badge (`SILENCED` in amber/coral, `ALLOWED` in green).
    - History-only events show a single **History** status pill in the same position as **Silenced** / **Allowed**, replacing rather than adding to that delivery-status pill. Quick Mute can still silence these events; All / History / Silenced share the same stored notification, not copies. Stopping recording or adding rules does not relabel old events.
    - Triage reasoning tag: e.g. *"Blocked by 'Work Focus' rule"*, *"Allowed: Outside schedule"*, *"Muted by quick override"*.
    - **Conversation grouping**: back-to-back messages from the same app and person/chat with the same status and capture source, each within 30 minutes of the previous one, share one card showing *"time · N messages"* and the latest message. The arrow next to the sender expands the card in place to show every message; tapping the card opens the details sheet, and tapping to open launches the exact original notification from the in-memory `PendingIntentCache` when available in the current session (falling back to the app's home screen).
    - Group-summary copies of a message and the user's own replies are not logged.
    - The log shows immediately; app names and icons come from the shared installed-apps list, and only icons of apps in the log are fetched.
    - Entries from apps that are no longer installed are greyed out and labelled *"Uninstalled"*.
    - **Swipe right to delete** (left to right) (phone and tablet): a soft light-red *"Delete"* background appears on the left and the card goes at once, with an *"Undo"* toast for 4 seconds; the database delete only happens when the toast closes without Undo. A grouped card deletes all of its messages. The details sheet also has a *"Delete"* button. Deleted messages also leave their Catch-Up Digest card; a digest card with nothing left disappears.
    - **Digest cards** can be swiped right too, deleting only matching records from Digest and the log, with the same Undo.
  * **Clear Log** deletes matching records across Activity views, for selected app profiles or all matching profiles.

---

### Page 11: Settings Screen (`SettingsScreen`)

* **Purpose**: Categorized central controls for Notification Access (Focus Shield), Saved Rules, notification & triage behavior, Appearance, selective `.notiflow` backups, Dormant Vault, on-device privacy & audit, What's new, Rate Notiflow, updates, licenses, Reset All, and icon-only links to Notiflow's Instagram and Threads profiles. Full layout and responsive spec: [`docs/settings-layout.md`](docs/settings-layout.md).
* **Responsive Navigation**:
  * **Phone & Portrait Tablet (`< 900 dp`) — Root Hub → Sub-Pages**: Shows the conditional `AppUpdateNotice`, the **Focus Shield** status card (`Manage Notification Access`), seven categories (each pushing a sub-page with a borderless header, Back button and category title), and social links.
  * **Wide Tablet (`>= 900 dp`) — Master-Detail Split View**: `340 dp` left master pane with `AppUpdateNotice`, a compact **Focus Shield** card (`ENGINE & BACKGROUND SERVICES`), the seven-category selector, and the icon-only social links at the bottom; `Expanded` right detail pane displaying the selected category's sections.
* **Settings Categories**:
  1. **Saved Rules**: Fixed *Focus Hours* default rule (`DEFAULT`), custom saved rule templates (Edit / Delete), and **Add rule**.
  2. **[App Categories](docs/app-categories.md)**: Add category stays first. Each category shows its app count and a three-dot menu with icons for Move In, Edit and Delete. Sort by default order, name or app count, or choose Custom order to drag rows in place.
  3. **Notifications & Behavior** (shows a live summary subtitle and an error-colored attention dot when either summary notification toggle is active without `POST_NOTIFICATIONS` permission):
     - **Triage & Automation Preferences**: **Keep Unmanaged Apps Untouched** and **24-Hour Time Format** toggles.
     - **VIP People**: Opens a dedicated management page with a live count, name and alias search, and an explanation of notification matching.
     - **Catch-up Digest**: **Daily Catch-up Summary** toggle (shows `NEEDS PERMISSION` only when permission is missing), customizable **Morning** (default `7:00 AM`) and **Evening** (default `7:00 PM`) time pickers (`>= 1 hour` apart, formatted in 12h/24h), one reset control that restores both defaults, and **Allow Notiflow Notifications** when needed.
     - **Overnight Quick Mute**: Customizable **Start** (default `9:00 PM`) and **End** (default `6:00 AM`) time pickers (`>= 1 hour` apart, formatted in 12h/24h) with one reset control restoring defaults; directly reachable by long-pressing **Overnight** on the Dashboard.
     - **Weekly Insights**: **Collect Insights** toggle and **Sunday Insights Summary** toggle (Sunday `9:00 AM` / `09:00` weekly recap; disabled when **Collect Insights** is off; shows `NEEDS PERMISSION` and **Allow Notiflow Notifications** only when permission is missing and Daily Catch-up Summary is off; no `ALLOWED` badge).
  4. **Appearance**: System, Light or Dark theme, applied immediately.
  5. **Backup & Data**:
     - **Rules Backup & Portability**: **Export Rules** / **Export Rules Backup** (opens selective export sheet before the system save picker), **Import Rules** / **Import Rules Backup** (opens system file picker and selective restore flow, then **Import complete** summary sheet), and **Dormant Vault** (`N APPS` / `N APP` pill opening the vaulted uninstalled-apps sheet).
     - **Insights Data**: **Weekly Insights Data** card and **Clear Insights data** action (clears 30-day aggregate counts while keeping Activity and settings).
     - **Danger Zone**: **Reset All** button opening a confirmation dialog to clear local apps, schedules, saved rules, overrides, Activity, Digest, and Insights while restoring default settings.
  6. **Privacy & Security**:
     - **On-Device Integrity & Storage**: **Encrypted Locally** (phone) / **Encrypted Local Storage** (tablet) with `AES-256` badge, **Zero Telemetry Guarantee** (*"No internet needed. Your data stays on this phone."* / *"this device"*), and **View Security & Privacy Audit Report** modal sheet.
  7. **About & Updates**:
     - **What's new** (opens the interactive What's New sheet) and **Rate Notiflow** (opens Google Play via native intent).
     - On phone (`< 600 dp`): **Open-source Licenses** entry; version checks use the Root Hub footer (`Notiflow vX.Y.Z`, showing status text only while checking/downloading/installing).
     - On tablet (`>= 600 dp`): **Diagnostics & System Metrics** plus the **Notiflow** version card with **Check for updates** (or active update action), conditional **Open Google Play**, and **Licenses**.

---

### Page 12: VIP People (`VipPeopleScreen`)

The [VIP People page](docs/sender-rules-and-signal-digest.md) shows a star
empty state or a list with **Add VIP** first, initials, names, aliases, toggles
and Edit/Delete menus. The header's info button opens the **How VIPs work**
bottom sheet explaining exact matching and its limitations. At five entries,
animated search filters names and aliases.
Add and Edit use the same bottom sheet as Activity's direct VIP shortcuts.

---

## 5. Modal Sheets & Interactive Overlays

### Restricted Settings Sheet (`RestrictedSettingsSheet`)
* **Triggered When**: Android 13+ restricts notification access for a sideloaded APK.
* **Contents**:
  * Clear explanation of Android 13+'s restricted settings security feature for non-Play Store APKs.
  * **Step 1 Button (`Open App Info`)**: Directly launches Notiflow's system App Info page via `ACTION_APPLICATION_DETAILS_SETTINGS`. Instructs the user to tap `⋮` (top-right menu) $\rightarrow$ select *"Allow restricted settings"* $\rightarrow$ authenticate with PIN/fingerprint.
  * **Step 2 Button (`Open Notification Access`)**: Directly opens Notification Access via `ACTION_NOTIFICATION_LISTENER_SETTINGS` where the toggle switch is now enabled.

### Borderless headers and soft scroll edges
* Headers retain the single-page look: no bottom border, divider or added shadow. Titles and actions stay sharp.
* `HeaderScrollTransition` in `lib/presentation/widgets/stitch_header.dart` softens the top **24 dp** of a scrolling viewport with a clipped, lightly blurred backdrop (sigma 4) and a gradient into the surrounding surface.
* The effect appears only after vertical content has scrolled away from the top, fades in/out over **150 ms**, and disappears completely at the top. Reduced-motion mode switches immediately. Restored scroll positions and viewport/content size changes are handled; horizontal filters do not activate it.
* Applied on phone and tablet to Dashboard, Rules, Settings, App Details, every schedule editor mode, Activity/Digest, Add Apps/History management, bulk rule panels/review, permission recovery, onboarding and import. Fixed filters and panel headings remain outside the effect: the transition follows their list's actual clipping edge.
* Add Apps keeps its existing frosted bottom search bar and bottom list fade; its top edge uses the shared transition rather than stacking two fades.
* The strip ignores pointer input and adds no layout padding or accessibility content, so taps, scrolling, floating buttons and keyboard placement keep their existing behavior.

### Toasts (`AppToast`, `lib/presentation/widgets/app_toast.dart`)
* **One place**: every screen calls `AppToast.show(context, message:, type:, actionLabel:)`. Look, motion and timing live only in this file, so a change there applies app-wide. A test fails if any screen calls `showSnackBar` directly.
* **Look**: rounded card (16 radius) with a type icon, message, × close button (or an action such as *"Undo"*), and a thin countdown bar along the bottom edge.
* **Types and colours** (from `AppTheme`):
  * Success: sage `#CCD5AE`, text `#3A4128`, check icon.
  * Info: soft blue `#D3E3EE`, text `#2C4A5E`, info icon. Used for neutral notices, cleared overrides and Undo deletes.
  * Warning: `#F59E0B`, white text.
  * Error: `#EF4444`, white text.
* **Motion**: slides in from the left, waits, then slides out to the right. Tapping × slides it out at once.
* **Timing**: 3 seconds; 4 seconds when it has an action, so there is time to tap Undo.
* **One at a time**: a new toast replaces the one on screen. The replaced one reports "replaced", so a pending delete is committed.
* **Position**: floats above everything (pages, dialogs, bottom sheets) through `AppToastHost` in `MaterialApp.builder`. It sits 12 px above the phone nav bar while that bar is on screen (`AppToastBottomBar`), otherwise above the system inset or keyboard.
* **Phone vs tablet**: full width with 12 px side margins on phone; at most 420 px wide and centred on tablet.

---

## 6. Summary of Key App Capabilities

* [x] **11 Dedicated Screens**: Complete coverage from onboarding to fine-grained rule editing and rules import/export.
* [x] **Dual Theme Support (Light & Dark)**: Full implementation of Stitch Obsidian Signal (`#09090B` Zinc) and Crisp Light (`#F9F9FB`) themes with high-contrast amber accent (`#F59E0B`).
* [x] **Rules Portability (.notiflow Backup)**: Full export and import workflows via local file storage, Android share sheet, and in-app JSON paste modal.
* [x] **Curated Protocols**: Pre-configured templates for *Deep Work*, *Mindful Evening*, and *Minimalist Default*.
* [x] **Dynamic Time Greetings**: Morning, afternoon, evening, and night greetings with matching colored vector icons.
* [x] **Animated Stitch Vector Icon**: 60/120 fps hardware-accelerated orbital rotation, radial aura pulse, and chime bounce.
* [x] **Overnight Interval Math**: Correctly handles overnight shifts crossing midnight (e.g. 20:00 to 08:00 next day).
* [x] **Temporary Overrides**: Quick 15m/30m/1h/2h/24h mute or allow overrides with countdown and one-tap restore.
* [x] **Android 13+ Sideloading Helper**: Built-in 2-step navigation flow to unlock restricted system settings.
* [x] **Zero Network Footprint**: Completely isolated, 100% on-device operation.

---

## 7. Planned Features

* [x] **Catch-Up Digest Phase 1**: Dashboard tab (greeting, Intercepted/Permitted cards, quick pauses, digest overview), Digest view in Activity, and on-device SQLite storage with 30-day retention.
* [x] **Catch-Up Digest Phase 2 & Scheduled Summaries**: When a rule window ends, snoozed originals still return from Android automatically and `Activity → Digest` still tracks `rule_windows`, while Notiflow's summary notifications fire twice daily at customizable Morning/Evening times (default `7:00 AM` & `7:00 PM`) when unreviewed silenced windows exist, plus an optional Sunday `9:00 AM` **Weekly Insights** summary notification (Kotlin unit tests pass; instrumentation & physical-device checks pending). Full specs: [`docs/catch-up-digest.md`](docs/catch-up-digest.md) and [`docs/weekly-focus-insights.md`](docs/weekly-focus-insights.md).
* [x] **Apply rules to many apps** (v1.6.1): Floating *Apply rules* button on the Rules tab opens a wizard (phone: Rules → Apps → Review; tablet: side by side) to apply several saved rules to several apps at once, skipping duplicates, followed by a result sheet with flexible undo. Full spec: [`docs/apply-rules.md`](docs/apply-rules.md).
* [x] **Shared installed-apps list & uninstalled apps** (v1.6.1): One app-wide installed-apps list loaded in the background from the dashboard; icons fetched on demand (Activity log shows instantly, Add Apps loads icons in screen-sized batches on phone and tablet); apps with rules that get uninstalled are shown greyed with an "Uninstalled" badge on Rules and Activity. Full spec: [`docs/installed-apps-cache.md`](docs/installed-apps-cache.md).
