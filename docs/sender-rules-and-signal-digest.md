# VIP Breakthrough

**Status:** Global VIP rework implemented; live notification and physical-device interaction checks pending.
**Platform:** Android only (iOS cannot intercept other apps' notifications — see [`ios-platform-limitations.md`](ios-platform-limitations.md))  
**Related backlog items:** NF-027 (VIP People Breakthrough), NF-031 (Per-Contact / Group Rules), NF-026 (Signal Digest Only Important), NF-028 (Digest Delivery Notifications)

---

## 1. Status and purpose

Time-based app schedules silence entire apps during focus or sleep windows.
VIP People lets selected people or group chats break through without unmuting
the whole app.

**Scope:**
- **NF-027 (VIP People Breakthrough):** Manage VIP names and aliases centrally for enabled Rules-managed app profiles, so matching notifications break through app-level schedules, Quick Mute, and Strict Mode.
- **NF-031 (Per-Contact / Group Rules):** Removed. Individual contact and group schedules are not supported.
- **NF-026 / NF-028:** Signal Importance classification, feedback and
  importance-only Digest delivery are removed for now. Regular scheduled
  Catch-up Digest remains available.

**Explicit non-goals:**
- No `READ_CONTACTS` Android permission. VIP names and aliases are entered manually.
- No per-app contact, group or VIP rules and no individual sender schedules.
- No notification importance classification or feedback.
- Call ringing remains outside Notiflow's notification-rule scope.

---

## 2. Decisions and rule priority order

### 2.1 Evaluation priority order

`NativeScheduleEvaluator.evaluateNotification(...)` evaluates incoming notifications in strict order:

1. **VIP breakthrough:** Enabled global VIP names and aliases are matched case-insensitively, after trimming, against the entire title, conversation title or subtext, only for enabled Rules-managed app profiles. History-only, unconfigured and paused apps do not receive global VIP decisions. A match is checked **before** temporary overrides, Quick Mute (`global_mute`), Strict Mode and app-level schedules. An allowed VIP is recorded as `reason = "Allowed: VIP breakthrough"`, `ruleName = "VIP"`.
2. **Other overrides and app-level rules:** Existing override and app schedule precedence applies when no global VIP matches.

## 3. Entry points and controls

- **Settings → Notifications & Behavior → VIP People:** Add, edit, enable, disable and delete global person or group names and aliases. Names are not verified identities; a different sender with the same name can match, and some apps may not expose a matching name. Enabled original and Dual app profiles participate separately when configured under Rules. Calls remain outside notification-rule scope.
- The VIP sheet explains the matching limitations in separate sentences.
- Each VIP has a compact, separated row with labeled aliases, an enable switch
  and an actions menu for editing or deleting. Names use the sheet's body
  typography and truncate on one line. The full name remains available by
  long-pressing it, to screen readers and in the editor. Controls move below
  the text when space is tight, and deletion still requires confirmation.
- The VIP list and editor use the category sheet's themed surface and
  centered top handle, with spacing above the title. The handle is decorative:
  swiping it does not dismiss the sheet, including while a save is pending.
  The list's Close and Add VIP actions share a right-aligned footer, with Close
  first; actions wrap when space is insufficient.
- **App Details (`AppDetailsScreen`):** App-level schedules remain available; there are no per-app contact, group or VIP controls.
- **Sender or group name:** Add and edit sheets use the same filled,
  rounded outlined input component as the category editor. The field is not
  focused automatically; tapping it opens the keyboard. Validation remains unchanged.
- **Activity cards and notification details:** A **+ VIP** pill opens the
  existing Add VIP editor with the recorded sender name prefilled, including
  emoji. A matching existing name or alias shows **VIP** and opens that entry
  for editing, even if it is disabled. Editing does not enable a disabled VIP.
  Saving and cancelling return to Activity or its details sheet. The shortcut is
  omitted for empty, app-name-only or protected notification content. VIPs
  remain global and use exact name matching.
- **Strong Alert:** No new VIP control promises sound or vibration escalation;
  that escalation is not implemented.

---

## 4. Data, persistence, and Reset All

### 4.1 Flutter preferences (`ScheduleRepository`)

- `pref_vip_state`: JSON-encoded global VIPs (`id`, `name`, `aliases`, `enabled`). On startup, obsolete `senderRules` are removed from this record and the old `pref_sender_rules` key is discarded. Existing global VIPs are retained; malformed VIP data produces an error rather than being overwritten.
- Legacy `pref_signal_importance` is inactive and retained until Reset All.
- VIPs sync to native Android through `globalVips`; old per-app sender rules
  and Signal Importance payloads do not affect decisions.

### 4.2 Native Android storage (`NotiflowDatabase`, `NativeScheduleStore`, `DigestNotifier`)

- Existing importance columns remain in the database without rewriting
  historical events. `sender_name` remains in use for Activity VIP shortcuts.
  The legacy importance-only Digest preference is inactive; scheduled
  summaries no longer depend on it.

### 4.3 Reset All

Following [`docs/reset-all-protocol.md`](reset-all-protocol.md):
- Reset All clears global VIPs and importance preferences, including obsolete sender-rule preference data, and resets the native payload. See [Reset All protocol](reset-all-protocol.md).
- VIPs saved from Activity use the same central record and are cleared by Reset All.

---

## 5. Verification status

Focused Flutter tests cover global VIP matching, persistence, removed-rule cleanup,
Reset All, selective backup, Activity details and responsive sheets. Focused
native JVM tests cover notification priority. A full test suite
was not run. Live Android listener delivery, Quick Mute / Strict Mode, real
notification sender formats, Digest alarms and TalkBack still require manual
device verification. Android v11 migration instrumentation tests were
compiled previously but have not been executed.
