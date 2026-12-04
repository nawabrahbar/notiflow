# Reset All protocol

## Requirement

Settings > Reset All must erase all locally stored user data and restore app
settings to their defaults. This includes managed and history-only apps,
schedules, saved rules, overrides, Activity, Digest and Insights data. Do not
recreate deleted saved rules on restart.

The user remains in Settings, and onboarding completion and the What's New
seen-version marker are retained to avoid replaying first-run prompts. Android
permissions and backup files saved outside the app are not erased. New activity
can be collected after a reset.

App update reminder dismissals and check cooldowns are memory-only and are
cleared for the current Settings session on Reset All. Google Play owns any
update download, which is not user data and is not cancelled by Reset All.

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
