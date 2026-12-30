# UI component and screen inventory

## Status and how to use this document

This is a source-based snapshot of Notiflow's app-owned UI in the current
checkout, intended for contributors changing or reviewing the interface. It
maps screen-level elements, reusable components, important visual variants and
behavioral boundaries. It is not a pixel-perfect specification, an approval to
redesign existing screens, or proof that every state has been tested on a
device. Flutter's individual layout primitives are grouped by their
user-facing purpose rather than catalogued one widget at a time.

Before implementing a UI change, use this inventory to locate the existing
component and its related screens, inspect the current source, and follow the
[UI design protocol](ui-design-protocol.md) and
[UI element protocol](ui-element-protocol.md). The more detailed feature
documents linked below describe behavior and decisions; when documents and
code disagree, verify the current behavior and record the discrepancy rather
than guessing. Design-reference HTML and images are reference material, not
the running implementation.

## Foundations

| Element | Current implementation and reuse boundary |
| --- | --- |
| Theme | `lib/presentation/theme/app_theme.dart` defines Material 3 `AppTheme.lightTheme` and `darkTheme`, color schemes, text styles, cards, buttons, switches and navigation defaults. Many screens also have local styling; do not assume a theme change reaches them all. |
| Theme selection | Settings → Appearance offers System, Light and Dark. `lib/main.dart` loads the saved mode, applies it reactively, and synchronizes it with Android. |
| Presentation motion | Settings → Appearance has an Animations switch. `PresentationMotion` combines it with platform reduced motion for the specific effects in the [animation protocol](animation-protocol.md); it does not globally disable tickers or loading and timed progress. |
| Type | Theme display/headline styles use Newsreader; title, body and labels use Plus Jakarta Sans. `AppTheme.headerTitleStyle` uses bundled Tangerine Bold, 38 dp on phone and 44 dp on tablet. Runtime font fetching is disabled in `lib/main.dart`; fonts and icons are packaged via `pubspec.yaml`. |
| Global header | `StitchHeader` in `widgets/stitch_header.dart` is a borderless 60 dp header plus top inset, with a title and optional emblem/actions. Some screens use a custom header instead; preserve their Back behavior. |
| Scroll transition | `HeaderScrollTransition` in the same file overlays a non-interactive 24 dp top fade/blur when the content scrolls. Its 150 ms fade respects reduced motion. |
| Navigation | `MainNavigationShell` uses Dashboard, Apps, Activity and Settings. Below 600 dp it uses a floating pill bottom bar (32 dp corners, 16 dp side / 12 dp bottom margin plus safe area, with an animated active-tab pill highlight respecting reduced motion); the shell body extends behind it, and phone Dashboard/Activity layouts do not reapply a bottom safe area over that overlay. The surrounding area shows page content, and scrollable tab content keeps enough bottom clearance to scroll above the pill. At 600 dp and above it uses an 88 dp left rail. Apps resets its inner tab to Rules when leaving it. |
| Orientation | `lib/main.dart` requests portrait for devices with a shortest side below 600 dp; larger devices may rotate. Individual layouts use their own width constraints, so do not equate device orientation with the available page width. |
| System-owned UI | Android access settings, file pickers, notification shade, launcher and Google Play UI are platform-owned. Notiflow controls entry points and app-owned explanations, not their layout. Time pickers use Flutter's Material `showTimePicker` via `showAppTimePicker`, which enforces Notiflow's in-app 12h/24h setting regardless of the phone's OS clock format. |

Phone tab lists use a compact end gap above the floating navigation.
`NavigationAwareFabLocation` shifts screen-owned floating actions above the
shell's inherited bottom-navigation inset while retaining standard end-float
placement on tablets and standalone Activity pages.
The phone bar's single highlight slides between destinations over 500 ms with
`easeInOutCubic`; icon and label colors animate alongside it. Reduced motion or
Animations Off applies the final state immediately. Tablet rail motion is
unchanged. At the two end destinations, the selection highlight has equal
side, top and bottom insets from the pill border.

### Theme tokens

The following pairs are the actual `AppTheme` constants, not a promise that
every older component uses them. Values are hexadecimal RGB.

| Role | Light | Dark |
| --- | --- | --- |
| Background / surface | `#FEF8F6` | `#101412` |
| Surface container lowest / low | `#FFFFFF` / `#F8F2F0` | `#0B0F0D` / `#181C1A` |
| Surface container / high / highest | `#F2EDEB` / `#EDE7E5` / `#E7E1DF` | `#1C201E` / `#272B29` / `#323633` |
| On surface / variant | `#1D1B1A` / `#50453B` | `#E0E3E0` / `#D5C3B4` |
| Outline / variant | `#82756A` / `#D4C4B7` | `#9E8E80` / `#514539` |
| Primary / on primary | `#7D562D` / `#FFFFFF` | `#FCBC76` / `#482900` |
| Primary container / on container | `#D4A373` / `#5B3912` | `#DDA15E` / `#5F3800` |
| Secondary / on secondary | `#5A6242` / `#FFFFFF` | `#BECCA3` / `#293417` |
| Secondary container / on container | `#DEE7BF` / `#606848` | `#414D2E` / `#B0BE96` |
| Error / error container / on container | `#BA1A1A` / `#FFDAD6` / `#93000A` | `#FFB4AB` / `#5C2A26` / `#FFDAD6` |

Default theme cards have 16 dp corners, a 1 dp outline and zero elevation.
Default elevated and outlined buttons have 14 dp corners. These are defaults,
not universal card or button dimensions; see the component variants below.
Dashboard's Intercepted background uses
`AppTheme.interceptedCardBackground`; Weekly Insights reuses it for Silenced.

## Shared components and overlays

All paths in this table are under `lib/presentation/widgets/`. A screen-local
component can be shared only when both presentation **and** behavior fit.

| Component | Existing design, states and use |
| --- | --- |
| `stitch_header.dart` | `StitchHeader` and `HeaderScrollTransition`. Settings sub-pages and VIP People share `SettingsPageHeader` and `SettingsSectionLabel` with optional count and actions. |
| `animated_search_header.dart` | `AnimatedSearchHeader` and `HeaderSearchController` share the expanding compact search field, focus handling and reduced-motion behavior between Activity and VIP People. Each screen owns its query, filtering and trailing action. |
| `stitch_switch.dart` | `StitchSwitch` renders a 48 × 28 dp animated track and 24 dp thumb centered inside a 48 × 48 dp interactive hit area, with toggled state and optional `semanticsLabel`. Rules, App Details and Settings use it for different settings. The component currently uses its own legacy colors, not exclusively `AppTheme` tokens; disabled behavior is supplied by the caller. |
| `animated_fab_label.dart` | `AnimatedFabLabel` animates label width and opacity for 250 ms, or immediately with reduced motion. Apps and Activity use it on right-anchored floating actions. Preserve tooltips when the label is collapsed. |
| `apps_floating_actions.dart` | `AppsFloatingActions` coordinates Add app's vertical movement with Apply rules sliding right across Rules/History, and slides the group horizontally on Apps entry/exit over 500 ms. It respects reduced motion; the shell uses a non-interactive exit copy without delaying page navigation. Dashboard retains callbacks, empty-state visibility and selection-mode deletion. |
| `sliding_floating_action.dart` | Shared 500 ms `easeInOutCubic` horizontal presence slide for Apps actions and Activity History's Manage apps. Exiting actions immediately stop accepting taps and exposing semantics; completed hidden actions are offstage. Reduced motion snaps the state, and shell exit copies start from current visibility. |
| `app_dialog.dart` | `AppConfirmationDialog` is a scrollable 20 dp-corner alert, using theme typography, outlined Cancel and filled confirmation; destructive confirmation uses error colors. Dialog scope, cancel and Back behavior are defined by the caller. See [dialog protocol](dialog-design-protocol.md). |
| `app_time_picker.dart` | `showAppTimePicker` wraps Flutter's Material `showTimePicker` and enforces Notiflow's in-app 12h/24h setting (`ScheduleRepository.use24HourFormat`) via `MediaQueryData.alwaysUse24HourFormat` regardless of the phone's OS clock format. Shared across Schedule Rule Editor start/end, Catch-up Digest morning/evening, and Overnight Quick Mute start/end pickers. |
| `app_category_editor_sheet.dart` | Settings App Categories uses one Add/Edit bottom sheet with name validation, curated icon selection, wrapped Cancel/Create/Save actions and inline errors. It reuses sheet headings, caps total height at 85% and width at 640 dp, and keeps scrolling content and actions above the keyboard. |
| `app_overflow_menu.dart` | `AppOverflowMenu` gives App Categories and VIP People the same rounded vertical three-dot trigger, 48 dp target, item-specific tooltip and icon-led Edit and Delete actions. The 20 dp icons precede their labels by 12 dp. Delete uses the theme error color. Only App Categories supplies Move In. |
| `global_vip_sheet.dart` | **How VIPs work** uses a draggable handle, star heading, three icon-led sections in a divided panel and a right-aligned **Got it** action. The shared Add/Edit editor for VIP People and Activity retains a decorative handle, name and alias inputs, wrapping Cancel/Save footer and disabled drag dismissal. Both scroll within the standard sheet cap. |
| `bottom_sheet_constraints.dart` | `bottomSheetConstraints` caps the whole sheet at 85% of screen height and defaults to 640 dp maximum width; some callers specify 560 dp. See [bottom-sheet protocol](bottom-sheet-protocol.md). |
| `sheet_elements.dart` | Shared sheet and result headings, result frame and handle, section headings, panels, `SheetTextField`, `SheetCompactSwitch` and actions. Category and VIP editors use the same text-field component while retaining their own validation, multiline and input behavior. Labels that cannot fit move above the field and wrap. VIP rows use the compact switch beside their action icon with a 48 dp touch target. Search, schedule-name and backup-paste inputs retain their distinct implementations. Clear Activity and Filter Activity share compact headings, app-selection rows, icon slots and secondary action styles; Filter Activity uses an extended floating Apply button. Each retains its own flow. Backup, Move In, import summary and Apply Rules results reuse other applicable elements. Other sheets are not yet migrated. |
| `app_toast.dart` | `AppToast`, `AppToastHost` and `AppToastBottomBar` provide one replaceable overlay toast, with success/info/warning/error variants, countdown, close and optional action. Default duration is 3 seconds, or 4 seconds with an action; tablet width is limited to 420 dp. Only the action result indicates an Undo tap. |
| `quick_mute_card.dart` | Dashboard's `QuickMuteAllCard` has 15m/30m/1h/Overnight presets, active status, remaining time, progress, +15m and End now. The active panel uses compact vertical spacing while remaining content-sized. Its reversible fluid morph, sanctuary breathing icon aura, tactile press feedback and progress easing respect reduced motion without stopping countdown updates. Busy, missing-access and refresh-error states are distinct. Buttons stack on narrow content or enlarged text. The Android launcher widget is a separate native rendering of the same state. |
| `tactile_press.dart` | Shared `TactilePress` pointer-driven spring scale feedback (`0.97` default, `easeOutBack` release) used on Dashboard cards, Quick Mute controls and phone navigation items without competing in the gesture arena; respects reduced motion. |
| `frosted_search_bar.dart` | Rounded, blurred search field shared by Add Apps, Apply Rules, the Move In sheet, VIP People and Activity search and app filter. Activity and VIP People use its compact header variant. Each parent controls placement and focus. |
| `frosted_search_list_fade.dart` | Shared bottom fade for lists behind the Add Apps and Apply Rules search fields; each screen retains its own fade length and search placement. |
| `move_apps_sheet.dart` | Settings, Add Apps and History management share the searchable Move In picker, current category labels, selected count and retry behavior. |
| `app_update_notice.dart` | Conditional secondary-container update banner, progress or error text, update action, Later, and a close action during progress. |
| `import_app_row.dart` | `ImportDetailRow`, `ImportAppIcon` and `ImportAppNameRow` are backup/review rows. The icon is 32 dp with a name-initial/unknown fallback and optional installed-app cache. Their size is not the same as an Apps or Activity card icon. |
| `app_icon_avatar.dart` | Shared clipped image and fallback slot for compact backup/review and Apply Rules result app icons. Each caller retains its own source, cache and fallback content. |
| `compact_app_identity.dart` | Shared compact icon, app name and subtitle layout for backup/review rows, import summaries and Apply Rules results; the caller retains icon loading, name weight and trailing actions. |
| `app_icon_fallback.dart` | Shared name-based fallback icon selection for Add Apps, Rules/History, App Details and Activity, retaining their context-specific matches and default icons. Backup/review rows continue to use their initial-based fallback. |
| `metric_card_style.dart` | Shared phone Dashboard and Weekly Insights metric-card surface and label styles; their layouts, counts and tap behavior remain separate. Tablet Dashboard and Activity metrics have different presentations. |
| `animated_metric_count.dart` | Shared 500 ms count-up for Dashboard and Weekly Insights summary counts. It exposes the actual value to accessibility services and honors reduced motion. |
| `selective_backup_dialogs.dart` | Export/import selection and review sheets, optional App categories, disabled unavailable-section choices with reasons, profile-aware Rules app selection, scope summaries and Cancel/Back/confirm actions. Their data semantics belong to [selective backup](selective-backup.md). |
| `import_summary_sheet.dart` | Import summary with expandable sections and the Dormant Vault sheet with removable app rows. App removal requires its existing confirmation. |
| `bulk_apply_result_sheet.dart` | Rules-applied summary, app rows, removable rule chips, per-app undo, Undo all and Done; each undo is separately confirmed. |
| `rate_app_dialog.dart` | Themed rating prompt with Rate, Not now and Don't ask again choices. |
| `whats_new_sheet.dart` | Version-dependent release-note sheet with close, Done and destination actions for current and previous highlights; links can open app tabs or Settings categories. Capped at 560 dp width. |
| `stitch_animated_icon.dart` | Custom animated icon painter exists, but no current call site was found under `lib/`; do not assume it is visible or replace a live app icon with it. |

The app also has screen-local sheets and dialogs: History app actions and
deletion in `dashboard_screen.dart`; event details, filter-scoped Clear Log
selection and confirmation in `activity_screen.dart`; custom temporary mute
in `app_details_screen.dart`; duplicate-rule confirmation in
`schedule_editor_screen.dart`; privacy audit, reset and saved-rule dialogs in
`settings_screen.dart`; and paste/import progress and import choices in
`import_rules_screen.dart`. Reuse the applicable shared dialog/sheet styles
without changing each flow's scope or cancellation behavior.

## Screen and element map

Each screen below is implemented in the named file under
`lib/presentation/screens/`. See its linked feature document for data,
permissions, destructive-action scope and detailed states.

| Screen / entry | Existing elements and interactions | Responsive or state distinctions |
| --- | --- | --- |
| `onboarding_screen.dart` | Intro headline and three value-pillar cards, step indicator, Get Started, Notification Access guidance with numbered rows, Android Settings and Continue actions. The next step is import. | Scrollable phone/tablet content; permission checks and navigation affect the available actions. |
| `permission_screen.dart` | Permission-required header, access-paused badge and illustration, engine status/impact, reconnection steps, privacy explanations, OEM battery guidance accordion, Open Android Settings and re-check. iOS has a platform-limitation view. | Loading and granted/missing access differ. Some colors use legacy dark aliases even in light mode; see known gaps. |
| `import_rules_screen.dart` | Step 3 import page, import card, file and encoded-backup paste actions, Done, progress dialog, backup selection/review, unavailable-content summary and import summary. | Centered content is capped at 680 dp; phone/tablet styling differs. Canceling, Back and a failed restore must not be presented as success. [Selective backup](selective-backup.md). |
| `main_navigation_shell.dart` | Shared header, main phone bar/tablet rail, current screen, conditional update notice, startup What's New/rating and route/deep-link handling. | Uses the 600 dp shell breakpoint; the screens remain in an `IndexedStack`. Back on a non-Dashboard phone tab goes to Dashboard. |
| `dashboard_screen.dart` home | Greeting, Intercepted and Permitted metrics, permission/restoration banners, Quick Mute, Catch-up Digest and Weekly Insights cards. Metrics and summary cards navigate to their corresponding views. | Phone stacks content; tablet uses a two-column layout. Greeting, counts and summary-card motion honor reduced motion; counts have unavailable states. See [Dashboard and Activity UI](dashboard-activity-ui.md). |
| `dashboard_screen.dart` Apps | Rounded Rules/History pill selector without counts or a selected checkmark; Rules groups apps by current status with section counts, and History has its own MANAGED APPS count. Rules selection shows compact per-section Select all/Deselect all actions that do not increase heading height, and a bottom-right Delete selected button with confirmation; otherwise Add app and Apply rules float at the bottom. History has cards, an empty state and app-action sheet. | Rules default on each visit. The compact section actions have shorter touch targets than standard 48 dp buttons. History has no bulk Apply rules or Rules monitoring switch. History action sheet offers Add rules, Stop recording and confirmed Delete recorded history. [Dashboard and Activity UI](dashboard-activity-ui.md), [History-only](history-only.md), [Apply rules](apply-rules.md). |
| `add_apps_screen.dart` | Installed-app discovery, top category quick-chips with a `More` 2-column grid bottom sheet and `Manage` navigation to Settings App Categories, filtered count, Move In category picker, floating search, app icon/name/category and Add/Manage or History checkbox. | One-column phone list; two-column tablet grid. Category creation/editing uses Settings' bottom sheet, not All Categories. History-selected entries sort first, then other apps; rule-managed entries show Using rules. Loading, no matches, busy actions and dormant History entries are distinct. [Installed-apps cache](installed-apps-cache.md). |
| `app_details_screen.dart` | Profile card with icon/name/category and monitoring switch; temporary-mute presets and custom-duration dialog; existing schedule cards with switch, edit and delete; Add schedule and Remove from Rules. VIP people and groups are managed centrally in Settings. | Phone uses one column; tablet divides profile/override and rule content. Custom action, active override and individual schedules keep separate effects. [VIP breakthrough](sender-rules-and-signal-digest.md). |
| `vip_people_screen.dart` | Dedicated VIP People page with matching information, initials, names, aliases, `SheetCompactSwitch`, `AppOverflowMenu`, first-row Add VIP and a star empty state. Search appears at five entries. | Content is centered on tablets. Row controls stack when space is tight. [VIP breakthrough](sender-rules-and-signal-digest.md). |
| `schedule_editor_screen.dart` | Header, floating Save, saved-rule menu, name field, behavior options, start/end time controls (`showAppTimePicker`), recurrence presets/day controls and schedule summary. Can edit an app rule, create or edit a saved rule. | Phone and tablet layouts differ; Save has a busy indicator. Canceling a new app rule leaves it untracked; saving promotes an existing History app. [Apply rules](apply-rules.md). |
| `bulk_apply_screen.dart` | Rule and app selectable tiles, saved-rule creation, search, top category quick-chips with `More` bottom sheet, select/clear, review and Apply. Result sheet supports granular undo. | Phone has Rules → Apps → Review steps; tablet shows rule and app panels with review bar. Selected, duplicate, unavailable and applying states differ. [Apply rules](apply-rules.md). |
| `activity_screen.dart` | All/Digest/History/Silenced/Allowed tabs, header app/date/Unread filters with a grouped clear action when effective, Clear Log, event cards and expandable groups with a compact VIP shortcut, History Manage apps FAB, Digest window cards, details sheet with the VIP shortcut, and swipe-to-delete. | Phone and tablet use different filter/card layouts; tablet adds metrics. History, delivery status and unread Digest state are different concepts. Empty and unavailable views must remain distinct. [Dashboard and Activity UI](dashboard-activity-ui.md), [Catch-up Digest](catch-up-digest.md), [VIP breakthrough](sender-rules-and-signal-digest.md). |
| `insights_screen.dart` | Loading/error/retry, collection-coverage text, Recorded and Silenced metrics, seven-day stacked bars and legend, busiest-app ranking, previous-week comparison and quiet-hours text. | Centered content is capped at 720 dp. Summary and chart entrances respect reduced motion; textual values remain available and insufficient coverage suppresses a misleading comparison. [Weekly focus insights](weekly-focus-insights.md). |
| `settings_screen.dart` | Focus Shield, category rows, saved rules, app categories (anchored Sort menu, inline reordering, icon-led Move In/Edit/Delete menu and restore defaults), notification/time settings (including VIP People, Catch-up Digest, and Overnight Quick Mute using `showAppTimePicker`), backup and data, privacy information cards (with sensitive-content protection `StitchSwitch` and Off confirmation) and audit, about/updates with Privacy Policy link, social links, diagnostics, destructive actions and their overlays. | Below 900 dp, hub rows push sub-pages; at 900 dp or more, a 340 dp master pane and detail pane coexist. The 600 dp tablet styling threshold is separate. [Settings layout](settings-layout.md). |

## Common element variants

These are observed designs, not permission to substitute one component for
another when its semantics or available space differ.

### App cards, rows and icons

| Variant | Source and visual structure | Interaction / status |
| --- | --- | --- |
| Rules and History app card | `dashboard_screen.dart` `_buildAppCard`: shared themed surface, 16 dp corners, outline, 14 dp padding, 46 dp icon slot with 12 dp corners, bold 15 dp app name, status pill, secondary icon/text, chevron and 12 dp bottom spacing. | Rules adds the monitoring switch and long-press selection. History has `HISTORY ON` or dormant `UNINSTALLED`, no switch and opens History actions on tap. Do not equate stopping History with pausing a Rules app. |
| Add Apps row | `add_apps_screen.dart` `_buildAppItem`: 14 dp corners, outlined low surface, 12 dp padding, 44 dp icon, bold 14 dp name and compact category/status. | Add, Manage, Add rules or checkbox depends on mode; Using rules is non-selectable in the History picker. Adding a clone with original rules offers a preview and copy, manual creation or cancellation. Tablet grid height grows for enlarged text. |
| App Details profile | `app_details_screen.dart`: 16 dp card, 18 dp padding, 52 dp icon, bold 18 dp name, category and Rules monitoring switch. | Detail-specific; not a substitute for the compact list card. |
| Activity / Digest phone card | `activity_screen.dart`: 12 dp card with 16 dp padding, 34 dp icon, 13 dp name/time, status or count badge, expandable content or details. Light Activity and Digest cards and their message areas use progressively deeper light surfaces. | History, Allowed and Silenced status reflects the event; Digest has its own unread and expanded state. Uninstalled activity is dimmed. |
| Backup/review app row | `import_app_row.dart`: 32 dp icon, name and optional subtitle. | Uses cache/initial fallback and selection/review semantics; it is deliberately denser than an Apps card. |

Icons for installed apps come from `InstalledAppsCache` or saved app metadata;
fallbacks differ by context. [Installed-apps cache](installed-apps-cache.md)
describes batching, stale data and uninstalled detection. Preserve icon space
while loading. Do not expose package identifiers as fallback names.

### Buttons, controls and feedback

| Element | Current pattern and examples |
| --- | --- |
| Primary / secondary actions | Theme-provided elevated/filled and outlined buttons; destructive confirmations use `AppConfirmationDialog` error colors. Small contextual Add/Manage buttons and selector tiles have their own sizes and state styling. |
| Floating actions | Rules Add/Apply, Activity History Manage and Apps History Add use extended FABs and `AnimatedFabLabel`; Schedule Editor uses a persistent Save FAB with progress while saving. Do not assume all FABs have the same behavior. |
| Selectors and chips | Apps uses a softly outlined rounded Rules/History pill selector whose themed selected segment slides between tabs, respecting reduced motion. Activity filter pills are horizontally scrollable and have phone/tablet variants; Add Apps and Bulk Apply have category chips. Schedule Editor has behavior choices, recurrence presets and day buttons. Bulk Apply uses selectable tiles; backup uses checkboxes and radio choices. Preserve selected/disabled semantics and each filter's data scope. |
| Toggles | `StitchSwitch` changes Rules monitoring, a schedule or a Settings preference according to its caller; History selection uses checkboxes. A visually similar switch must not be introduced for a different action without an agreed behavior. |
| Search / inputs | Add Apps has a bottom floating search; Bulk Apply has Search apps; Schedule Editor has a name field and template menu; backup paste has a text input dialog. Search, focus, clear, keyboard insets and validation are flow-specific. |
| Badges / status | Rules shows MUTED, ALLOWED, PAUSED or UNINSTALLED; History shows its own recording/dormant status. Activity shows History or delivery status; Digest has an unread dot and count; Settings has status/permission indicators. Text, icon and state must not depend solely on color. |
| Progress / charts | Loading and saving use circular indicators; app update, Quick Mute, busiest apps and week comparison use linear indicators. Insights' seven bars use visible labels and semantic descriptions. A decorative indicator must not appear interactive or represent absent data as zero. |
| Empty / unavailable | Apps has separate Rules and History empty states; discovery has no-match/loading; Activity filters and Digest have empty views; Insights has loading, retry, no activity and insufficient coverage. Settings and Quick Mute expose relevant error/permission states. Preserve the difference between no data and failure. |
| Feedback | `AppToast` is the shared transient feedback; dialogs and sheets retain explicit confirmation for destructive scope. Async failures must remain visible and allow the applicable retry; do not report success merely because a visual state changed. |

## Android surfaces

- `android/app/src/main/res/layout/quick_mute_widget.xml`, its drawables
  and `QuickMuteWidgetProvider.kt` render the native
  launcher widget, not Flutter widgets. It is a non-resizable requested 3×1
  shortcut with a 44 dp rounded rectangle and three equal presets
  (**15m**, **30m**, **1hr**) separated by two short dividers. The bell and
  stop backgrounds follow the card's rounded corners. While muted, the timer
  and stop icon share the **End now** action. Notiflow centers a
  **Quick Mute** caption below the card when space allows.
  Launchers control placement and may add their
  own label. See [Quick Mute widget](quick-mute-widget.md) for sizing and states.
- `MediumOverviewWidget` (4×2 Quick Overview) and `LargeOverviewWidget`
  (4×4 Live Dashboard) use `OverviewControls` to size the same captionless
  Quick Mute row to the available width and height. Both adjust their
  metrics for available space and use **Digest** with **Caught up** at zero.
  The larger layout adds today's silenced count, compact muted app rows
  and a highlighted next change. They share the rounded card, dividers
  and light/dark colors.
- `DigestNotifier.kt` builds Catch-up Digest and Weekly Insights system
  notifications with a small icon, title, body/expanded text, private
  visibility and a separate public version. Tapping routes to the relevant
  app screen. Android controls system presentation.
- Installed-app icons/labels and Android permissions/file pickers cross
  the platform boundary. Do not infer platform appearance from Flutter mocks.
  Time pickers are Flutter Material dialogs wrapped by `showAppTimePicker`.

## Known differences and verification gaps

- `StitchSwitch` and parts of `StitchHeader`, Activity and other screens use
  local color constants; `PermissionScreen` uses several dark-default
  `AppTheme` aliases even in light mode. Their actual contrast and visual
  consistency need targeted review before changing them. Do not silently
  re-theme unrelated screens.
- The Insights busiest-app fallback currently uses the stored app identifier
  when its name is empty (`insights_screen.dart`), contrary to the repository
  rule that user-facing app lists use display names. This is a known source
  discrepancy, not an approved fallback design.
- Rules can display a runtime UNINSTALLED state from the installed-app cache.
  The current History card's UNINSTALLED badge is based on the dormant flag;
  that is not the same test. Do not assume their lifecycle states are identical.
- Category chips and some controls use custom gesture detectors; their effective
  screen-reader names, selected state, focus order and touch targets require
  real accessibility review. No blanket accessibility or contrast compliance
  claim is made here.
- The shared import and Apply Rules result heading retains its existing 24 dp
  icon and result typography, which differ from the bottom-sheet protocol's
  22 dp icon and title style. No visual harmonization has been made.
- This inventory is derived from source and existing documentation. It does not
  include a new screenshot survey of every runtime state, launcher, system
  picker, orientation, OEM or text scale. Consult [test protocol](test-protocol.md)
  and record actual device and TalkBack coverage for each change.

## Maintaining this inventory

When adding, removing or materially changing a UI component, update its row,
screen entry and relevant feature document in the same change. Check related
variants and both themes; share the implementation when its behavior matches,
and document necessary differences. Update the documentation index in
`APP_FEATURES.md` for new or removed Markdown files. Revalidate claims against
source rather than treating an old screenshot, sample value or test as proof
of current behavior.
