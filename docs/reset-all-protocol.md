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

App update reminder dismissals and check cooldowns are memory-only and are
cleared for the current Settings session on Reset All. Google Play owns any
update download, which is not user data and is not cancelled by Reset All.

App rating prompt preferences (`pref_rate_*`: `pref_rate_first_active_ms`,
`pref_rate_last_prompt_ms`, `pref_rate_prompt_count`, and
`pref_rate_opted_out`) are cleared by Reset All (not exempted in
`ScheduleRepository.resetAllData()`), so automatic rating prompt eligibility—
including the 7-day active-session tenure and prompt history—must be re-earned
after a reset.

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
