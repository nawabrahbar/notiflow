<p align="center">
  <img src="assets/icon/app_icon_light.png" alt="Notiflow app icon" width="112">
</p>

<h1 align="center">Notiflow</h1>

<p align="center">
  <strong>Make room for focus. Keep what matters.</strong><br>
  Schedule when your apps can notify you, then catch up on what you missed.
</p>

<p align="center">
  <a href="https://github.com/nawabrahbar/notiflow/releases/latest/download/notiflow-latest.apk"><strong>Download for Android</strong></a>
  ·
  <a href="https://github.com/nawabrahbar/notiflow/releases">All releases</a>
  ·
  <a href="PRIVACY_POLICY.md">Privacy</a>
</p>

<p align="center">
  <a href="https://github.com/nawabrahbar/notiflow/actions/workflows/build-apk.yml">
    <img src="https://github.com/nawabrahbar/notiflow/actions/workflows/build-apk.yml/badge.svg" alt="Build and release workflow">
  </a>
  <a href="https://github.com/nawabrahbar/notiflow/releases/latest">
    <img src="https://img.shields.io/github/v/release/nawabrahbar/notiflow?color=7D562D&label=Latest%20release" alt="Latest release">
  </a>
  <a href="https://github.com/nawabrahbar/notiflow/releases/latest/download/notiflow-latest.apk">
    <img src="https://img.shields.io/badge/Android-Download%20APK-7D562D?logo=android&logoColor=white" alt="Download Android APK">
  </a>
</p>

---

## A calmer way to manage notifications

Notiflow is an Android app for setting quiet hours around your life. Choose
which apps can notify you and when. Notifications silenced by a schedule are
handled on your device, so you can review them later.

### Find your focus

Create per-app schedules for work, sleep, or time away from your phone.
Schedules support overnight hours and recurring days, so your rules can fit
your routine.

### Take a break when you need one

Use **Quick Mute** to pause notifications across apps temporarily, or mute one
app from its details. Temporary mutes end automatically.

### Catch up on your terms

Review recorded activity and silenced notifications in one place. Optional
daily Catch-up summaries and a Sunday Insights recap help you stay informed
without constant interruptions.

### Keep control of your data

Your notification activity, schedules, and Insights stay on your device.
Choose which categories to include when exporting a `.notiflow` backup.

---

## Get started

1. **[Download the latest APK](https://github.com/nawabrahbar/notiflow/releases/latest/download/notiflow-latest.apk)** or choose a version from [All releases](https://github.com/nawabrahbar/notiflow/releases).
2. Install Notiflow and follow the in-app setup to grant Android
   **Notification Access**. Notiflow needs this access to apply your schedules.
3. Add apps, choose quiet hours, and review your Activity when you’re ready.

Android may ask you to allow installation from the app you used to download
the APK. Optional notification summaries also need Android's notification
permission.

## Privacy, plainly

- Notiflow does not include Android's `INTERNET` permission or send your
  notification content to a Notiflow server.
- Notification Access lets Notiflow read notifications so it can apply your
  rules. Activity details and Insights are stored locally on your device.
- Backups are optional. If you include Activity, the backup can contain
  notification content; backup files are encoded and compressed, not
  encrypted.
- Eligible Google Play installations may use Google Play services to check for
  updates. This is separate from Notiflow's own app permissions.

Read the full [Privacy Policy](PRIVACY_POLICY.md).

## Explore

| Topic | Guide |
| --- | --- |
| Feature overview | [App features](APP_FEATURES.md) |
| Daily and weekly summaries | [Catch-up Digest](docs/catch-up-digest.md) · [Weekly Insights](docs/weekly-focus-insights.md) |
| Updates | [App updates](docs/app-updates.md) |
| Privacy | [Privacy Policy](PRIVACY_POLICY.md) |

## For contributors

Notiflow is built with Flutter and native Kotlin for Android.

**You’ll need:** Flutter SDK, JDK 17, and the Android SDK.

```bash
flutter pub get
flutter test --reporter expanded
flutter build apk --release --android-skip-build-dependency-validation
```

Questions or a bug to report? [Open an issue](https://github.com/nawabrahbar/notiflow/issues).
