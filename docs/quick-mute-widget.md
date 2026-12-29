# Android home-screen widgets

## Status and scope

The shared Quick Mute flow is integrated, and the small 3x1 widget has
passed on-device layout tests. Live launcher alignment and interactions, OEM
background behavior and accessibility checks remain pending.
See [verification](#verification-and-maintenance) and the
[test protocol](test-protocol.md); rendering tests alone do not establish
end-to-end notification behavior.

Each widget is a shortcut to Dashboard Quick Mute, not a second mute setting.
It uses the existing notification policy. It does not
explicitly change alarms or media volume, per-app recurring rules, or the exceptions for
paused apps, per-app temporary allows and recognized call notifications.
Quick Mute is notification-only and never changes the phone's ringer mode.

## Confirmed controls and layout

Choose a separate entry in the Android widget picker. The existing small
widget stays in place. All three request fixed sizes without resize handles.
Launchers control actual placement and available space.

| Widget | Requested size | Content above the shared Quick Mute controls |
| --- | --- | --- |
| Notiflow Quick Mute | 3×1 | Controls only, with a caption below when space permits |
| Notiflow Quick Overview | 4×2 | Two tappable metrics with icons: muted apps and unread Digest items |
| Notiflow Live Dashboard | 4×4 | Silenced today, unread Digest items, muted apps and the next change |

### Overview data and navigation

Tap the muted-app count or list to open **Apps → Rules**. Tap the unread
count to open **Activity → Digest** without marking a notification or Digest
item read. These shortcuts work on launch and while the app is running.
Widgets display app names and counts, never notification text or senders.

- **Muted apps** counts enabled managed profiles whose ordinary notifications
  would currently be blocked. Dual copies count separately. Paused apps and
  unmanaged packages are not counted. Quick Mute can affect more apps than
  this count indicates. Notification-specific exceptions like VIP senders
  cannot be inferred from the app alone.
- **Unread in Digest** counts unread non-summary events in active and ended
  Digest windows, not windows or the number of currently held notifications.
- **Silenced today** counts visible silenced Activity entries since local
  midnight, excluding duplicate group summaries. This is not an Insights
  total. Reviewing Digest doesn't lower it, but deleting Activity can.
- **Live Dashboard** lists up to three muted apps, earliest resume first,
  with display names, icons and end times. It shows how many more are muted.
  Short rows and enlarged text can reduce the number shown. An unavailable
  icon uses a bell. **No end set** means no resume was found. **Next** shows
  the earliest effective mute or resume across managed profiles. Overlapping
  rules that leave the app muted do not produce a false resume. Times use
  Android's local clock format.

The two larger widgets show the same three presets or active controls at
the bottom, without the small widget's caption. Missing Notification Access
shows setup instead of a false muted-app total. A failed count is unavailable,
not zero. There are no pinned rules, Focus Sessions or Quiet Events.

### Sizing the overview widgets

The overview layouts use the launcher's width and height together. On
Android 12 and newer, each supplied widget size gets its own layout. When
the launcher provides only ranges, portrait uses the narrow width with
the tall height, and landscape uses the wide width with the short height.

- Quick Overview uses the room above the controls for larger icons, count
  text and labels. Both widgets pair **Caught up** with **Digest** at zero,
  and show **Unread in Digest** when there are waiting items.
- Live Dashboard starts directly with the statistics, without repeating the
  app name or logo. App icons and names grow without spreading a short list across
  the entire card. The next change has a separate highlighted status area.
- On Android 12 and newer, `OverviewControls` scales the 48 dp action row
  up to 64 dp on Quick Overview and 72 dp on Live Dashboard. Presets, the
  timer, dividers and icons scale with the row. Short hosts and older Android
  versions keep the compact row. The standalone 3×1 design is unchanged.

Launchers can still scale each widget differently after rendering. The
layout checks measure the supplied Android sizes, not final screen pixels.

### Shared controls

| State | Controls and result |
| --- | --- |
| Inactive | **15m**, **30m** and **1hr** start the shared global notification mute for 15, 30 or 60 minutes |
| Active | **+15m** extends the mute. The red countdown and stop icon share one **End now** action. |
| Notification Access missing | **Set up** opens Android Notification Access settings; no mute is created |
| State unavailable | An unavailable message links back to Notiflow instead of displaying invented success |

On the small widget, Notiflow centers **Quick Mute** below the card on a transparent background.
The caption uses white medium-weight text with a dark shadow. If the launcher
reports less than 56 dp of available height, the widget hides the caption to
keep the controls usable. A launcher may also draw its own label, so two
names can appear. The widget picker name remains **Notiflow Quick Mute**.

The small widget uses one rounded rectangle. Light mode pairs a warm ivory
surface with deep olive, dark mode pairs charcoal with pale pistachio, and
System follows the device. The card and caption are centered vertically
as a group. The visible card is 44 dp tall with a 16 dp corner radius and
shrinks on shorter rows. The bell and stop backgrounds are 34 dp rounded
squares with an 11 dp radius so their corners follow the card's curve
across the usual 5 dp inset. Tap targets extend to 48 dp tall when space allows.

When idle, a single paused-bell badge leads three equal-width presets
separated by two short dividers. Bold numbers use a 17 dp base size with
smaller **m** and **hr** suffixes. Below 180 dp wide, the badge hides and
the base size drops to 16 dp, then 14 dp below 150 dp. All three presets
remain available. Tapping the badge, caption or space outside the controls
opens Notiflow. **Overnight** remains a Dashboard-only preset.

During a mute, the wider end control shows a live countdown and a stop
icon on a contrasting rounded square. Tapping either ends only the temporary
global override without confirmation. App-specific overrides and recurring
schedules remain intact. The countdown reserves space for hours on long
mutes. Below 180 dp wide, **+15m** shortens to **+15** while retaining its
full accessibility description. Below 150 dp the stop icon hides
to preserve text and tap areas. The red timer still ends the mute and is
labeled **End now** for accessibility. Missing access replaces the controls
with a full-width **Set up** action.

The bell vector is Google's
[Material notifications_paused outlined icon](https://github.com/google/material-design-icons),
licensed under [Apache 2.0](https://github.com/google/material-design-icons/blob/master/LICENSE).

Dashboard retains its presets, live status, extend and end controls. Actions
are disabled while their request is pending. Native write failures show an
error and permit retry. Missing access offers a **Set up** toast action.
A failed foreground state refresh is displayed with **Retry** rather than
silently replacing the current display with an empty state.

## Persistence and concurrency

The existing `notification_handler_schedules` / `payload` JSON remains the
only authoritative Android global-override store. Widget instances do not
store independent countdowns, durations or mute flags.

Native operations serialize through `NativeScheduleStore.resetLock`, read the
current payload, synchronously commit it and reconcile held notifications.
Widget rendering and alarm changes use the same lock, preventing stale widget
refreshes from overwriting the state rendered by Reset All.
The effective global entry uses the evaluator's existing precedence:
`global_mute`, then `global_allow`, then legacy `global`; the selected entry
must be an active block to display a mute. Extend preserves its original
start and adds 15 minutes to its current end. An already expired mute starts
a fresh 15 minutes when Extend reaches native storage.

Ordinary Flutter schedule synchronization preserves these native global
entries while updating managed apps, rules and per-app overrides.
A legacy Flutter global is seeded only if no native payload exists.
A saved empty payload after Reset All is authoritative, not a signal
to seed old Flutter preferences.

Flutter reads native globals before initial sync and again on native changes
and foreground resume. Hydration started before a newer Dashboard mutation
must not overwrite it; reads during a mutation are deferred until afterward.
Flutter global cache entries are not persisted once native ownership exists.
The Android payload remains available after Flutter/process restart.

Replace-all legacy backup import, replace-all preset application and Reset
All Rules explicitly clear native globals, matching their existing behavior
of clearing temporary overrides. Selective rule restore does not change an
unrelated running Quick Mute. Portable rule backups do not add a widget
state category.

A successful commit followed by a held-notification reconciliation failure
is reported explicitly as **saved, but held notifications could not be
updated**. This is not a rolled-back operation; inspect the current state and
retry from Notiflow. Failed native commits must not produce a success response.

## Background lifecycle and limitations

All instances render from the same payload. Native changes, app theme changes,
listener connection changes, reboot, app replacement and clock/time-zone
changes request widget refreshes. Removing the last widget cancels its expiry
alarm; it does not end Quick Mute or delete schedules.

For the overview widgets, activity changes, reviews and deletions request a
background refresh. Bursts share a 500 ms update window. The renderer queries
aggregate counts rather than loading notification content and only looks up
icons for the first three muted apps when a large widget is present. One
inexact, non-waking alarm requests the next scheduled change or local midnight
for the daily count. The existing Quick Mute expiry alarm stays active even if
only an overview widget remains. No separate widget database is maintained.

A native countdown is rendered by Android, without a repeating per-second
app worker. One inexact expiry alarm requests refresh and held-notification
reconciliation. Android also requests normal widget updates at a 30-minute
minimum interval. NF-001 adds no exact-alarm permission,
foreground service, network permission or polling service.

The policy uses the absolute saved end timestamp. Launcher updates
and inexact alarms can be delayed by Doze, battery restrictions, a stopped
app or the launcher. The countdown can run past zero and controls can remain
stale until the next refresh, especially while the phone sleeps. New
notifications no longer match the expired global override. Every action rereads current state, so stale
Extend does not extend an expired end. System-theme changes while the app
is closed may likewise wait for the next widget update.

Notification Access is required. Granting it does not guarantee that an OEM
will keep the listener connected; inspect Notiflow's permission/health setup
if notification interception is unavailable. Releasing already held
notifications still depends on the listener and Android snoozing support.

## Reset All

Reset All writes the canonical empty schedule payload, releases held
notifications using the existing reset path, clears data, refreshes the
widget and cancels pending expiry alarms. Widget placement is owned by
the launcher and remains, showing the default presets (or setup if access is
missing). A pre-reset mute must not return on resume or restart.
See the [Reset All protocol](reset-all-protocol.md).

## Verification and maintenance

### Responsive layout refinement (NF-033)

All 16 targeted widget tests passed on the connected phone. They include
340×160 dp and 384×410 dp layout measurements, reduced and enlarged control
rows, sparse app lists, Digest label changes and reapplying compact sizes.
The updated debug build was installed in place and launched. These checks
did not inspect the final home-screen appearance.

### Initial Quick Overview and Live Dashboard integration (NF-033)

The focused run passed 17 JVM tests (`WidgetScheduleTest` and
`QuickMutePayloadTest`), two Flutter navigation tests and 15 Android
instrumentation tests on the connected phone. The latter covered all three
widget renderers and three isolated database cases for counts, review,
deletion and group summaries. Debug and release APKs included all three
providers. The debuggable build was installed in place and launched.

These checks exercised Android layout inflation and reapplication, not
launcher placement, real home-screen taps or alarm timing under Doze.

### Initial small 3x1 widget redesign (NF-033)

The focused `QuickMuteWidgetTest` run passed six tests on the connected
phone. The 504-case renderer matrix checks both themes, three text scales
and idle, active and setup states, including a two-digit hour countdown.
Separate checks cover all three preset expiry times in an isolated payload,
corner alignment, smaller unit suffixes, the shared timer/stop action,
55/56 dp caption boundary, recovery from the unavailable state and tap target
bounds. These tests measure Android `RemoteViews` without changing real mutes.
They do not establish exact placement relative to a launcher's icons.

### Fixed compact 3x1 widget (2026-12-10)

The previous launcher-label approach was built and installed in place on an
Android 17 CPH2573. Focused `QuickMutePayloadTest` passed 9 tests and
`QuickMuteWidgetTest` passed 4 tests, including a 504-case renderer matrix.
The installed provider reports resizing disabled. The shortened card and
external label still require visual verification in the launcher; displaying
the external label cannot be guaranteed by Notiflow. Existing widget
placements may need to be removed and re-added.

The release APK SHA-256 is
`ea5bd6303ac1bef06f031db4b3016b0dc3befcfbfaf04d6f5b060e42cbdea46e`.
See [testing](testing.md#53-fixed-compact-3x1-widget-2026-12-10) for the
commands and limits of these checks.

### Historical resizable 3x1 widget refresh (2026-12-10)

The previous renderer and release included a compact in-widget title and
resizing. These results predate the fixed-size widget change.

| Check | Observed result |
| --- | --- |
| Focused `QuickMutePayloadTest` and Kotlin compilation | 9 JVM tests passed; app and Android-test Kotlin compiled, and matching debug APKs assembled |
| `QuickMuteWidgetTest` on Android 17 | 4 passed; 504 renderer configurations cover idle/active/setup, both themes, 110–500 dp widths, 40–180 dp heights and 1x/1.3x/2x text |
| Release build and in-place phone update | 1.6.6+16 built and installed with `adb install -r`; matching signing certificate; `MainActivity` resumed |
| Packaged widget resources | Manifest provider registration and countdown resources present in the release APK |

The renderer checks assert the 3x1 default and bidirectional resize metadata,
4 dp padding on all sides, 2 dp between controls, matching 12 dp radii, and
the compact provider title at one-row height and its absence at taller sizes.
They also check the countdown inside the clickable red **End now** button. Tests use isolated
preferences and do not invoke widget actions or change real schedules.
No full test suite was run. Actual launcher placement and interaction,
notification delivery, Doze/OEM behavior and TalkBack remain unverified.

```bash
./android/gradlew -p android :app:testDebugUnitTest \
  --tests 'com.notificationhandler.notification_handler.QuickMutePayloadTest' \
  :app:compileDebugKotlin :app:compileDebugAndroidTestKotlin \
  :app:assembleDebug :app:assembleDebugAndroidTest
adb -s 15177ee4 shell am instrument -w \
  -e class com.notificationhandler.notification_handler.QuickMuteWidgetTest \
  com.notificationhandler.notification_handler.test/androidx.test.runner.AndroidJUnitRunner
flutter build apk --release --android-skip-build-dependency-validation
```

The fresh release APK SHA-256 is
`3ea3ecf6419227f31120358cedc1a6f77f31416d18cafa6cf8fa4d1055aaedf9`.
The installed app was updated in place and launched; neither Notiflow nor its
user data was removed. The test companion was removed after verification.

### Historical 3x2 visual refresh (2026-12-09)

The following verification records the previous 3x2 design; it is superseded
by the compact 3x1 layout.

These results cover the notification-only Quick Mute widget.

| Check | Observed result |
| --- | --- |
| Full `flutter test --reporter expanded` | 339 passed, including disabled Dashboard preview and responsive checks |
| Changed-Dart analysis with `--no-fatal-infos` | No errors or warnings; 14 informational lints |
| Native JVM suite and debug/app-test Kotlin compilation | 50 passed; both Kotlin source sets compiled |
| Final `QuickMuteWidgetTest` on Android 17 | 2 passed; reapplication and 180 render combinations across idle/active/setup, both themes, 180/200/250/320/500 dp widths, 110/180 dp heights and 1x/1.3x/2x text |
| Release packaging, identity and in-place update | 1.6.6+16 installed and launched; installed APK hash matches the verified release; non-debuggable, no `INTERNET` or phone-sound permissions; widget provider registered |

Previously installed release SHA-256:
`534ee0b7bdde01cced8ea55eeb03f39238161f945f2f921d6d11feb6caa1a15d`.

The renderer checks cover the prior title/subtitle, two preset icons, progress
values and clearing, red End now/reset to preset colors, absence of a
phone-sound preview and unclipped controls. They use isolated preferences and
do not invoke widget actions or alter real schedules. Only their companion
test app and four generated cache images were removed afterward, not Notiflow.
The [verification record](testing.md#52-historical-resizable-3x1-widget-refresh-2026-12-10) lists
the commands and remaining manual checks.

Existing launcher-owned placements from this design may retain their previous
size until the launcher updates or the widget is added again.

### Initial 4x2 integration (2026-12-09)

| Check | Observed result |
| --- | --- |
| Full `flutter test --reporter expanded` | 337 passed |
| Analysis of all changed Dart files with `--no-fatal-infos` | No errors or warnings; informational lints remain |
| Native JVM suite and debug/app-test Kotlin compilation | 48 JVM tests passed; both Kotlin source sets compiled |
| `QuickMuteWidgetTest` on the Android 17 phone | 2 passed: RemoteViews reapplication and light/dark layout at 250/500 dp widths with 1x/2x text |
| Fresh release packaging and in-place installation | 1.6.6+16 installed and launched; widget provider visible to Android; no Notiflow uninstall or data reset |

Automated cases cover native merge/seed/reset precedence, legacy globals,
extension boundaries, per-app and call exceptions, channel failure propagation,
stale hydration, native-first persistence, replace-all clearing and Dashboard
failure/setup/expiry presentation. Native storage concurrency and actual
launcher interactions are not established solely by mocked repository tests.

The renderer tests used a temporary matching debug app and companion test APK
with isolated theme preferences; they did not send widget actions or change
the user's schedules. The release was restored afterward and only the
companion test app was removed.

Select affected checks using the [test protocol](test-protocol.md), including
renderer instrumentation when rendering changes and release packaging when
required. Ask permission with a concrete reason before any full-suite run;
the historical results above are not a requirement to rerun everything.
These checks do not establish all OEM, launcher, TalkBack or Doze behavior.
On a phone, verify:

1. Add two widgets; start in one, extend in Dashboard, end in the other.
2. Restart Notiflow during a mute; verify the same end time.
3. Remove Notification Access, tap setup and return without false success.
4. Check expiry, a clock/time-zone change, reboot, app/system themes and resize.
5. With permission to reset isolated test data, run Reset All during a mute,
   then resume and restart; verify no mute reappears and placement remains.
6. Check call/paused-app exceptions, held-notification release, TalkBack,
   enlarged text and background restrictions on the actual launcher.

Do not reset a user's real data to perform these checks. Never uninstall
Notiflow when installing a verified current build.

Implementation files: `QuickMutePayload.kt`, `QuickMuteWidgetProvider.kt`,
`OverviewWidgets.kt`, `WidgetSchedule.kt`, `MediumOverviewWidget.kt`,
`LargeOverviewWidget.kt`, `NotiflowDatabase.kt`, `main_navigation_shell.dart`,
`NativeScheduleStore.kt`, `AndroidNotificationBridge.kt`, Android widget
resources/manifest, `quick_mute_platform.dart`, `schedule_repository.dart`,
`android_notification_platform.dart` and `quick_mute_card.dart`.

Update this document and the [documentation index](../APP_FEATURES.md) when
controls, persistence, lifecycle behavior or verification results change.
