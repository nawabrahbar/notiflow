# App updates

## Status and scope

Implemented for Android installations eligible for Google Play in-app updates.
Notiflow checks for updates without blocking startup or leaving the app. It
does not download releases from GitHub, silently install updates, or impose a
mandatory minimum version. Other platforms do not query Google Play.

## Entry points and behavior

- After startup notification permission handling and What's New have finished,
  the main navigation shell checks Google Play. Foreground resumes also check,
  at most once every six hours per shell session. A failed check can retry on a
  resume after five minutes. There is no background polling job.
- An update notice appears below the main header on phone and tablet, using
  the current light or dark theme. **Update** starts Google's consent UI.
  **Later** hides the notice for that version during this shell session.
  A newer available version or a newly completed download can show a notice
  again. No normal release blocks app use.
- After consent, the update downloads while the app remains usable. Download
  completion, not consent, enables **Restart to update**. Restart happens only
  after this explicit action. Closing the progress notice does not cancel the
  Play-managed download.
- Settings shares the shell's update state. On `< 900 dp` (phone and portrait
  tablet), the Root Hub version footer remains tappable to check manually, but
  its action label appears only while checking, an update is available,
  downloading, downloaded, or installing; idle, unavailable and up-to-date states
  do not add an ordinary action label below the version, and the phone
  **About & Updates** sub-page omits the footer and idle check label. On tablet
  (`>= 600 dp`, under **Settings → About & Updates**), the version card keeps
  its update controls. A manual check bypasses the normal cooldown and reports
  up-to-date or unavailable results; a known update or downloaded update uses
  the corresponding action.
- If an in-app update is not allowed, **Open Google Play** opens the official
  Play Store app. When a check is unavailable, the phone footer remains a retry
  target and Settings offers this separate fallback. Neither path opens an embedded browser.
  If the Play Store is missing, disabled or inaccessible, the app reports the
  failure instead of silently routing elsewhere.
- Normal releases use the flexible flow only when Play allows it. Notiflow
  resumes an already-started immediate flow when Play reports one and permits
  it, provided the main route is visible in the foreground. Cancelling it
  suppresses automatic retries for the session. A normal release that allows
  only immediate updates uses the store fallback instead.

The app does not set a forced-update policy based on Play priority. Introducing
mandatory critical updates requires a separate product decision.

## State, recovery and privacy

`AppUpdateController` coordinates checks, consent, progress and retries.
Concurrent checks are shared and overlapping actions are disabled. Reminder
dismissals and cooldowns live only in memory. Reset All clears this session's
reminder and cooldown without discarding a Play-owned download. There are no
new shared preferences, backup fields, app settings or user-data stores.

Google Play owns download and installation state. A fresh check recovers an
in-progress or downloaded update after process death. Failed refreshes preserve
a known download, failed downloads can retry, and failed completion retains the
restart action. Cancellation is not reported as success or as an error.

`PlayAppUpdateBridge` owns one Play manager and install listener per Flutter
activity, unregistering it when the engine detaches. It uses Play Core directly
to await completion success or failure and monitor recovered downloads. The
existing `in_app_update` dependency supplies Dart status types, not the native
flow implementation.

Notiflow adds no Internet permission, analytics or notification permission for
this feature. Checks use Google Play services and updates require connectivity.
Google Play may communicate with its services using its own permissions and
metadata. This is not a guarantee of zero network traffic.

## Eligibility and limitations

An eligible Play-owned account, matching application identity and signing key,
and a higher version code available to that account are required. Staged
rollouts, account eligibility, Play caching and connectivity affect detection.
Sideloaded or debug builds may be ineligible. An unavailable check must not be
presented as proof that the installed app is current.

The app checks while open or returning to the foreground. It does not guarantee
detection or installation while closed. Play Store automatic updates remain a
separate user-controlled feature.

## Verification

Automated coverage exercises check deduplication and cooldowns, cancellation,
eligibility, download versus consent, recovered downloads, completion failure
and retry, store failure, immediate-flow recovery, disposal and Reset All's
session reminder. Widget coverage exercises automatic startup ordering,
foreground throttling and the flexible journey on phone and tablet in light
and dark themes, plus existing manual Settings and What's New regressions.

Real Play delivery still requires a device test with two Play-distributed
versions. For internal app sharing, install the older build through its sharing
link, upload a higher version with matching identity, open that sharing link
without installing it, and launch the older app. Verify consent cancellation,
backgrounding, process death, offline retry, downloaded readiness, restart,
store fallback and preservation of existing app data. Internal app sharing
does not support update priority.

Also verify TalkBack labels, large text, narrow landscape layouts, and actual
Play-owned screens on supported Android versions. Do not uninstall a user's
app or run destructive instrumentation against their data to test updates.
Automated UI checks do not establish real Play eligibility or delivery.

## References and maintenance

- [Google Play in-app updates](https://developer.android.com/guide/playcore/in-app-updates)
- [Implementation guidance](https://developer.android.com/guide/playcore/in-app-updates/kotlin-java)
- [Testing requirements](https://developer.android.com/guide/playcore/in-app-updates/test)
- [Reset All protocol](reset-all-protocol.md)

Keep the native channel status values and Dart mapping consistent when changing
the Play dependency. Revisit device verification when signing, release tracks
or update policy change.
