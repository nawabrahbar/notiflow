# Privacy Policy for Notiflow

**Effective date:** November 7, 2026

**Last updated:** December 25, 2026

**App version:** 1.6.10

**Developer:** Mohammad Enayatullah

## 1. Overview

Notiflow is an Android notification scheduler. It evaluates notifications,
applies your rules and records selected activity on your device. Notiflow does
not require an account or request the Android Internet permission, and it does
not include advertising, analytics, crash-reporting or telemetry services.

Notiflow processes personal information locally; "on-device" does not mean
that notification information is never recorded. The developer does not
receive your notification contents, rules or Insights through Notiflow. If you
choose to export a backup or open another service, that service may handle
information as described below.

## 2. Information used and permissions

### Notification Access

Android's Notification Access lets Notiflow receive notifications in the
background and evaluate them against your settings. For selected apps, it can
silence notifications using timed rules or Permanent Block, record allowed or
silenced activity, and show Digest.
History-only apps can be recorded without a schedule. Quick Mute may also apply
according to your settings, including overnight windows.

Recorded information can include the app name and identifier, notification
title, text, sub-text, category, time, notification or conversation
identifiers, and the rule or action that applied. Notification content can
include information about you or other people.

Notiflow checks newly recorded titles and text locally for likely sensitive
content, such as verification codes and passwords, and hides content when
detected. Detection is not guaranteed: it can miss sensitive information or
hide ordinary content. Existing records, imported backups and some metadata
are not retroactively redacted.

You can revoke Notification Access in Android settings. Revoking it stops
future access while it is disabled; it does not delete existing records.

### Installed apps

Notiflow reads information about available launcher apps, including app names,
identifiers and icons, so you can select and manage them. This is processed on
the device. Selected app information can also be included in a backup you
create.

Where Android exposes Dual or cloned apps, Notiflow uses app and profile
identifiers to distinguish their rules and recorded Activity. Availability
depends on the device. These identifiers are processed locally and may be
included with selected app or Activity data in an exported backup.

### Notiflow notifications and restart

On supported Android versions, notification permission allows Notiflow to
show optional Catch-up Digest and Weekly Insights summaries. Their settings
are available under **Settings → Notifications & Behavior**. Android's restart
permission helps reschedule the summaries after a restart. Summary notifications
show counts and, where applicable, app names rather than notification text.

### File access

When you choose to export or import a `.notiflow` backup, Android's system file
picker lets you select a destination or file. The selected file provider
handles that file under its own terms.

## 3. Storage, encryption and retention

Activity, Digest, held-notification and Insights data are stored in an
encrypted database in the app's private device storage. The database uses
AES-256 encryption with a key protected by Android Keystore. Hardware-backed
protection depends on your device. Rules, settings and other data stored
outside this database are not covered by this database encryption.

Activity records and Insights aggregates older than 30 days are removed when
cleanup runs; removal may not occur at the exact 30-day point while the app is
idle. Rules and settings are kept until changed or reset. If a database key is
lost or unavailable, encrypted data may be inaccessible.

## 4. Backups and external services

You can choose to export a portable `.notiflow` backup. App selections, rules
and saved rules are included. Settings, Insights and selected Activity
categories are optional and initially unchecked. If you include Activity, the
file may contain notification titles, messages and other private information.

**Backup files are encoded, not securely encrypted or password-protected.**
Anyone with access to a backup can potentially recover its contents. Keep
backups private. A cloud-backed destination you select may upload or store
the file under that provider's policies. Importing an older backup can restore
selected content, including content that has not been redacted.

Google Play handles eligible update checks, downloads and installation using
its own services. Opening Google Play, Instagram or Threads takes you to
an external app or website that may use a network connection and process
information under its own policies. Notiflow does not send your notification
contents, rules or Insights to Google Play for update checks.

Tapping a recent Activity or Digest entry can use the original notification's
opening action when available. The destination app handles that action under
its own permissions and policies and may use a network connection.

Backup compatibility depends on the app version. A backup made by a newer
version may not import into an older version. Keep your original backup file
when updating or moving between versions.

## 5. Your controls and deletion

- **Activity → Clear Log** removes notification details for the chosen filter
  and apps. Related Digest entries may be removed; some rule-window metadata
  can remain until cleanup or reset. Insights counts are separate.
- **Settings → Backup & Data → Clear Insights data** removes saved Insights
  counts without clearing Activity. You can also stop collecting new Insights
  under **Settings → Notifications & Behavior**.
- **Settings → Backup & Data → Reset All** clears local app data including
  rules, Activity, Digest and Insights, and restores settings to their
  defaults. Android permissions, certain onboarding markers and technical
  encryption keys are retained. New activity can be recorded after reset.
- Exported backups are separate copies. Clear Log, Clear Insights data and
  Reset All do not delete files you saved elsewhere; manage those files with
  the destination or provider you chose. Deleting data does not guarantee
  physical erasure from device storage.

## 6. Children and privacy

Notiflow processes notification information on the device, including when a
child uses the app. A parent or guardian should consider whether granting
Notification Access is appropriate for the device and its users.

## 7. Changes to this policy

We may update this policy as Notiflow changes. The date at the top indicates
when this version was last updated.

## 8. Contact and social profiles

For privacy questions or requests, email
[notiflow.team@gmail.com](mailto:notiflow.team@gmail.com). Please do not include
notification contents, verification codes or backup files in your first
message.

If you contact us, we receive the information you choose to send. Your email
provider handles the message under its own policies.

Follow Notiflow on [Instagram](https://www.instagram.com/notificationflow)
and [Threads](https://www.threads.net/@notificationflow). These are external
services; avoid posting private information publicly.
