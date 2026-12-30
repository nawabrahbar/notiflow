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
requests reduced motion or Appearance → Animations is Off. The existing greeting text and time ranges remain
unchanged. See the [animation protocol](animation-protocol.md).

## Quick Mute and summary motion

Quick Mute smoothly morphs (scale + fade + size over 320 ms) from the duration
choices into the active sanctuary panel, and reverses cleanly on ending, expiry
or interruption. When Quick Mute activates, extends, or returns to the
foreground, its paused-bell icon plays a calm two-cycle breathing aura over
1.6 s before settling to rest.
Its remaining-progress bar eases to a changed value over 250 ms, including
after an extension. The countdown and progress continue to update when
decorative animations are disabled.

Dashboard sections enter with a brief staggered cascade (45 ms step, 10 dp
rise), metric counts roll vertically like an odometer while exposing the final
value to accessibility services, and interactive cards and Quick Mute pills
respond with tactile press-down spring feedback (`TactilePress`).

The Digest title crossfades over 220 ms when its count or state changes. A
520 ms, one-time icon highlight and gentle tilt mark an increase after a
successful initial load. Errors and recovery do not imply new notifications.
The accessibility label always exposes the current title, not an outgoing
value. The Weekly Insights card keeps its `Icons.insights_rounded` icon with a
subtle 520 ms entrance rise when the Dashboard becomes active.
These effects settle immediately when Dashboard is inactive, the platform
requests reduced motion, or Appearance → Animations is Off. They do not
change card navigation or the underlying data.

## Navigation and details

Phone and tablet navigation is **Dashboard | Apps | Activity | Settings**.
On phones, the navigation shell extends its body beneath the floating pill.
Dashboard and Activity do not reapply a bottom safe area within that overlay;
scrollable Dashboard, Apps, Activity and Settings content keeps enough bottom
clearance to scroll clear of the pill. The surrounding bottom-navigation area
shows the page content rather than a full-width background panel.
Phone lists reserve the navigation inset plus a compact 12 dp end gap, rather
than stacking the old fixed bottom spacers on top of the overlay clearance.
Apps actions (including Apply rules and selection deletion) and Activity's
History Manage apps action float above the navigation pill, not underneath it.
Settings category pages opened as separate routes retain their own spacing.
Switching top-level tabs plays a subtle 220 ms crossfade and 8 dp upward glide
while keeping each tab's state in the `IndexedStack`.
The phone navigation uses one selection highlight that slides beneath the
destination's icon and label over 320 ms with `easeOutCubic`, with tactile
press feedback on tap. Icon and label colors transition with the slide.
At Dashboard and Settings, the highlight's outer side gap matches its top and
bottom gaps, keeping its rounded corners aligned with the navigation pill.
Page switching and selected accessibility semantics update immediately;
rapid selections redirect the in-progress slide. Platform reduced motion or
Appearance → Animations Off shows the final highlight, tab and colors
immediately.
The tablet rail is unchanged.
The Apps page header is **Apps**. Its Rules and History tabs have no counts or
selected checkmark and default to Rules on each visit. Rules groups managed apps
under **RESTING NOW** when their current decision is muted and **CAN REACH YOU**
when it is allowed. Paused and known uninstalled apps appear separately under
**PAUSED & UNAVAILABLE**. Each heading shows its own count; the first two remain
visible when empty. Grouping and card badges use the same decision and refresh
with repository changes, schedule-minute boundaries, override transitions and
foreground resume. Rules retains **Apply rules** and selection across groups.
History keeps its **MANAGED APPS** heading and recording actions. Each tab opens
the relevant Add Apps flow. See [History-only tracking](history-only.md).

Apps floating actions move together over 500 ms with `easeInOutCubic`, without
scaling. Switching to History slides Apply rules out to the right while Add app
moves down into its place; returning to Rules reverses that movement. Add app
always opens the currently selected tab's flow, including during the transition.
Entering Apps slides its visible actions in from the right. Leaving switches
the page immediately while a non-interactive copy of the actions slides out;
returning early cancels that copy. The exit starts from the current animated
position, even when a Rules/History transition is interrupted. Reduced motion
or Appearance → Animations Off shows the final state without movement.
Existing empty-state Add Apps controls, floating-action visibility and
selection-mode deletion remain unchanged.
Normal Apps actions bypass Scaffold's additional FAB movement animation:
their scroll-driven label collapse/expansion keeps both right edges anchored,
including on tablets and when scrolling reverses mid-transition. The
coordinated slide still controls Rules/History and navigation movement.

Long-press a Rules app to select multiple apps. Each section has a
**Select all** action for its own apps. When all apps in that section are
selected, the action becomes **Deselect all**, leaving selections in other
sections unchanged. Empty
sections have a disabled action. The compact section headings retain their
height in selection mode, reserving horizontal space for the action even
before selection. Their inline actions have a shorter touch target than a
standard 48 dp button. A destructive **Delete selected** floating
button appears at the bottom right in place of the usual floating actions.
Deletion still requires confirmation; leaving selection mode restores the
normal actions.
Rules and History app cards share their surface, outline, typography, icon
slot, spacing and chevron. History cards show recording status and omit the
Rules-only monitoring switch; tapping a History card opens its actions.

Activity's **History → Manage apps** button uses the same 500 ms eased right-side
slide. Selecting History slides it in; selecting another Activity tab slides it
out and immediately removes its tap and accessibility actions. Main-navigation
entry and exit use the same effect without delaying page switching. Interrupted
filter changes reverse from the current position; early return to Activity
cancels its outgoing copy. Its History picker, scroll-driven label collapse,
theme and placement above the phone navigation are unchanged. Reduced motion
or Animations Off skips the slide, including when toggled during a transition.
Unavailable Activity data still suppresses the action.

Activity details use the shared sheet height limit, app display names and
42 dp icons, not package identifiers. Single-message content scrolls within
the bounded sheet rather than expanding beyond the available screen. Tapping an
Activity entry opens its details sheet. Tapping an expanded Digest
entry attempts to launch the exact original notification target from the bounded
in-memory `PendingIntentCache` (same session only, using API 34+
background-activity launch options), falling back to opening the app's home
screen for primary-profile entries when the cached intent is unavailable or
expired. For Dual/cloned profiles (`userId != 0`), fallback attempts a
profile-scoped `LauncherApps.startMainActivity` launch and never falls back to
the primary profile; if that profile cannot be launched directly, Notiflow
shows an informational toast explaining that the original notification is no
longer active. Each Digest entry
also has a **Notification details** icon that opens the same details sheet
without launching the original. For entries without a valid positive event ID,
the details remain readable, but deletion actions are unavailable.
Signal Importance badges, reasons, feedback and the separate important-items
section are no longer shown. The regular Digest and VIP shortcuts remain.
New notification messages have trailing whitespace and a recognized repeated
invisible-padding sequence removed before the 1,000-character storage limit.
Activity and Digest display apply the same padding cleanup to previously stored
messages without changing their database rows or backup contents. Internal
line breaks, joiners and text following a similar sequence are preserved.
When sensitive notification content is hidden, Activity and Digest show an
available masked title or sender. If neither identifies the sender beyond the
app name, they show **Sender unavailable**. The existing details **Open**
action can open the original target when available or the app otherwise.
Hidden entries remain separate and do not offer the VIP shortcut. This cannot
recover information that was not provided or saved.
For newly posted notifications, Activity and Digest exclude a narrow set of
background-status candidates from Gmail, Snapchat, Instagram and WhatsApp.
The notification must contain an exact app-specific sync, message-update,
upload or backup phrase, active Android progress, and no conflicting message
content, conversation metadata or non-status category. Classification is
conservative and imperfect. Wording and metadata vary across app versions and
languages, and the current phrases have not been verified against live
notifications. Unrecognized or ambiguous posts remain eligible for recording.
This filter does not change the existing delivery or snoozing rules. Existing
records are not deleted. Eligible excluded posts continue to count in Insights.
In light mode, Activity record and Digest cards use a light surface distinct
from the page, with a slightly deeper light surface behind their messages.
Group counts retain a separate tint. Dark-mode colors are unchanged.
Activity cards offer a compact VIP shortcut for eligible sender names.
Grouped cards place it below the expand control, aligned with the first message
preview, and single-message cards place it alongside the preview. Phone card
previews sit close to the sender name and use one line with an ellipsis when
needed. Message panels keep compact bottom padding while their VIP shortcut
retains a 48 dp touch target; the details sheet retains the full message.
Details provide a full-width **Add to VIP** or **Edit VIP** button instead of
a sender-row pill.
Both shortcuts open the same Add or Edit sheet as the
[VIP People page](sender-rules-and-signal-digest.md#3-entry-points-and-controls)
without navigating away from Activity.

Expanded Digest entries center their time below the app icon when it fits
beside the sender, keeping the sender and message aligned with the app name.
The time column expands when a longer label or enlarged text needs more room,
avoiding overlap. The entry keeps its existing open and notification-details
actions.
The phone Activity section heading and Clear Log action wrap when needed.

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
the primary profile.

## Activity filters and deletion

The Activity header has a search action immediately before the filter controls.
Opening it fades the title early as the search icon glides left and a rounded
capsule expands from it into the field. The placeholder fades in near the end.
The compact search surface aligns with the adjacent filter outline while
retaining a 48 dp interaction area, with the icon and text vertically centered.
Empty search closes on focus loss with the
transition reversed. A nonempty query stays visible when it loses focus.
Reduced motion or Animations Off shows the final state immediately.
Search matches app display name, title, sender, message and subtext without
case sensitivity. It combines with app, date and Digest unread filters across
all five tabs. Search is session-only and Reset All clears it. Clearing search
and clearing filters are separate actions.

Search applies before Activity grouping and to individual Digest entries.
Counts, Digest review and Clear Log reflect the matching results. Clear Log
warns when search limits its scope. Search does not modify existing records.
When no results match, Activity shows a search-specific empty state.

Activity waits 200 ms after the last meaningful edit before searching. Clearing
the query restores the cached unsearched results immediately. The screen caches
display data and normalized fields in memory, and rebuilds the search index
when the underlying records, app metadata or effective filters change. Normal
tab switches reuse the results. Above 500 eligible Activity and Digest entries
combined, matching, counts and conversation grouping run in a background
isolate. Only the latest query and data snapshot can update results. While
results are pending, list actions and Clear Log are unavailable.

Activity cards and Digest windows are built on demand, without a search result
cap. The index still scans the eligible text for each settled query. Loading,
refreshing and indexing a large history still require time and memory, and
expanding a Digest window displays its matching messages together.

The Activity header opens a filter sheet for app profiles and dates. The Apps
section starts expanded; its **Apps** heading toggles the list, with a chevron
aligned to the right. Screen readers receive the selection
summary. Initially the list shows up to ten app profiles; **+ more** reveals
ten more per tap, expanding the list without a separate scroll area. With more
than fifteen profiles, **Search apps** filters all display names locally and
starts again with up to ten matching profiles. Clearing the search restores the
first batch without changing selections; no matches are shown separately from
no apps. The sheet itself scrolls without a visible scrollbar.
Collapsing it preserves the draft selection. App choices are
independent for original and cloned profiles.
Original apps have no profile
subtitle; identified clones have a smaller **Cloned** subtitle. When clone
identity is uncertain or multiple profiles need distinguishing, the profile
number remains visible. Date choices are All, Today,
Last 7 days, Last 30 days and an inclusive custom range, interpreted as local
calendar days. The Digest tab additionally offers Unread only at the top of
the sheet, above the app and date sections. App and date
filters stay applied across all five tabs; Unread is remembered but applies only
to Digest. Filters last for the current app session and Reset All clears them.
The filter icon indicates filters effective on the current tab. When any are
effective, it shares a compact, softly outlined group with a clear icon whose
inner edge rounds toward the icon. Each action retains a 48 dp touch target;
the clear icon resets app, date and remembered Digest unread filters without
opening the sheet. Clearing does not delete Activity records. The group returns
to a single filter icon when no filters are effective on the current tab. Over
250 ms, the filter icon slides left before the clear icon scales and fades in
with the outline; on clearing, the clear icon and outline disappear before the filter
icon returns. After applying in the sheet, filtering takes effect immediately,
and the header transition begins once the sheet finishes closing so it remains
visible. Platform reduced motion or Appearance → Animations Off shows the
final state immediately.
Date preset rows use the denser radio-list layout while retaining accessible
touch targets and normal text scaling.

The filter sheet shares Clear Activity's panel, app-row, icon and secondary
button styling. Clear and Cancel scroll with the filters; a text-only Apply
button floats above the content. At the bottom, the same Apply button aligns
after Clear and Cancel, matching their height and corner radius;
the actions wrap when needed for the available width or text scale.
The sheet edits a draft. **Clear** resets the draft and **Apply** commits it;
Cancel, Back or dismissal leave the applied filters unchanged. Counts and
grouping use events matching the app and date filters, not hidden events.
Activity groups those events before selecting the History, Silenced or Allowed
tab, so an intervening event from another tab still separates conversations.
Clear Log remains scoped to the selected tab. Opening a filtered Digest
card marks only displayed versions read. When Unread is active, read messages
remain visible in the expanded card until it is closed; the card cannot be
swiped during that temporary state.

Clear Log captures matching records when the selection sheet opens. It lists
only matching app profiles, using display names and icons. Its compact
**APPS TO CLEAR** heading uses the shared small section-heading variant. The
icon-only clear-all action has an accessible scope label and requires a
confirmation; Clear selected applies to the selected profiles. Swiping a card
offers Undo. Both actions delete the selected records from every Activity view,
including Digest; hidden records and records that arrive or change after the
snapshot are preserved. Delete failures and stale records are reported.

Activity views overlap rather than storing independent copies. Deletion does not
clear Insights aggregates, schedules or held notifications, and does not delete
the source app's notification. New notifications can appear in active Digest
windows. Clear Log is not Reset All.

## Quick Mute presentation

Dashboard presets are 15m, 30m, 1h and **Overnight** (using a responsive
two-row layout on narrow phones or enlarged text scales so labels do not
truncate). During an active global mute they are replaced by a green status
panel with **All apps muted**, an ACTIVE badge, remaining time, end time and a
remaining-duration progress indicator. **+15m** extends the existing mute;
**End now** ends it. Buttons stack on narrow layouts or with large text.
The active panel uses compact vertical padding and progress-bar spacing to
reduce the height difference from the presets, without enforcing a fixed height.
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
`Overnight`); the three home-screen widgets offer `15m`, `30m` and `1hr`.

The [Android home-screen widgets](quick-mute-widget.md) use this same native
global mute. Quick Overview and Live Dashboard open Apps or Activity → Digest
from their metrics. Opening Digest from a widget does not acknowledge a
summary notification. Changes from either surface refresh the other, including after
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

Scoped deletion and filters have focused widget and database tests. Real-device
checks should cover concurrent arrivals, TalkBack and extreme text scaling.
