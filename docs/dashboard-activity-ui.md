# Dashboard and Activity UI

## Status and scope

Implemented in the current checkout. This document records the Dashboard
metrics, Apps navigation label, Activity detail layout, and scoped clearing.
It supplements [Catch-Up Digest](catch-up-digest.md); it does not change
notification interception policy or retention.

## Dashboard metrics

- **Intercepted** counts recorded silenced notifications; **Permitted** counts
  recorded allowed notifications, excluding History-source entries.
- Counts come from the same native Activity log as the corresponding filters,
  not the number of managed apps or their current schedule decisions.
- The caption is **Recorded activity · last 30 days**. Deleted details no longer
  contribute; Insights aggregates are independent and may differ.
- Tapping Intercepted opens Activity with **Silenced** selected; tapping
  Permitted selects **Allowed** in the existing navigation shell. The filter
  strip scrolls to bring those selections into view.
- Counts refresh on native activity updates, foreground resume and Dashboard
  reselection. Loading displays a dash; failure displays
  **Recorded activity unavailable**, logs the error and does not invent zeroes.
- When counts first load, they animate from zero over 500 ms; subsequent
  changes animate from the currently displayed value. Screen readers receive
  the actual count rather than the intermediate numbers. Counts settle
  immediately when Dashboard is inactive or animations are disabled.
- Phone counts retain the 26 dp Newsreader style. Numbers and item labels share
  an alphabetic baseline when on one line; narrow layouts can wrap without
  shrinking the typography. Both phone cards have equal height.
- Phone Dashboard and Weekly Insights metrics share their surface and label
  styling, while retaining their separate layouts and interactions.
- MUTED and ALERTS badges were removed from Dashboard metrics. Intercepted uses
  a light orange tint from the primary palette; Permitted uses the green
  permitted surface. Dark mode uses restrained primary/secondary tints.
  Tablet cards retain their icons, larger counts and accent strips.

## Greeting motion

The existing time-based greeting icon plays a 1.4-second, non-looping effect
when Dashboard first appears or is revisited: the morning sun rises slightly,
the afternoon sun and evening moon brighten, and the night moon has two
twinkling stars. A subtle theme-colored glow accompanies the icon. The
effect settles when Dashboard is inactive and is skipped when the platform
requests reduced motion. The existing greeting text and time ranges remain
unchanged. See the [animation protocol](animation-protocol.md).

## Navigation and details

Phone and tablet navigation is **Dashboard | Apps | Activity | Settings**.
The Apps page header is **Apps**. Its Rules and History tabs have no counts or
selected checkmark and default to Rules on each visit. Both sections show the
same **MANAGED APPS** heading with their own count, including zero. Rules
retains **Apply rules**; History rows open their recording actions. Each tab
opens the relevant Add Apps flow. See [History-only tracking](history-only.md).
Rules and History app cards share their surface, outline, typography, icon
slot, spacing and chevron. History cards show recording status and omit the
Rules-only monitoring switch; tapping a History card opens its actions.

Activity details use the shared sheet height limit, app display names and
42 dp icons, not package identifiers. Single-message content scrolls within
the bounded sheet rather than expanding beyond the available screen. Tapping an
Activity or Digest entry attempts to launch the exact original notification
target from the bounded in-memory `PendingIntentCache` (same session only,
using API 34+ background-activity launch options), falling back to opening the
app's home screen when the cached intent is unavailable or expired.

In **Apps → Rules**, apps with Permanent / Always Block (`allDayBlock`) rules
display permanent-block summaries, and **App Details** surfaces a clear
informational note whenever an app's active rules cover 24/7 so users know
notifications are cancelled rather than snoozed indefinitely. When enabled
blocking rules together cover every minute of every day, including an enabled
Permanent Block, **Add Schedule Rule** is disabled and greyed out in App
Details without extra disabled-state text. The control is enabled again when
coverage is incomplete. Existing rules remain.

Activity and Digest distinguish original and cloned apps by Android profile.
Their conversations and Digest windows remain separate even when their package
names match. Legacy records without profile information remain attributed to
the primary profile. Clear Log's app selection remains package-scoped.

## Scoped Clear Log

Clear Log captures the active filter when opening its selection sheet.
Only apps with entries in that scope appear. App rows use display names,
icons or fallback icons, and the **APPS TO CLEAR** heading. The sheet uses the
shared heading, section heading and panel elements also used by backup sheets.

| Scope | Effect |
| --- | --- |
| All | Delete notification details and related Digest entries |
| Digest | Remove Digest membership from active and ended windows; keep Activity records, Insights counts and held notifications |
| History | Delete History-source records and their related Digest entries |
| Silenced | Delete silenced records and related Digest entries |
| Allowed | Delete allowed non-History records |

Deleting a record also removes it from other filters where that same record
appeared; these are overlapping views, not independent copies. Insights counts
remain. Recording configuration and schedules are unchanged.

The separate **Clear All** action sits above app selection and requires
confirmation for the captured scope. Cancel returns to the sheet without
clearing and preserves selections. **Clear selected** acts only on selected
apps in that scope. Empty scopes report that they are already empty.
This is not Reset All.
New notifications in an active window can appear in Digest after it is
cleared. Held notifications keep their existing release schedule.

## Quick Mute presentation

Dashboard presets are 15m, 30m, 1h and **Overnight** (using a responsive
two-row layout on narrow phones or enlarged text scales so labels do not
truncate). During an active global mute they are replaced by a green status
panel with **All apps muted**, an ACTIVE badge, remaining time, end time and a
remaining-duration progress indicator. **+15m** extends the existing mute;
**End now** ends it. Buttons stack on narrow layouts or with large text.
Existing global-mute behavior and call limitations remain unchanged.

Tapping **Overnight** during the configured window (default `9:00 PM` –
`6:00 AM`) starts an immediate global mute until the end time; tapping during
the day schedules the mute for tonight's window and displays a themed scheduled
banner inside the Quick Mute card with a **Cancel** action. Long-pressing
**Overnight** triggers haptic feedback and jumps directly to
**Settings → Notifications & Behavior → Overnight Quick Mute** to customize the
start and end times.

Quick Mute changes notification delivery only; it does not change the phone's
ringer mode. Dashboard retains all four presets (`15m`, `30m`, `1h`,
`Overnight`); the compact 3×1 home-screen widget uses only `15m` and `30m`.

The [Android home-screen widget](quick-mute-widget.md) uses this same native
global mute. Changes from either surface refresh the other, including after
foreground resume. Quick Mute actions await native persistence; failures show
an error, missing Notification Access offers setup, and stale hydration cannot
overwrite a newer Dashboard action. The countdown returns to presets at expiry.

## Implementation and verification

Relevant files:

- `lib/presentation/screens/dashboard_screen.dart`
- `lib/presentation/screens/main_navigation_shell.dart`
- `lib/presentation/screens/activity_screen.dart`
- `lib/presentation/widgets/quick_mute_card.dart`
- `lib/domain/engine/activity_grouping.dart`
- `lib/platform/android_notification_platform.dart`
- `android/app/src/main/kotlin/com/notificationhandler/notification_handler/NotiflowDatabase.kt`

Targeted widget checks passed for Dashboard filter navigation, live count
updates, unavailable counts, large counts, equal phone card heights, baseline
alignment, and light/dark phone/tablet text contrast. Debug builds were
installed and launched on the connected Android phone without clearing data.
Installation is not proof of every visual or notification-policy scenario.

Scoped deletion has widget and native instrumentation coverage in the
repository; this documentation update did not rerun those suites. Further
device checks should cover cancellation, overlapping History/Silenced records,
Digest-only removal, newly arriving notifications while a clear sheet is open,
TalkBack and extreme text scaling.
