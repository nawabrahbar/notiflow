# Interactive What's New

**Status:** Implemented.
The app version is declared in `pubspec.yaml`; the current release is
**1.6.11+21** (version name 1.6.11, build 21). App pages read installed Android
package metadata rather than maintaining their own version values.

## Goal

Help people discover meaningful changes without making release notes an
interruption every time they open the app. A What's New bottom sheet should
explain changes briefly and, where useful, take users to the relevant feature.

## Agreed behavior

- Show the sheet automatically once on a fresh install and once after an app
  version update. Do not show it on every app launch.
- Also provide **Settings → About & Updates → What's new**, where it can be opened at any time.
- On a fresh install, wait until onboarding and startup permission prompts are
  finished before presenting it.
- Show features added since the last confirmed Google Play release as the
  current release. The expandable **Previous highlights** section shows the
  highlights of that last Play release, not the previous GitHub version.
- Make suitable items interactive: tapping an action opens the relevant page or
  Settings category. This includes Previous highlights. Informational changes
  without a useful destination do not need a navigation action.
- Keep the existing `< 900 dp` hub version-footer tap and tablet **About & Updates**
  update-check action for checking updates; What's New is a separate, clearly labeled entry under **About & Updates**.

## Sheet

Use the existing bottom-sheet visual language: Newsreader heading, Plus Jakarta
Sans body text, light/dark colors, rounded surface and a scrollable layout.
Follow the existing 560 dp maximum-width pattern for tablet sheets and respect
safe areas, larger text sizes and reduced motion.

- Heading: **What's new** with the installed version, for example **1.6.4**.
- Concise items with an icon, title and explanation of the change.
- Actionable cards include a visible, specific action such as **Explore
  History**. Make the action accessible by screen reader and keyboard.
- An expandable **Previous highlights** section contains the last Play
  release's feature cards without presenting them as new or displaying its
  version number in the section heading. Its expanded
  content has no bottom divider above the **Done** button.
- Provide a clear **Done** or close control; tapping outside or system Back
  should also dismiss the sheet consistently with the app's other sheets.
- Avoid decorative animations or interactive elements that do not help users
  understand or reach a feature. Opening a destination must never silently
  enable a setting, create a rule or delete data.

## Release content and destinations

The user confirmed **1.6.7** is the last version published on Google Play.
Version **1.6.8** and **1.6.9** were prepared and their publication is not confirmed.
The sections below are the maintenance reference for the 1.6.11 sheet.

### Current release: 1.6.11 (including 1.6.10 items)

| Change | Explanation | Action |
| --- | --- | --- |
| VIP People | Choose people or groups whose matching notifications can break through mutes in Rules apps. Manage VIPs in Settings or from Activity. Names are not verified identities. | **Open Notifications & Behavior**. |
| Custom app categories | Create and manage categories and icons, and browse them from Add Apps and Apply rules. | **Open App Categories**. |
| Sensitive content controls | Choose whether to hide detected sensitive content in newly recorded notifications. Detection can miss content and existing records are unchanged. | **Open Privacy & Security**. |
| More flexible backups | Optionally include categories and VIPs and restore supported sections when others are unavailable. | **Open Backup & Data**. |
| Refreshed navigation | A floating phone navigation bar and coordinated actions simplify page navigation. | Informational. |
| Dual Apps & exact-open | Manage cloned apps separately, copy existing rules when adding a clone, and open recent Activity/Digest entries in the original notification when available. | **Open Apps**. |
| Permanent block mode | Mute an app all day, every day without setting time pickers; cancelled immediately and saved in Activity. | **Open Apps** → Apps. |
| Overnight Quick Mute | One tap on Dashboard mutes overnight (default 9 PM – 6 AM) or schedules tonight's window. Hold the button to customize your hours. | **Open Dashboard** → Dashboard. |
| Privacy information in Settings | Read about sensitive content, Activity retention and backup privacy, and open the Privacy Policy from About & Updates. | **Open Privacy & Security**. |
| Encrypted local database | Activity, Digest and Insights database records are encrypted on this device; existing records migrate automatically. | Informational. |
| Separate Rules and History apps | Manage rule-based and History-only apps in separate tabs with simpler add flows. | **Open Apps** → Apps. |
| Clearer weekly comparison | Compare recorded notification counts with the previous week using labeled bars and a concise difference. | **Open Weekly Insights** → Weekly Insights. |

### Previous Play Store release: 1.6.7

| Change | Explanation | Action |
| --- | --- | --- |
| Quick Mute home-screen widget | Start a 15- or 30-minute notification mute, extend by 15 minutes, or end it with the countdown button. Quick Mute does not change the phone's sound mode. | **Open Dashboard** → Dashboard. |
| Weekly Insights | See recorded silenced notifications, busiest apps and recent-week comparisons. Insights stay on the device. | **Open Dashboard** → Dashboard, where the Insights report can be opened. |
| Digest that keeps up | Review notifications during active rules; Catch-up counts unread notifications, including new arrivals. | **Open Digest** → Activity → Digest. |
| Clear active Digest entries | Clear matching Digest records from Activity while keeping Insights and held notifications. | **Open Digest**. |
| Follow Notiflow | Instagram and Threads links appear at the bottom of Settings. | **Open Settings**. |
| Customizable Daily Catch-up Summary | Choose morning and evening times for quiet digests. | **Open Notifications & Behavior**. |
| Sunday Insights Summary | Enable a weekly Sunday recap when Insights collection is on and activity was recorded. | **Open Notifications & Behavior**. |
| Clearer summary controls | Time cards use time-of-day labels; one reset restores both daily times. | **Open Notifications & Behavior**. |
| Categorized Settings | Settings uses categories on phones and a split view on tablets. | **Open Settings**. |
| Tab-scoped Clear Log | Clear matching records from the active view and other Activity views. | **Open Digest** → Activity → Digest. |
| Refreshed Quick Mute card | Track the Dashboard timer with progress, +15m and End now. | **Open Dashboard** → Dashboard. |
| Saved Rules & Rate Notiflow | Create reusable rules and access the rating action from About & Updates. | **Open Saved Rules**. |

## Historical version notes

These are retained for older installed-version handling; they are not the
previous release section for 1.6.11. Version 1.6.10 retains its original
release highlights. Version 1.6.8 retains its existing highlights without the
privacy information card.

### Version 1.6.6

| Change | Explanation | Action |
| --- | --- | --- |
| Sensitive content protection | Detected codes, passwords, and financial details are hidden in newly recorded notifications. Detection is not guaranteed. Existing records and imported backups stay unchanged. | **Open Privacy & Security**. |
| Digest that keeps up | Active and ended rule windows can be reviewed; Catch-up counts unread notifications, including later arrivals or updates. | **Open Digest** → Activity → Digest. |
| Clear active Digest entries | Clear matching Digest records from Activity while keeping Insights and held notifications. | **Open Digest**. |
| Follow Notiflow | Instagram and Threads links appear at the bottom of Settings. | **Open Settings**. |

### Version 1.6.5

Daily Catch-up Summary supports customizable morning/evening times; Sunday
Insights Summary is optional; summary time cards use time-of-day labels with
one reset for both daily times. Each opens Notifications & Behavior.

### Version 1.6.4

| Change | Suggested explanation | Action |
| --- | --- | --- |
| Categorized Settings | Focus Shield stays at the top, with categories on phones and a split view on tablets. | **Open Settings**. |
| Tab-scoped Clear Log | Clear matching records from the active view and other Activity views. | **Open Digest** → Activity → Digest. |
| Refreshed Quick Mute card | Track active focus timers with a live progress bar, +15m extension, and End now controls. | **Open Dashboard** → Dashboard. |
| Saved Rules & Rate Notiflow | Create reusable schedule rules directly in Saved Rules, and share a rating anytime from About & Updates. | **Open Saved Rules**. |

### Version 1.6.3

| Change | Suggested explanation | Action |
| --- | --- | --- |
| Call-control options removed | The unreliable call-control and repeat-caller options have been removed. Notiflow does not control call ringing. | Informational; no action required. |
| Clearer History status | History-only entries now show a History status pill in Activity. | **Explore History** → Activity → History. |
| App Details polish | The Done button now matches the Rules page's Add app styling. | Informational; no action required. |

Recognized call-like notifications are left untouched, but call metadata is
not reliable for every calling app. Do not promise universal call detection or
claim that calls can be silenced or that repeat callers are handled.

### Historical highlights: 1.6.2 and earlier

Use a small, curated selection instead of copying the entire Play Store
description. Examples:

| Feature | Suggested explanation | Action |
| --- | --- | --- |
| History-only recording | Record notifications from selected apps without adding schedules. Quick Mute still applies. | **Explore History** → Activity → History. |
| Catch-up Digest | Review notifications silenced during completed rule windows. | **Open Digest** → Activity → Digest. |
| Apply rules to multiple apps | Reuse saved rules across several apps. | **Apply rules** → existing Apply rules flow, or Rules if it cannot be opened safely. |
| Quick Mute | Temporarily mute notifications without changing recurring rules. | **Open Dashboard** → Dashboard. |
| Backup and restore | Export or import a `.notiflow` configuration backup. Notification content is not included. | **Open Backup & Data**. |

If History or Digest is empty, the normal empty state should appear; navigation
must work without existing data. The sheet should not open a picker or trigger
an import, export, mute, permission request or other action merely because a
card was tapped.

## Show-once lifecycle

Implementation:

1. Determine the installed **version name**, rather than assuming a hardcoded
   version. The current version source used by Settings is
   `AndroidNotificationPlatform.fetchAppVersion()`. Using the version name
   means rebuilding the same 1.6.4 version with another build number does not
   repeatedly show the sheet.
2. Keep the last successfully presented version in local preferences, separate
   from rules and backups. For a fresh install there is no recorded version.
   For an existing installation upgrading to this feature, there is also no
   recorded version, so show the current supported release once.
3. Present after the main shell's startup notification-permission request has
   finished, while the app is resumed, the shell route is current, and the
   Dashboard is selected. A pending Digest navigation takes priority. If the
   user is on another tab, presentation is deferred until they return to the
   Dashboard or the app resumes there.
4. Record the version only after the sheet has actually been presented. A
   failed version lookup or interrupted presentation must not permanently mark
   an unseen release as shown. Log or surface failures according to existing
   conventions; avoid an endless retry or a guessed version.
5. Once presented, dismissing it by any supported route or choosing an action
   should not trigger another automatic presentation for that version. Opening
   it manually from Settings remains available regardless of seen state.

Clearing app data or uninstalling resets the local seen state. Failed
preference writes are logged and may allow another presentation. Missing
version information prevents automatic presentation; the Settings entry
remains available with an unavailable-version message. Unknown releases use
fallback text rather than incorrectly presenting 1.6.4 notes as current.

## Existing code and integration points

- `lib/main.dart`: chooses onboarding, permission recovery, or the main shell.
- `lib/presentation/screens/import_rules_screen.dart`: completes onboarding
  and enters the main shell.
- `lib/presentation/screens/main_navigation_shell.dart`: owns tab navigation,
  startup permission checks and the existing `openDigest()` action.
- `lib/presentation/screens/activity_screen.dart`: owns the selected filter
  and exposes History and Digest entry points.
- `lib/presentation/screens/dashboard_screen.dart`: opens Add Apps and the
  bulk Apply rules flow; the shell already exposes Dashboard and Rules tabs.
- `lib/presentation/screens/settings_screen.dart`: hub/tablet version details, update
  checks, and the permanent **About & Updates → What's new** entry.
- `lib/presentation/widgets/whats_new_sheet.dart`: release content, sheet
  presentation and seen-version persistence.
- `lib/presentation/widgets/import_summary_sheet.dart`: existing root-navigator,
  scroll-controlled, width-constrained bottom-sheet patterns.
- `pubspec.yaml`: current version declaration; Android build overrides can
  change the installed version name and build number.

After an action, the sheet closes. Dashboard, Apps, Activity and Weekly Insights
actions use the existing shell; Settings actions open the hub or the named
category. Standalone Settings opens the same category, or a shell for
Dashboard, Apps, Activity and Weekly Insights.
These links do not change settings or start backup, deletion or other actions.

## Content maintenance

Bundle release notes with the app so the feature remains offline and requires
no network permission or remote service. When preparing a release, ask the
user for the latest version actually published on Google Play if it is not
confirmed. Put all user-facing changes since that version into Current release,
and its previously shipped highlights into Previous Play Store release. GitHub
tags and builds alone do not establish Play publication. Update this document
and `whats_new_sheet.dart` together after publication is confirmed; do not
advance Previous release merely because an AAB was built or uploaded.
For unknown versions, show the unavailable-notes fallback rather than presenting
older notes as current.

## Verification checklist

- Fresh install: show once after onboarding and startup prompts; reopening the
  app does not show it again.
- Update from an older installation: show the new version once; restarting and
  rebuilding with the same version name do not show it again.
- Settings opens the sheet repeatedly on phone and tablet, in light and dark
  themes, without changing update-check behavior.
- Dismissal, Back, outside tap and each feature action do not cause duplicate
  presentation. An interrupted or failed presentation remains eligible.
- Check direct destinations, empty states, Back navigation, standalone Settings,
  pending Digest opening, denied permissions and app background/resume.
- Check larger fonts, screen readers, keyboard access, reduced motion and
  scrolling on small phones and tablets.
- Check unavailable version information, absent release notes, skipped
  versions and the installed build-name override. Confirm all text describes
  supported behavior and that no action changes user data without consent.
