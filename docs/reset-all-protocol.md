# Reset All protocol

## Requirement

Settings → Backup & Data → Reset All must erase all locally stored user data and restore app
settings to their defaults. This includes managed and history-only apps,
schedules, saved rules, overrides, Activity, Digest and Insights data. Do not
recreate deleted saved rules on restart.

On wide tablet split view (`>= 900 dp`), the user remains in Settings; on `< 900 dp` pushed sub-pages, a successful reset returns to the Settings root hub (failures stay on the sub-page for retry). Onboarding completion and the What's New
seen-version marker are retained to avoid replaying first-run prompts. Android
permissions and backup files saved outside the app are not erased. New activity
can be collected after a reset.

Sensitive-content protection (`privacy_settings.sensitive_content_protection_enabled`
in `NotiflowDatabase`) defaults to enabled (`1` / `true`). Reset All restores it
to enabled (`1`), deletes protected and unprotected Activity rows in the same
way, clears the in-memory sensitive-repeat cache, and refreshes the active
Settings screen so the toggle immediately shows On. External backup files
remain untouched.

The SQLCipher database uses a wrapped key in `notiflow_database_keys` and an
Android Keystore wrapping key. Reset All clears user rows and resets database
settings but retains this technical key material to reopen the cleared database;
the key contains no user records. Legacy or incomplete migration files are
handled before the database opens; a failure stops Reset All rather than claiming
success. Verify cleared rows stay cleared after reopening the encrypted database.

Digest read flags and event revisions are stored on Activity rows, so Reset All
removes them with those rows; new events start unread.

Quick Mute widgets use the existing native schedule `payload`; they add no
separate user-data store. Reset All must retain an explicitly empty native
payload rather than removing its key: ordinary Flutter synchronization must
not seed a stale pre-reset global override. Refresh every widget and cancel
the widget expiry- and progress-refresh alarms as soon as the empty native payload commits,
even if a later reset step fails. Launcher-owned widget placement remains.
Rendering and alarm updates share the native reset lock so an older progress
refresh cannot overwrite the post-reset widget or re-arm its alarms.
The widget returns to default presets, or setup when Notification Access is
missing. Verify resume/restart and an in-flight pre-reset hydration cannot
restore a cleared mute, alongside existing held-notification release checks.

The former phone-sound feature is removed. Reset All does not change the
device's ringer mode. Startup removes its obsolete rule, override and native
settings fields and cancels its boundary alarm without changing notification
schedules or Quick Mute state.

Reset All also resets native summary notification state via
`DigestNotifier.reset`: it clears all Catch-up Digest and Weekly Insights
notification preferences in `notiflow_digest`
(`digest_notifications_enabled`, `digest_morning_minutes`,
`digest_evening_minutes`, `last_posted_digest_slot_id`,
`only_if_important` / `KEY_ONLY_IF_IMPORTANT` for `onlyIfImportant`,
`weekly_insights_notifications_enabled`, and `last_posted_insights_week_id`) so
defaults (enabled, `7:00 AM` / `7:00 PM`, `onlyIfImportant = false`, Sunday
`9:00 AM` Insights enabled) are restored, cancels both active notification IDs
(`7001` for Catch-up Digest and `7002` for Weekly Insights), and cancels both
scheduled alarms.
The Catch-up Digest card also has one reset control that restores both times
to the same `7:00 AM` and `7:00 PM` defaults. It is disabled when both already
match those defaults.

Per-contact/group rules (`pref_sender_rules`) and offline signal-importance
configuration (`pref_signal_importance`, including custom important/ignored
keywords and senders) are cleared in memory and removed from `SharedPreferences`
by both `ScheduleRepository.resetAllRules()` and `ScheduleRepository.resetAllData()`.
`NativeScheduleStore.resetAllData(...)` also clears synced `senderRules`,
`signalImportance`, and in-memory repeat-burst counters, and wipes the
`notification_events` importance columns (`is_important`, `importance_reason`,
`sender_name`).

App update reminder dismissals and check cooldowns are memory-only and are
cleared for the current Settings session on Reset All. Google Play owns any
update download, which is not user data and is not cancelled by Reset All.

Reset All returns Appearance to System in both Flutter and Android launch
settings. It clears `pref_presentation_animations` and restores Animations
to On immediately and after restart. An in-flight animation preference save
must finish before reset; on a partial failure, refresh the setting from
storage and report the failure. It also clears the in-memory Activity app, date and unread filters
for the current app session; filters are not persisted across restarts.

Manual app-category overrides (`pref_app_categories`) and custom or modified
category definitions (`pref_managed_app_categories`) are cleared in memory and
from preferences by Reset All. Built-in categories are restored to their
defaults and apps return to automatic classification, including after restart.
Portable backups include these definitions and assignments only when App
categories is selected. Imported categories use the same two preference keys;
Reset All clears them just like locally created categories. Verify restoration
followed by reset and restart returns built-in defaults with no assignments.
The confirmation dialog explicitly lists custom app categories and manual
assignments, and explains that built-in categories return to their defaults.

App rating prompt preferences (`pref_rate_*`: `pref_rate_first_active_ms`,
`pref_rate_last_prompt_ms`, `pref_rate_prompt_count`, and
`pref_rate_opted_out`) are cleared by Reset All (not exempted in
`ScheduleRepository.resetAllData()`), so automatic rating prompt eligibility—
including the 7-day active-session tenure and prompt history—must be re-earned
after a reset.

The explicit 24-hour format override (`pref_use_24_hour_format`) is cleared by
Reset All so 24-Hour Time Format reverts to the device's system 24-hour
preference (`PlatformDispatcher.instance.alwaysUse24HourFormat`).

Overnight Quick Mute time preferences (`pref_overnight_start_minutes` and
`pref_overnight_end_minutes`) are cleared by Reset All and restored to their
defaults (`9:00 PM` / `6:00 AM`), and the active Settings screen reloads them
immediately so stale pre-reset times are not shown.

The in-memory exact-open `PendingIntentCache` is cleared by Reset All (as well
as Clear Log and swipe-delete) so cached notification launch intents do not
persist past a reset.

Detected Dual/Cloned app records, legacy dismissals and prompt counts are
cleared natively via `DualAppDetector.reset(context)` during Reset All. Stale
pre-reset scans and prompt claims must not recreate this state afterward.
An Add Apps copy-rules preview opened before reset cannot apply after reset.

Notification work queued before Reset All must not restore cleared Activity,
Digest, clone detection or cached intents afterward. A snoozed notification
waiting for its database write is included in the release step; reset and the
listener's decide-and-hide step share the native reset lock.

## Maintenance

Whenever a feature adds or changes stored user data, settings, caches containing
user data, background jobs, notifications or another persistence location,
include it in Reset All. Check every platform implementation and migrations so
deleted data cannot return after restart. Preserve only the explicitly stated
exceptions above and technical bookkeeping that contains no user data.

Reset operations span multiple stores and may fail partway through. Surface
failures without reporting success, allow retry, and keep the interface in sync
with completed changes. Release held notifications safely rather than leaving
them silently snoozed.

## Verification

For each new storage location, test deletion, settings defaults, restart,
failure and retry. Check that onboarding remains complete, external backups and
permissions are unaffected, and current screens refresh. Test destructive
operations using isolated data, never a user's real data without permission.
