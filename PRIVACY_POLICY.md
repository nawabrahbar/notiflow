# Privacy Policy for Notiflow

**Effective Date:** November 7, 2026  
**Last Updated:** December 5, 2026<br>
**Application Name:** Notiflow (`com.notificationhandler.notification_handler`)  
**Developer:** Mohammad Enayatullah (`nawabrahbar`)

---

## 1. Overview & Privacy-First Commitment

**Notiflow** is an offline, local-only Android notification scheduling and focus management utility.

We believe your notifications and device usage are strictly private:
- **Zero Data Collection:** Notiflow does **not** collect, transmit, rent, sell, or share any personal data, notification contents, or installed application lists with the developer or any third party.
- **100% On-Device Processing:** Notification filtering, schedule evaluation, muted-notification activity logging, Insights aggregation, and backup creation/restoration happen on your Android device. If you choose a cloud-backed document provider, that provider may upload the backup under its own terms.
- **No Internet Transmission:** Notiflow operates without any backend servers, cloud databases, analytics SDKs, crash-reporting trackers, or advertising networks.

---

## 2. Permissions We Request & Why

To function as an automatic notification scheduler and blocker on Android, Notiflow requests the following device permissions:

### A. Notification Listener Access (`android.permission.BIND_NOTIFICATION_LISTENER_SERVICE`)
- **Why it is required:** Android requires Notification Listener access so Notiflow can detect when a managed application posts a notification during an active mute schedule or focus override, suppress/cancel that notification during your scheduled block window, and record the muted notification in your on-device **Activity** tab so you can review what you missed later.
- **How your data is handled:**
  - Notification metadata (app package name, title, message text, and timestamp) is evaluated **in memory on your device** against your local schedules.
  - Notification logs are stored locally in a private on-device database inside the app's Android sandbox and are deleted automatically after 30 days (or immediately when you clear the log).
  - Notification data **never leaves your device**.

### B. Installed Launcher Applications Discovery (`<queries>` Intent Filter)
- **Why it is required:** Notiflow declares a standard `<queries>` intent filter for launchable apps (`android.intent.action.MAIN` / `android.intent.category.LAUNCHER`)—without requesting the broad `QUERY_ALL_PACKAGES` permission—so you can view your installed applications (name, package identifier, and icon) and choose which apps to manage or mute on a schedule.
- **How your data is handled:** Your installed app list is read locally on your device to render the app picker UI and is never uploaded or shared anywhere.

### C. Notifications (`android.permission.POST_NOTIFICATIONS`) and Restart (`android.permission.RECEIVE_BOOT_COMPLETED`)
- **Why it is required:** When a schedule ends, Notiflow returns the notifications it held back and posts one "quiet hours ended" summary. Android 13+ asks you to allow this; you can turn it off in **Settings → Catch-up Digest**. The restart permission lets Notiflow re-schedule a pending summary after the phone restarts.
- **How your data is handled:** The summary contains app names and counts only—no sender names or message text—and the lock-screen version shows only the total. Nothing leaves your device.

### D. Storage Access Framework (Export & Import `.notiflow` Backup Files)
- **Why it is required:** When you explicitly export or import a backup, Android's system file picker (`ACTION_CREATE_DOCUMENT` / `ACTION_OPEN_DOCUMENT`) is used to save or load the file in the folder you select. Notiflow cannot access any other files on your device.
- **Backup contents:** Apps and rules are included. Settings, Insights aggregates, and Activity categories are optional and unchecked by default. Activity logs may contain notification titles, message text, and sender information.
- **Backup protection:** New backups are compressed and encoded to avoid plain JSON display, but this is **not encryption**. Anyone with the file and knowledge of the format can decode it. Existing plain-JSON backups remain readable/importable. Keep backup files private; a selected file provider may store or transmit them according to its own policy.

---

## 3. Data Storage, Retention & Deletion

App data (managed app selections, schedule rules, temporary overrides, the muted notification Activity log, and Insights aggregates) is stored locally in your device's private application sandbox. Activity details and Insights aggregates are retained for 30 days.

You have full control over your data at all times:
1. **Clear Muted Activity Log:** Tap the **Trash / Clear** icon in the **Activity** tab to permanently erase all recorded notification history on your device.
2. **Reset All Rules:** Go to **Settings → Reset All Rules** to wipe all schedules, managed apps, and temporary overrides.
3. **Revoke Notification Access:** Go to **Settings → Open Android Settings** (or Android System Settings → Special app access → Notification access) to disable Notiflow at any time.
4. **Uninstall the App:** Uninstalling Notiflow immediately and permanently deletes all locally stored preferences, schedules, and activity logs from your device.

---

## 4. Third-Party Services & Children's Privacy

- **Third-Party Sharing:** Notiflow does not include third-party analytics, advertising or tracking services. Notification contents, rules and Insights are not sent to Google Play for update checks.
- **Google Play Updates:** Eligible Android installs automatically check Google Play after startup and on foreground resume, with a manual check in Settings. Google Play handles update checks, downloads and installation using its own services and permissions, which may involve network access and technical app, device or account information under Google's policies. Notiflow does not add Internet permission for this feature.
- **Children's Privacy:** Notiflow does not knowingly collect any personal information from anyone, including children under the age of 13.

---

## 5. Changes to This Privacy Policy

If we update this Privacy Policy in future versions of Notiflow, we will update the "Last Updated" date at the top of this page and publish the updated policy in the official repository.

---

## 6. Contact Us

If you have any questions or concerns regarding this Privacy Policy or Notiflow's privacy practices, please contact us via GitHub Issues:
- **GitHub Repository:** [https://github.com/nawabrahbar/notiflow](https://github.com/nawabrahbar/notiflow)
- **Issues & Support:** [https://github.com/nawabrahbar/notiflow/issues](https://github.com/nawabrahbar/notiflow/issues)
