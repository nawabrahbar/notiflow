# Privacy and Security Guarantees

## 1. Guiding Principles
Notification Handler is built on an unconditional **Privacy-First, Offline-First** principle. Notifications contain the most sensitive aspects of users' digital lives: personal messages, banking alerts, OTP codes, and health updates. 

This document defines the strict security and privacy guarantees enforced in the architecture.

---

## 2. Hard Architectural Guarantees

### 2.1 Zero Network Transmission
- The application contains **NO** network client libraries (no remote analytics, no crash reporting beacons, no telemetry SDKs, no cloud databases).
- No notification metadata, bundle identifiers, schedule rules, or timestamps are ever transmitted off the device.
- The app requires **NO user account** and **NO authentication**.

### 2.2 Strict On-Device Triage & Activity Logging
When the Android `NotificationListenerService` intercepts an incoming notification:
- **Evaluated Locally in Memory**:
  - `sbn.packageName` (String): Checked against the user's managed app list and active overrides.
  - `sbn.key` (String): Used to invoke `cancelNotification(key)` when a block rule or mute override applies.
  - System timestamp & category: Compared against the user's local schedule. Recognized call notifications are excluded from processing.
- **Strictly Private On-Device Activity Log**:
  - Silenced and allowed notification events for managed apps, including paused apps, are stored strictly in a private on-device SQLite database (`notiflow.db` in the app sandbox) so users can review alerts in the **Activity** tab and its **Digest** view.
  - Each event keeps the app package and name, title, message text (truncated to 1,000 characters), sub-text, category, timestamp, Android notification and conversation keys (used only to count unique notifications), and the rule that applied. Finished rule windows are stored alongside so the Digest can group what each window silenced.
  - Before storing a newly recorded event, local heuristics check its extracted title, message and sub-text for likely verification codes, passwords, recovery codes and financial details. When detected, all three are stored as **Sensitive content hidden**. This applies automatically wherever Activity is already recorded, including history-only apps; it does not change delivery or rule evaluation.
  - Detection is approximate: it can miss sensitive content or hide ordinary content. It checks the extracted fields, not every notification extra. Android and app-provided identifiers and other metadata can themselves contain information; they are retained for existing notification handling. No protection is promised for them.
  - To deduplicate rapid repeats of hidden events without storing their contents, Notiflow keeps up to 256 keyed fingerprints in memory only, with a fresh random key per database instance. Matching also requires the same nonempty Android notification key, event scope, and recent timing, and checks at most 256 recent matching rows. The cache is cleared by Reset All and restore; it expires entries after 30 seconds when accessed and disappears on process restart. Repeats after eviction, expiry or restart, beyond the candidate limit, and notifications without a key, may be recorded again. Different content is not treated as identical merely because it was hidden.
  - Existing records and imported backups are not scanned or rewritten. They can still contain sensitive content, including when exported again. Newly hidden entries remain hidden in future exports. Review and handle backup files accordingly.
  - Records older than **30 days** are deleted automatically. **Clear Log** in Activity and **Reset All** in **Settings → Backup & Data** delete everything immediately.
  - Cloud backup and device-to-device extraction are explicitly disabled (`android:allowBackup="false"` and `data_extraction_rules.xml`, which also excludes `notiflow.db`).

### 2.3 Release-Safe Logging
- Production builds never output suppressed package names, notification keys, or rule reasons to system `logcat`.
- ProGuard / R8 rules strip verbose/debug logging (`Log.v`, `Log.d`, `Log.i`) from release APKs and App Bundles.

### 2.4 Minimal Permissions
The app requests only what is strictly required to execute its core scheduling functionality:
- `android.permission.BIND_NOTIFICATION_LISTENER_SERVICE`: To listen to notifications and call `snoozeNotification` / `cancelNotification`.
- `android.permission.POST_NOTIFICATIONS` (Android 13+): To post the optional Catch-up digest notification. It shows app names and counts only; the lock-screen version shows the total only.
- `android.permission.RECEIVE_BOOT_COMPLETED`: To re-schedule a pending Catch-up digest after a restart.
- `<queries>` launcher intent filter (`CATEGORY_LAUNCHER`): To allow the user to select which installed apps to schedule without requesting `QUERY_ALL_PACKAGES`.
- Zero `INTERNET`, SMS, Contacts, Location, Camera, Microphone, or broad Storage permissions.

### 2.5 External Intents (Google Play Store)
- **Rate Notiflow** (from **Settings → About & Updates → Rate Notiflow** or the optional automatic prompt) opens Notiflow's official Google Play Store listing via an explicit Android `ACTION_VIEW` intent (`market://details?id=<package>` targeted at `com.android.vending`).
- This adds zero `INTERNET` permissions, embeds no third-party rating or review SDK, and collects zero telemetry. Once Google Play opens, that external store session is handled by Google Play under its own permissions and connectivity.
