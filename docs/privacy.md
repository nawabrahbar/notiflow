# Privacy and Security Guarantees

## Public policy maintenance

The [public policy](../PRIVACY_POLICY.md) and its matching GitHub Pages files,
`docs/index.html` and `docs/privacy-policy.html`, describe GitHub release
**1.6.10**, tag `v1.6.10-b97`, commit
`aa0d1ba45802493e2022e594ebec83771d6e25f0`. That release was published on
December 23, 2026. The December 25 policy revision updates the contact address
to **notiflow.team@gmail.com** and clarifies behavior present in that release.
It does not document later commits, custom-category management or the new
partial-import compatibility flow as released features. Keep the Markdown and
both HTML copies aligned when updating the public policy.

When publishing the next release policy update, align `PRIVACY_POLICY.md`,
`docs/index.html`, and `docs/privacy-policy.html` to reflect:
- Always-exported backup items: managed apps, rules, saved rules, and global VIP names and aliases.
- Optional backup items (unchecked by default): app categories, settings, Insights, and selected Activity categories.
- File-provider handling: exporting via Android's system file picker hands the encoded `.notiflow` file to the chosen storage or cloud provider under that provider's own policies.
- Grant-time explanation: Notification Access inspects incoming notifications on-device and records titles, messages, and sender details for managed and history-only apps in the local encrypted database (with heuristic masking when Sensitive content protection is enabled).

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
  - Silenced and allowed notification events for managed apps, including paused apps, are stored in the app-private, SQLCipher-encrypted database (`notiflow.db.encrypted`) so users can review alerts in the **Activity** tab and its **Digest** view. Digest, held-notification and Insights database tables use the same encrypted database.
  - Each event keeps the app package and name, title, message text (truncated to 1,000 characters), sub-text, category, timestamp, Android notification and conversation keys (used only to count unique notifications), and the rule that applied. Finished rule windows are stored alongside so the Digest can group what each window silenced.
  - Before storing a newly recorded event, when **Sensitive content** protection is enabled (On by default in **Settings → Privacy & Security**), local heuristics check its extracted title, message and sub-text for likely verification codes, passwords, recovery codes and financial details. When detected, matched OTP, code, password and financial tokens in the title and extracted sender are masked while message and sub-text are stored as **Sensitive content hidden**. A sender matching distinct sub-text is not retained, because it may contain notification content rather than a sender. The masked sender may otherwise remain in the Activity database; masking is heuristic and cannot guarantee detection of every secret. This applies automatically wherever Activity is already recorded, including history-only apps; it does not change delivery or rule evaluation. Turning protection off requires confirming a warning that future OTPs, passwords and payment details will be saved as plain text in Activity and backups, and previously hidden records cannot be restored.
  - Detection is approximate: it can miss sensitive content or hide ordinary content. It checks the extracted fields, not every notification extra. Android and app-provided identifiers and other metadata can themselves contain information; they are retained for existing notification handling. No protection is promised for them.
  - To deduplicate rapid repeats of hidden events without storing their contents, Notiflow keeps up to 256 keyed fingerprints in memory only, with a fresh random key per database instance. Matching also requires the same nonempty Android notification key, event scope, and recent timing, and checks at most 256 recent matching rows. The cache is cleared by Reset All and restore; it expires entries after 30 seconds when accessed and disappears on process restart. Repeats after eviction, expiry or restart, beyond the candidate limit, and notifications without a key, may be recorded again. Different content is not treated as identical merely because it was hidden.
  - Existing records and imported backups are not scanned or rewritten. They can still contain sensitive content, including when exported again. Newly hidden entries remain hidden in future exports. Review and handle backup files accordingly.
  - Records older than **30 days** are deleted automatically. **Clear Log**
    deletes matching selected Activity records across tabs; **Reset All** in
    **Settings → Backup & Data** clears all Activity records.
  - Cloud backup and device-to-device extraction are disabled (`android:allowBackup="false"` and `data_extraction_rules.xml`, which also excludes the original, encrypted and migration database files and their sidecars).

### 2.3 Local database encryption and updates
- SQLCipher encrypts the database with its AES-256 configuration. A random
  database password is stored wrapped with an Android Keystore AES-256-GCM key.
  Hardware backing depends on the device; it is not guaranteed.
- On the first database access after an update, Notiflow automatically exports an
  existing plaintext database to a separate encrypted file, checks its contents
  and integrity, and removes the original only after the encrypted copy is
  verified. If migration fails, Notiflow retains the original and retries on
  later access; interrupted migrations are resumed or stopped without replacing
  an unavailable key. Extra temporary disk space is needed during migration.
- New installations create an encrypted database directly. If an existing key
  is unavailable, the database cannot be decrypted; Activity displays a retry
  error rather than an empty history. Key loss can make existing data
  unrecoverable. Reset All clears database user data while retaining the
  encryption key for subsequent use.
- Preferences, rules and settings stored outside the database are not covered
  by this encryption. Portable `.notiflow` exports remain encoded rather than
  securely encrypted; see [Selective backup and restore](selective-backup.md).
  Deleting the old database does not guarantee physical erasure from storage.
- Migration and verification currently run synchronously on the thread that
  first opens the database; startup latency on large databases and interrupted
  updates on different devices require further real-device verification.

### 2.4 Release-Safe Logging
- Production builds never output suppressed package names, notification keys, or rule reasons to system `logcat`.
- ProGuard / R8 rules strip verbose/debug logging (`Log.v`, `Log.d`, `Log.i`) from release APKs and App Bundles.

### 2.5 Minimal Permissions
The app requests only what is strictly required to execute its core scheduling functionality:
- `android.permission.BIND_NOTIFICATION_LISTENER_SERVICE`: To listen to notifications and call `snoozeNotification` / `cancelNotification`.
- `android.permission.POST_NOTIFICATIONS` (Android 13+): To post the optional Catch-up digest notification. It shows app names and counts only; the lock-screen version shows the total only.
- `android.permission.RECEIVE_BOOT_COMPLETED`: To re-schedule a pending Catch-up digest after a restart.
- `<queries>` launcher intent filter (`CATEGORY_LAUNCHER`): To allow the user to select which installed apps to schedule without requesting `QUERY_ALL_PACKAGES`.
- Zero `INTERNET`, SMS, Contacts, Location, Camera, Microphone, or broad Storage permissions.

### 2.6 External Intents (Google Play Store)
- **Rate Notiflow** (from **Settings → About & Updates → Rate Notiflow** or the optional automatic prompt) opens Notiflow's official Google Play Store listing via an explicit Android `ACTION_VIEW` intent (`market://details?id=<package>` targeted at `com.android.vending`).
- This adds zero `INTERNET` permissions, embeds no third-party rating or review SDK, and collects zero telemetry. Once Google Play opens, that external store session is handled by Google Play under its own permissions and connectivity.
