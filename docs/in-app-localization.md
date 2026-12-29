# In-App Language Selection and Localization (NF-035)

**Status:** Proposed specification (`NF-035` in [backlog.md](backlog.md), **Status: To do**). No Flutter localization code, `.arb` catalogs, native Android `values-<lang>/` resources, Settings controls, or localization tests have been implemented or executed yet. All repository references below reflect commit `995d678` on `feat/in-app-localization`.

**Documentation protocol:** [documentation-protocol.md](documentation-protocol.md).

---

## 1. Status and purpose

- **Problem:** Notiflow currently renders all Flutter screens, sheets, dialogs, date/time labels, native Android home-screen widgets, and Catch-up Digest / Weekly Insights system notifications exclusively in hardcoded English (`~1,644` Dart string literals across `50` files and `52` Android widget XML `<string>` entries plus hardcoded Kotlin notification templates). Google Play Console Installed Audience data shows strong growth across non-English-primary regions (led by India, Italy, Germany, Vietnam, Spanish-speaking markets, Poland, and South Korea), and users have no way to view Notiflow's interface in their preferred language or override the device language inside the app.
- **Intended audience:** Maintainers (specifically an English-only developer), contributors, and reviewers implementing, verifying, or updating Flutter and native Android strings, Settings preferences, home-screen widgets, summary notifications, and Reset All behavior.
- **Goal:** Let users select an app language inside **Settings → Appearance** (defaulting to **System default**) so Notiflow's own Flutter UI and native Android surfaces render 100% offline in the chosen language, while enforcing strict 1-to-1 literal and semantic fidelity to the English source text and keeping all third-party captured notification content and user-authored names untouched in their original language.
- **In-scope surfaces (proposed architecture implementing confirmed scope):**
  - **Flutter app UI:** All screens, bottom navigation, headers, sheets, dialogs, toasts, onboarding, permission prompts, empty states, error banners, localized `intl` dates/times/plurals honoring `use24HourFormat`, localized display mapping for canonical internal status sentinels, default untouched built-in App Categories and Rule Presets, and the `WhatsNewSheet` UI chrome plus current/new release notes.
  - **Native Android surfaces:** All three home-screen widgets on `995d678` (`3×1 Notiflow Quick Mute`, `4×2 Notiflow Quick Overview`, and `4×4 Notiflow Live Dashboard`), widget setup/error `Toast` messages, and Catch-up Digest (`7001`) plus Weekly Insights (`7002`) notification channels and notification bodies, synchronized across Flutter and Android (`LocaleManager` on API 33+ and `createConfigurationContext` on API 24–32 and background receivers).
  - **Automated maintainer guardrails:** Deterministic unit tests verifying key parity, placeholder parity, brand preservation, zero user-facing semicolons, and 1-to-1 anti-bloat translation fidelity so an English-only maintainer can validate future string updates without knowing target languages.
- **Explicit non-goals:**
  - **Never translating third-party captured notifications or user-authored names:** Captured notification titles, bodies, sender names, group titles, conversation messages, installed app display names, and user-typed names (saved rules, global VIP names and aliases, custom app categories, and user-renamed built-in categories) are never translated, transliterated, or altered.
  - **Zero network / zero runtime ML translation:** No `INTERNET` permission, cloud translation APIs, or downloadable on-device ML translation models. Every Notiflow translation catalog is bundled statically at build time per [privacy.md](privacy.md).
  - **No RTL scripts in Wave 1:** Right-to-left languages (such as Arabic, Urdu, and Hebrew) are excluded from Wave 1 and deferred to a dedicated future RTL layout phase.
  - **No brand translation:** The product name `"Notiflow"` remains `"Notiflow"` across all locales.
  - **No mandatory retroactive translation of historical release notes:** Older archived version bullets inside `WhatsNewSheet` do not need retroactive translation unless explicitly desired later.
- **Current codebase state versus proposed behavior:**

| Area | Current behavior (`995d678`) | Proposed behavior (`NF-035`) |
| --- | --- | --- |
| Flutter localization config | `intl: ^0.20.2` is declared in `pubspec.yaml` with `0` imports. `flutter_localizations`, `l10n.yaml`, and `lib/l10n/` do not exist. `MaterialApp` in `lib/main.dart` sets no `locale`, `supportedLocales`, or `localizationsDelegates`. | Official `flutter_localizations` + `gen-l10n` generates typed `AppLocalizations` from `lib/l10n/app_<locale>.arb`, driven by `appLocaleNotifier` (`null` = **System default**). |
| Settings → Appearance | Contains **Theme** (`System`, `Light`, `Dark`) and **Animations** switch (`lib/presentation/screens/settings_screen.dart:1959-2090`), with category subtitle `'Theme and animations'`. | Updates subtitle to cover theme, language, and animations, and adds a **Language** card between **Theme** and **Animations** that opens a themed bottom sheet. |
| Native Android widgets & notifications | `res/values/` contains English-only `quick_mute_widget_strings.xml` (`18` strings), `medium_overview_strings.xml` (`10` strings), and `large_overview_strings.xml` (`24` strings). `DigestNotifier.kt` and `DigestPlanner.kt` construct channel names and notification text in hardcoded English Kotlin strings. | Adds `res/values/strings.xml` for Digest/Insights strings and `<plurals>`, adds `res/values-<lang>/` string catalogs for all Wave-1 languages, and syncs locale natively via `setAppLocale` (`AppLocalePrefs` + `LocaleManager` on API 33+ and `localizedContext` on API 24–32). |
| Persisted internal sentinels | SQLite and native JSON stores write English sentinels (`"Sensitive content hidden"`, `"Allowed: VIP breakthrough"`, `"App name unavailable"`, and schedule decision reasons) matched verbatim by Dart logic. | Internal DB and payload sentinels stay canonical in English/codes so grouping and badge logic never break, and map to localized user-facing copy at display time. |
| Reset All & Portable Backups | No locale preference exists. Theme and Animations reset on **Reset All** and are excluded from `.notiflow` portable backups. | **Reset All** clears Flutter and native locale state back to **System default** (serializing in-flight updates). Portable `.notiflow` backups exclude language as a device-local UI preference. |

---

## 2. Decisions

### 2.1 Confirmed user decisions

1. **Strict 1-to-1 English literal and semantic fidelity (English-only maintainer rule):**
   - The developer maintains Notiflow exclusively in English.
   - Every translated string — both in Wave 1 and whenever future features or copy edits are added — must be the exact translation of the English source text, with zero added words, zero added context, and zero editorial paraphrasing. For example, if the English string is `"This is a feature"`, every translation must translate `"This is a feature"` strictly and literally, never `"This is a feature in this app"`.
   - Translations must preserve exact placeholder parity, inline formatting tags where used, brand spelling (`"Notiflow"`), and Notiflow's zero-semicolon copy rule (`AGENTS.md`).
   - Automated unit tests must enforce ARB/XML key parity, placeholder parity, semicolon bans, brand invariants, and anti-bloat length/structure guardrails so regressions fail fast in automated checks.
2. **Third-party captured notifications and user-authored text stay untouched:**
   - Incoming notification payloads captured from other apps (titles, bodies, sender names, group titles, conversation messages, and subtext), installed app display names from Android `PackageManager`, and user-entered custom text (saved rule names, global VIP names and aliases, custom app categories, and user-edited category names) must **never** be translated.
   - They are stored and displayed verbatim in whatever language they arrived or were typed in. Only Notiflow's own interface and system strings are translated.
3. **Canonical internal DB sentinels with localized display rendering:**
   - Internal SQLite and native bridge markers generated by Notiflow — specifically `"Sensitive content hidden"` (`SensitiveContent.kt:5`), `"Allowed: VIP breakthrough"` (`NativeScheduleStore.kt`), `"App name unavailable"` (`DualAppDetector.kt:25`, `WidgetSchedule.kt:36`), and native schedule evaluation reasons — remain canonical internally in storage and cross-layer payloads.
   - Keeping canonical storage values guarantees that exact code comparisons (such as VIP breakthrough badge detection, sensitive-notification non-grouping in Activity, and missing-app-name fallback detection) never break, while mapping those sentinels to localized strings at render time ensures users see Notiflow's labels in their selected language and historical Activity rows re-render immediately when switching languages.
4. **Settings placement and bottom-sheet language picker UX:**
   - The language control lives in **Settings → Appearance** (`settings-category-appearance`), updating the Appearance category subtitle to cover theme, language, and animations.
   - Tapping the Language row opens a themed modal bottom sheet following [bottom-sheet-protocol.md](bottom-sheet-protocol.md).
   - **System default** appears at the top of the list.
   - Every language option displays both its native autonym and its English name (for example, `हिन्दी (Hindi)`, `Deutsch (German)`, `Italiano (Italian)`) so an English-only user or developer who accidentally switches into an unfamiliar script can always recognize and select their intended language.
   - When `6` or more languages are listed, the sheet includes Notiflow's reusable `FrostedSearchBar` (`lib/presentation/widgets/frosted_search_bar.dart`) filtering across native names, English names, and locale codes.
5. **Wave 1 excludes RTL scripts:**
   - Right-to-left languages (Arabic, Urdu, Hebrew) are excluded from Wave 1 and deferred to a future RTL phase.
   - Rationale: Auditing `lib/presentation/` identified `112` directional `Left`/`Right` padding, alignment, and positioning call sites plus `24` non-directional navigation arrows, horizontal swipe/toast motions, and absent `android:supportsRtl` in `AndroidManifest.xml`. Deferring RTL keeps Wave 1 focused on high-confidence LTR localization without layout regressions.
6. **Confirmed special-area behaviors:**
   - **Native Android surfaces included:** All three home-screen widgets (`3×1 Notiflow Quick Mute`, `4×2 Notiflow Quick Overview`, and `4×4 Notiflow Live Dashboard` across `quick_mute_widget_strings.xml`, `medium_overview_strings.xml`, and `large_overview_strings.xml`) plus Catch-up Digest and Weekly Insights notification channels and summary notifications (`DigestNotifier.kt`, `DigestPlanner.kt`) are localized and kept in sync with the in-app selection via `setAppLocale` (`LocaleManager` on Android 13+ / API 33+ with `generateLocaleConfig = true`, paired with a `createConfigurationContext` helper for API 24–32 and background receivers).
   - **`WhatsNewSheet` scope:** Localize the sheet UI chrome (header, section headings, action buttons, and unavailable-notes fallback) plus current and newly authored release notes. Historical release notes for older versions do not need to be retroactively translated unless desired.
   - **Built-in App Categories and Rule Presets:** Localize default untouched built-in category labels (`lib/domain/engine/app_category.dart`) and built-in rule presets/default templates (`lib/domain/models/rule_preset.dart`, `lib/domain/models/rule_template.dart`), while preserving any user-created or user-renamed category, saved rule, or VIP entry verbatim.
   - **Brand name:** `"Notiflow"` stays `"Notiflow"` in every language.
   - **Reset All and Portable Backups:** **Settings → Backup & Data → Reset All** ([reset-all-protocol.md](reset-all-protocol.md)) resets the language preference to **System default** across both Flutter and native Android (serializing any in-flight locale save). Portable `.notiflow` backups ([selective-backup.md](selective-backup.md)) exclude the language setting because it is a device-local presentation preference like Theme and Animations.

### 2.2 Audience-driven Wave-1 language recommendation (pending final user sign-off)

Google Play Console Installed Audience change-analysis data recorded `+21` net tracked country install units across `13` markets:

| Country / Market | Play Console change | Primary UI language(s) | Script & direction | Wave-1 disposition |
| --- | --- | --- | --- | --- |
| India | `+4` | Hindi (`hi`), English (`en`) | Devanagari / Latin (LTR) | **Recommended Core Wave 1** (`hi` + `en`) |
| United States | `+3` | English (`en`) | Latin (LTR) | **Recommended Core Wave 1** (`en`, source default) |
| Italy | `+2` | Italian (`it`) | Latin (LTR) | **Recommended Core Wave 1** (`it`) |
| Germany | `+2` | German (`de`) | Latin (LTR) | **Recommended Core Wave 1** (`de`) |
| Vietnam | `+2` | Vietnamese (`vi`) | Latin with stacked diacritics (LTR) | **Recommended Core Wave 1** (`vi`) |
| Peru (`+1`) + Spain (`+1` in Others) | `+2` combined | Spanish (`es`) | Latin (LTR) | **Recommended Core Wave 1** (`es`) |
| Poland | `+1` | Polish (`pl`) | Latin Extended-A (LTR) | **Optional Extended Wave 1** (`pl`) |
| South Korea | `+1` | Korean (`ko`) | Hangul (LTR) | **Optional Extended Wave 1** (`ko`) |
| Sri Lanka | `+1` | Sinhala (`si`), Tamil (`ta`), English (`en`) | Sinhala / Tamil / Latin (LTR) | Covered initially by `en` fallback (candidate for future wave) |
| Nepal | `+1` | Nepali (`ne`), Hindi (`hi`), English (`en`) | Devanagari / Latin (LTR) | Covered initially by `en` (with Devanagari font support shared by `hi`, `ne` candidate for future wave) |
| Bahrain (`+1` in Others) & Egypt (`+1` in Others) | `+2` combined | Arabic (`ar`) | Arabic (RTL) | **Excluded from Wave 1** (confirmed RTL deferral) |

- **Recommended Core Wave 1 (`6` LTR languages, covering `~81%` of tracked audience growth where LTR applies):**
  1. **English (`en`)** — `English` (base source template and universal fallback)
  2. **Hindi (`hi`)** — `हिन्दी (Hindi)`
  3. **Italian (`it`)** — `Italiano (Italian)`
  4. **German (`de`)** — `Deutsch (German)`
  5. **Vietnamese (`vi`)** — `Tiếng Việt (Vietnamese)`
  6. **Spanish (`es`)** — `Español (Spanish)` (neutral international Spanish serving both Latin America and Spain)
- **Optional Extended Wave 1 (`+2` LTR languages → `8` total LTR languages):**
  7. **Polish (`pl`)** — `Polski (Polish)`
  8. **Korean (`ko`)** — `한국어 (Korean)`
  - Adding `pl` and `ko` covers every `+1` LTR market in the Play Console breakdown whose primary device language is non-English.
- **Pending decision & decision owner:** **User sign-off** is required before implementation begins to confirm whether Wave 1 ships with the **6 Core LTR languages** (`en`, `hi`, `it`, `de`, `vi`, `es`) or the **8 Extended LTR languages** (`+ pl`, `ko`).

### 2.3 Proposed technical architecture and alternatives rejected

- **Proposed technical architecture:**
  - Use Flutter's official `flutter_localizations` SDK package and `flutter gen-l10n` (`l10n.yaml` + `lib/l10n/app_<locale>.arb`) generating a strongly typed `AppLocalizations` Dart API with compile-time method signatures for placeholders and ICU CLDR `plural`/`select` rules, paired with `package:intl` (`DateFormat`, `NumberFormat`) for locale-aware dates, weekdays, and counts.
  - Pair Flutter's `.arb` catalogs with native Android resource directories (`android/app/src/main/res/values-<lang>/`) and `androidResources { generateLocaleConfig = true }` in `android/app/build.gradle.kts`, synchronized over `MethodChannel('com.notificationhandler/bridge')` (`setAppLocale`) into `AppLocalePrefs` (`LocaleManager` on API 33+ and `Context.createConfigurationContext` on API 24–32).
  - Resolve dynamic native schedule evaluation reasons (`NativeScheduleStore.kt`) cleanly across languages by either emitting structured reason codes/parameters alongside the canonical fallback `reason` string or matching canonical templates deterministically at Flutter display time (proposed technical detail to finalize during Phase 2 implementation without altering existing SQLite schema invariants).
- **Alternatives considered and rejected:**
  - **On-device ML Kit or cloud translation APIs:** Rejected. Cloud APIs require `INTERNET` permission, violating Notiflow's offline-only architecture ([privacy.md](privacy.md)). Downloadable ML models add `30–50 MB` per language, fail offline before download, produce non-deterministic phrasing that violates the strict 1-to-1 English fidelity rule, and risk translating private notification text.
  - **Custom untyped JSON or Dart `Map<String, String>` lookup tables:** Rejected. Lacks compile-time key and placeholder verification, forces fragile manual plural branching (especially broken for Polish, Hindi, and German plural categories), and does not integrate with Flutter's `MaterialLocalizations` / `WidgetsLocalizations` delegates (which localize standard Material time pickers, tooltips, and license pages automatically).
  - **Inline radio list directly inside the Appearance card:** Rejected. While `3` inline `RadioListTile` rows work cleanly for **Theme** (`System`, `Light`, `Dark`), rendering `7` to `9` inline language rows inside **Settings → Appearance** pushes **Animations** off-screen and cannot host a search field cleanly. A modal bottom sheet scales cleanly and matches [bottom-sheet-protocol.md](bottom-sheet-protocol.md).
  - **Writing translated sentinel strings directly into SQLite:** Rejected. Writing `"Vertraulicher Inhalt ausgeblendet"` instead of `"Sensitive content hidden"` into `NotiflowDatabase` breaks `activity_grouping.dart:58` and `activity_screen.dart:1439,1445`, breaks `"Allowed: VIP breakthrough"` badge detection at `activity_screen.dart:864`, and leaves historical Activity rows frozen in old languages when the user changes locales.

---

## 3. Entry points and layout

All specific UI labels and layout dimensions in this section are **proposed designs** conforming to [settings-layout.md](settings-layout.md), [bottom-sheet-protocol.md](bottom-sheet-protocol.md), [ui-design-protocol.md](ui-design-protocol.md), and [ui-component-inventory.md](ui-component-inventory.md) to implement Confirmed Decision #4.

### 3.1 Settings → Appearance placement

- **Category row (`settings-category-appearance`):**
  - Located in the grouped Settings category card on the `< 900 dp` Root Hub and in the `340 dp` left master pane on `>= 900 dp` Wide-Tablet Split View (`lib/presentation/screens/settings_screen.dart`).
  - **Title:** **Appearance** (localized in active app language).
  - **Proposed subtitle:** `Theme, language, and animations` (replacing `Theme and animations`).
- **Appearance detail page (`_buildAppearanceSection`):**
  - Rendered inside pushed `_SettingsCategoryPage` below `900 dp` (`20 dp` horizontal padding on phones `< 600 dp`, `32 dp` on portrait tablets `600–899 dp`) or inside the right detail pane (`ValueKey('settings-detail-appearance')`) at `>= 900 dp`.
  - Section order from top to bottom:
    1. **Theme** section label and card (`System`, `Light`, `Dark` radio tiles — unchanged).
    2. **Language** section label and card (proposed new section):
       - Wrapped in `_cardDecoration(p)` (`16 dp` padding on phone, `20 dp` on tablet `>= 600 dp`, `16 dp` corner radius, `1 dp` outline border).
       - Contains one tappable `ListTile` (`ValueKey('appearance-language-row')`, minimum height `48 dp`, `horizontalTitleGap: 14`, `minLeadingWidth: 40`):
         - **Leading:** `_iconBox` (`40×40`, `Icons.language_rounded`).
         - **Title:** `App language` (`_titleStyle(p)`).
         - **Subtitle:** Active selection summary (`_bodyStyle(p)`), showing `System default` when `appLocaleNotifier.value == null`, or the dual native + English label such as `हिन्दी (Hindi)` or `Deutsch (German)` when an explicit language is selected (for English, `English`).
         - **Trailing:** `Icons.chevron_right_rounded` (or compact `18×18` progress indicator if `_isSavingLocale` is active).
       - When `_localeError != null`, displays the same inline error text + `Retry` `TextButton` (`ValueKey('appearance-language-retry')`) pattern used by Theme and Animations (`settings_screen.dart:1923,1950`).
    3. **Animations** section label and card (`StitchSwitch` — unchanged).

### 3.2 Language selection bottom sheet

- **Presentation & constraints ([bottom-sheet-protocol.md](bottom-sheet-protocol.md)):**
  - Opened via `showModalBottomSheet` anchored to the active sub-page or split-view `BuildContext` (`settings-layout.md` active-context invariant).
  - Constrained with `bottomSheetConstraints(context, maxWidth: 560)` so total sheet height (including top drag handle and safe-area insets) **never exceeds `85%` of screen height** on phones or landscape tablets, and maximum width never exceeds `560 dp` on tablets.
  - Surface uses `AppTheme.lightSurfaceContainerLow` in Light Mode (Botanical Sanctuary) and `AppTheme.darkSurfaceContainerLow` in Dark Mode (Botanical Nocturne).
  - Includes the centered top drag handle with clear vertical spacing above the header row so the heading never touches the sheet's top edge.
- **Header & search:**
  - **Title row:** `40×40` themed secondary-container icon tile (`12 dp` radius) holding a `22 dp` `Icons.language_rounded` icon, `12 dp` gap, and `headlineSmall` (`Newsreader`, `22`, weight `600`) title: `App language`.
  - **Supporting subtitle (`bodyMedium`):** `Choose the language used for Notiflow menus, widgets, and summaries. Captured notifications keep their original text.`
  - **Search bar (shown when `>= 6` languages exist, which applies to both 6-language Core and 8-language Extended Wave 1):** Reuses `FrostedSearchBar` (`lib/presentation/widgets/frosted_search_bar.dart`, `ValueKey('language-sheet-search')`, proposed hint `Search languages`), respecting keyboard `viewInsets` so the active list and footer remain reachable above the soft keyboard.
- **Grouped selection panel:**
  - Rounded outlined container (`AppTheme.lightSurfaceContainer` / `AppTheme.darkSurfaceContainer`, `14 dp` corner radius, `14 dp` padding, themed `outlineVariant` border at `35%` light / `30%` dark opacity).
  - Scrollable `Flexible` list inside the `<= 85%` height budget so enlarged text (`1.4x–2.0x`) scrolls cleanly without clipping or shrinking fonts:
    - **Top row (`ValueKey('language-option-system')`):**
      - Primary label: `System default` (`bodyMedium`, weight `600`).
      - Secondary label: `Follow device language` (`bodySmall`, `onSurfaceVariant`).
      - Trailing radio/selection indicator with explicit `Semantics(selected: ...)` state (not color alone).
    - **Divider (`1 dp` themed outline-variant divider)** separating **System default** from explicit languages (hidden when search filters out **System default**).
    - **Explicit language rows (`ValueKey('language-option-<code>')`):**
      - Primary label: Native autonym (`English`, `हिन्दी`, `Italiano`, `Deutsch`, `Tiếng Việt`, `Español`, plus optional `Polski`, `한국어`).
      - Secondary/paired English recovery label: Displayed alongside or directly below (`हिन्दी (Hindi)`, `Italiano (Italian)`, `Deutsch (German)`, `Tiếng Việt (Vietnamese)`, `Español (Spanish)`, `Polski (Polish)`, `한국어 (Korean)` — for English, single label `English` without redundant `English (English)`).
      - Minimum `48 dp` touch target height, full-row tap area, and trailing radio indicator.
  - **Empty search state:** When a search query matches zero rows, the panel renders a plain centered `bodyMedium` message (`No matching languages found`) rather than an empty box.
- **Footer actions ([bottom-sheet-protocol.md](bottom-sheet-protocol.md)):**
  - Right-aligned `Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8)` so buttons wrap cleanly at `2.0x` text scale on `360 dp` phones while keeping each wrapped row right-aligned.
  - **Cancel** (`ValueKey('language-sheet-cancel')`): Outlined secondary button with `14 dp` corner radius.
  - **Apply** (`ValueKey('language-sheet-apply')`): Filled non-destructive primary button with matching `14 dp` corner radius, using `AppTheme.lightPrimary` brown background (`#7D562D`) and white foreground text (`#FFFFFF`) in **both** Light and Dark themes per [bottom-sheet-protocol.md](bottom-sheet-protocol.md).

---

## 4. Controls and flow

All labels and feedback strings below are **proposed wording** containing zero semicolons.

1. **Default state on fresh install or after Reset All:**
   - `appLocaleNotifier.value` is `null` (**System default**).
   - Flutter resolves the device's primary locale against `AppLocalizations.supportedLocales`: if the device language matches a supported Wave-1 language (for example, `de-DE` → `de` or `es-PE` → `es`), Notiflow renders in that language. Otherwise, Notiflow falls back deterministically to English (`en`).
2. **Opening and interacting with the sheet:**
   - Tapping `appearance-language-row` while neither `_isSavingLocale` nor `_isResetting` is active opens the Language bottom sheet with its draft selection pre-populated to the current saved setting (`null` for **System default** or the active `Locale`).
   - Typing in `FrostedSearchBar` filters options live without altering the draft selection. Clearing the search restores the full list with the draft selection intact.
   - Tapping any option updates the sheet's local draft selection immediately (updating radio semantics). It does **not** mutate `SharedPreferences` or rebuild the underlying app until **Apply** is tapped, preventing accidental single-tap lock-in to an unfamiliar script while scrolling.
3. **Cancellation and dismissal:**
   - Tapping **Cancel**, pressing Android system Back, dragging the top sheet handle down, or tapping the modal barrier closes the sheet and discards any unconfirmed draft change with zero persistence or native bridge calls.
4. **Confirming with Apply:**
   - Tapping **Apply** closes the sheet returning the chosen `Locale?` draft (`null` for **System default**, or `Locale('de')`, etc.).
   - If the chosen value equals the already-active saved setting and `_localeError == null`, no redundant disk or bridge write occurs.
   - Otherwise, `_selectLocale(chosen)` runs:
     1. Sets `_isSavingLocale = true`, clears `_localeError` and `_failedLocale`, and stores the in-flight `Future<void>` in `_localeUpdate`.
     2. Calls `updateAppLocale(chosen)`:
        - Updates `appLocaleNotifier.value = chosen` so `MaterialApp` rebuilds immediately in the chosen language (including the open Appearance screen and its category header).
        - Writes `'pref_app_locale'` to Flutter `SharedPreferences` (removing the key or storing `""` when `chosen == null`, or storing `chosen.languageCode` when explicit).
        - Invokes `AndroidNotificationPlatform.setAppLocale(chosen?.languageCode)` over `MethodChannel('com.notificationhandler/bridge')`.
        - Native Android writes `AppLocalePrefs` (`notiflow_locale`), updates `LocaleManager.applicationLocales` on API 33+, calls `DigestNotifier.ensureChannels(localizedContext)` so notification channel titles and descriptions update in Android system settings, and calls `QuickMuteWidgetProvider.refreshAll(context)` so all placed `3×1`, `4×2`, and `4×4` home-screen widgets re-render in the new language.
5. **Disabled states:**
   - While `_isSavingLocale` or `_isResetting` is `true`, `appearance-language-row` and any active `Retry` button are disabled to prevent concurrent overlapping writes.
6. **Failure and recovery feedback:**
   - If Flutter `SharedPreferences` fails to write or the native `setAppLocale` bridge call throws an error:
     - Do **not** show a success toast.
     - Reload the previously persisted locale into `appLocaleNotifier` where recoverable so Flutter UI does not claim an unsaved native state.
     - Surface inline error copy on the Appearance Language card (proposed: `Could not update app language. Please try again.`) alongside a `Retry` `TextButton` (`appearance-language-retry`) that retries `_selectLocale(_failedLocale)`.

---

## 5. Data and invariants

### 5.1 Storage locations, keys, and migration lifecycle

| Store | Key / File | Allowed values | Default | Purpose & lifecycle |
| --- | --- | --- | --- | --- |
| Flutter `SharedPreferences` | `'pref_app_locale'` | Absent / `""` (System default) or supported Wave-1 BCP-47 tag (`'en'`, `'hi'`, `'it'`, `'de'`, `'vi'`, `'es'`, plus optional `'pl'`, `'ko'`) | Absent (`null` → **System default**) | Read before `runApp` in `lib/main.dart` (alongside `'pref_theme_mode'` and `'pref_presentation_animations'`) so the very first Flutter frame renders in the saved language without an English flash. |
| Android `SharedPreferences` (`notiflow_locale`) | `'locale_tag'` | `""` / `"system"` or supported Wave-1 BCP-47 tag | `""` (**System default**) | Owned by `AppLocalePrefs.kt` (mirroring `AppThemePrefs.kt`). Read by `QuickMuteWidgetProvider`, `OverviewWidgets`, `MediumOverviewWidget`, `LargeOverviewWidget`, `WidgetSchedule`, and `DigestNotifier` when Flutter is not running. |
| Android 13+ Framework (`API 33+`) | `LocaleManager.applicationLocales` | `LocaleList.getEmptyLocaleList()` (System default) or `LocaleList.forLanguageTags(tag)` | Empty `LocaleList` | Syncs Notiflow with Android's system **Settings → System → Languages → App languages** picker and localizes widget-picker labels on Android 13+. Enabled via `androidResources { generateLocaleConfig = true }` in `android/app/build.gradle.kts` (no `androidx.appcompat` dependency needed). |

- **Migration & existing upgrades:** Existing users upgrading from pre-`NF-035` builds have neither `'pref_app_locale'` nor `notiflow_locale`. Both default cleanly to **System default** with zero schema migration required in SQLCipher (`NotiflowDatabase.kt`).
- **Android 13+ startup & resume reconciliation:** If a user on Android 13+ changes Notiflow's language from Android's system per-app language settings while Notiflow is backgrounded or closed, `LocaleManager.applicationLocales` becomes the authoritative new choice. On startup and `AppLifecycleState.resumed`, Notiflow reads the current native effective tag from the bridge: if `LocaleManager` differs from `'pref_app_locale'` / `notiflow_locale`, both stores and `appLocaleNotifier` sync to match `LocaleManager` (and refresh widgets/channels).
- **Missing, old, partial, or invalid locale values:**
  - If `'pref_app_locale'` or `notiflow_locale` contains an unknown, malformed, or unsupported tag (for example, `'ja'`, `'ar'`, or corrupted text), lookup helpers first attempt a base language-code match against supported Wave-1 locales (so `'es-PE'` or `'de-AT'` resolves to `'es'` or `'de'`), and otherwise fall back safely to **System default** (and ultimately `'en'`) without throwing exceptions.

### 5.2 Canonical database sentinels versus display-time localization

Notiflow must **never** store localized Notiflow sentinel text inside SQLite or cross-layer native payloads, and must **never** translate real user or third-party notification data:

| Data category | Exact code locations (`995d678`) | Storage invariant | Display invariant |
| --- | --- | --- | --- |
| Third-party notification content (`title`, `body`, `sender`, conversation lines) | `NotificationHandlerListenerService.kt`, `NotiflowDatabase.kt`, `activity_screen.dart` | Stored verbatim as captured (unless replaced by canonical `SensitiveContent.HIDDEN` when sensitive-content protection triggers). | Rendered verbatim in original captured language. Never passed through translation catalogs. |
| Sensitive-content marker | `SensitiveContent.kt:5` (`"Sensitive content hidden"`), `NotiflowDatabase.kt:356,366`, `activity_grouping.dart:58`, `activity_screen.dart:1439,1445` | Always stored as exact canonical `"Sensitive content hidden"` so `groupActivityEvents` keeps sensitive rows ungrouped. | Mapped at Flutter display time to `context.l10n.sensitiveContentHidden` so historical and new masked rows immediately appear in the selected app language. |
| VIP breakthrough reason | `NativeScheduleStore.kt` (`"Allowed: VIP breakthrough"`), `activity_screen.dart:864` | Always stored/emitted as exact canonical `"Allowed: VIP breakthrough"` so VIP badge detection never breaks. | Mapped at Flutter display time to `context.l10n.reasonAllowedVipBreakthrough`. |
| Schedule & history-only evaluation reasons | `NativeScheduleStore.kt:349-539,614`, `schedule_evaluator.dart`, `activity_screen.dart:616,2464` | Canonical markers (such as history-only recording and schedule block/allow reasons) remain canonical in SQLite/JSON payloads. | Mapped at Flutter display time via canonical reason matchers / structured parameters to localized `AppLocalizations` templates (with zero semicolons in user-facing output), while keeping any embedded user-authored rule name verbatim. |
| Missing app display name fallback & Dual-app badge | `DualAppDetector.kt:25,316,319`, `NativeScheduleStore.kt:1422-1423`, `WidgetSchedule.kt:36`, `import_app_row.dart:93` | Canonical `"App name unavailable"` sentinel preserved for equality checks (`import_app_row.dart:93`) and never replaced by a package ID (`AGENTS.md`). | Mapped at UI render time in Flutter (`context.l10n.appNameUnavailable`) and in `4×4 Live Dashboard` (`@string/app_name_unavailable`), and localized `" (Dual)"` profile label formatting applied at display time. |
| Built-in vs user-modified App Categories | `lib/domain/engine/app_category.dart`, `pref_managed_app_categories` | Built-in category IDs (`'all'`, `'messaging'`, `'social'`, `'productivity'`, `'food_shopping'`, `'travel'`, `'finance'`, etc.) remain stable IDs. | Untouched built-in categories resolve localized labels by `id` (when `item.isBuiltIn` and `item.label` still equals the canonical English default). User-created categories or built-in categories renamed by the user render `item.label` verbatim. |
| Built-in Rule Presets vs saved user rules | `lib/domain/models/rule_preset.dart`, `lib/domain/models/rule_template.dart`, `pref_rule_templates` | Built-in preset IDs remain canonical. User-created or user-edited saved rule names persist verbatim. | Built-in presets and the untouched default `'Focus Hours'` template localize via `AppLocalizations` while user-saved rule names render verbatim. |

### 5.3 Reset All and Portable Backup invariants

- **Reset All ([reset-all-protocol.md](reset-all-protocol.md)):**
  - Language is locally stored user preference state and is **not** exempt from Reset All (only onboarding completion, `pref_whats_new_seen_version`, and technical SQLCipher key material are exempt).
  - `_handleResetAll` in `lib/presentation/screens/settings_screen.dart` must `await _localeUpdate` (alongside `_themeUpdate` and `_animationsUpdate`) before executing repository and native reset steps so an in-flight language save cannot finish after reset and resurrect a pre-reset language.
  - `ScheduleRepository.resetAllData()` clears `'pref_app_locale'` automatically with non-exempt `SharedPreferences` keys.
  - `AndroidNotificationBridge.resetAllData()` synchronously commits `AppLocalePrefs.reset(context)` (`synchronous = true`), clears `LocaleManager.applicationLocales` to empty (`LocaleList.getEmptyLocaleList()`) on API 33+, re-runs `DigestNotifier.ensureChannels` with the post-reset system-locale context, and refreshes placed home-screen widgets (already coordinated under `NativeScheduleStore.resetLock`).
  - On reset completion in Flutter, `appLocaleNotifier.value = null`, `_localeError = null`, and `_failedLocale = null` apply immediately: `< 900 dp` pops to the Settings root hub (now rendered in the system default language) and `>= 900 dp` refreshes Split View in place.
  - On partial reset failure, surface the reset failure warning without reporting success, reload the effective stored locale into `appLocaleNotifier`, and keep the sub-page open for retry.
- **Portable `.notiflow` backups ([selective-backup.md](selective-backup.md)):**
  - `exportSelectiveBackupToFile()` and selective/legacy backup import explicitly **exclude** `'pref_app_locale'`, matching `'pref_theme_mode'` and `'pref_presentation_animations'`.
  - Rationale: Language is a device-local UI presentation choice. Importing a `.notiflow` rules backup shared from another device must not unexpectedly switch the user's interface into a language they cannot read.
- **Privacy, security, and copy invariants:**
  - **100% offline:** Zero network fetches, zero telemetry, `GoogleFonts.config.allowRuntimeFetching = false` (`lib/main.dart:85`), and no new Android permissions.
  - **No user-facing semicolons (`AGENTS.md`):** Zero `;` characters in any English or translated user-facing app text, subtitles, dialogs, toasts, widgets, or notifications.
  - **App display names only (`AGENTS.md`):** Package identifiers (such as `com.whatsapp`) never appear in localized summaries, widgets, notifications, or fallback labels.

---

## 6. Interactions and risks

1. **Bundled font glyph limits and `Tangerine-Bold` header clipping risk (verified against TTF `cmap` tables):**
   - `assets/google_fonts/` bundles `PlusJakartaSans` (`721` codepoints), `Newsreader` (`564` codepoints), and `Tangerine-Bold.ttf` (`230` codepoints) with runtime font fetching disabled (`lib/main.dart:85`).
   - `PlusJakartaSans` and `Newsreader` cover Basic Latin, Latin-1 (`it`, `de`, `es`), Latin Extended-A (`pl`), and `90/96` Vietnamese characters, while Devanagari (`hi`) and Hangul (`ko`) fall back cleanly to Android's bundled `NotoSansDevanagari` and `NotoSansCJK`/`NotoSansKR` system fonts for body and headline text without tofu boxes.
   - **Critical defect risk:** `AppTheme.headerTitleStyle` (`lib/presentation/theme/app_theme.dart:13-22`) hardcodes `fontFamily: 'Tangerine'`, `fontSize: 38` (`44` on tablet), and `height: 1.0`. `Tangerine-Bold.ttf` covers Basic Latin + Latin-1 only (`0` Devanagari, `0` Hangul, `0` Vietnamese Extended Additional, and only `10/128` Latin Extended-A). Rendering Vietnamese (`Tiếng Việt`), Polish (`Ustawienia` / `Działania`), Hindi (`सेटिंग्स`), or Korean (`설정`) with `Tangerine` at `height: 1.0` causes per-character fallback ("ransom-note" mixing of cursive Latin and sans-serif accented glyphs in `vi`/`pl`) and severe vertical clipping of Devanagari top/bottom matras, Vietnamese stacked diacritics, and Hangul syllable blocks.
   - **Mitigation:** Make `AppTheme.headerTitleStyle(BuildContext context, Color color)` locale-aware:
     - Keep `Tangerine` (`38/44 pt`, `height: 1.0`) only for locales whose header titles stay strictly within Latin-1 (`en`, `it`, `de`, `es`).
     - For extended-diacritic Latin locales (`vi`, `pl`), use `Newsreader` (`FontWeight.w600`, `28/32 pt`, `height: 1.25`) so every Latin Extended glyph renders uniformly in one bundled editorial serif typeface without fallback seams or stacked-diacritic clipping.
     - For non-Latin scripts (`hi`, `ko`), use non-cursive sans-serif (`PlusJakartaSans` with system `NotoSans` fallback, `FontWeight.w700`, `26/30 pt`, `height: 1.35`) so tall Devanagari matras and Hangul glyphs render cleanly with full vertical headroom.
2. **Text expansion (`25%–40%`) and large accessibility text scales (`1.4x–2.0x`):**
   - German (`de`), Italian (`it`), Spanish (`es`), Polish (`pl`), and Vietnamese (`vi`) frequently produce labels `25%–40%` longer than concise English labels (for example, `"Muted apps"`, `"Caught up"`, `"Silenced today"`, `"Manage Notification Access"`).
   - **Flutter surfaces at risk:** Compact status pills (`ACTIVE`, `NEEDS ACCESS`, `NEEDS PERMISSION`, `DEFAULT`), side-by-side Catch-up Digest and Overnight Quick Mute time cards (`settings_screen.dart`), bottom navigation destinations, `340 dp` wide-tablet master pane rows, and dialog/sheet button rows on `360 dp` phones at `1.4x–2.0x` text scale. Controls must wrap or stack (`Wrap`, `Flexible`, responsive `LayoutBuilder` thresholds) rather than truncating action meaning or overflowing `RenderFlex`.
   - **Native home-screen widgets at risk:**
     - `4×2 Notiflow Quick Overview` (`MediumOverviewWidget.kt:55-82`) already uses `fit(text, size, available)` to scale metric value and label font sizes down proportionally to fit each half-column, which protects against single-line clipping but needs verification with longer German/Italian/Vietnamese strings so scaled text stays legible (`>= 10–11 sp`).
     - `4×4 Notiflow Live Dashboard` (`LargeOverviewWidget.kt:28-42,101-160`) caps `LargeOverviewMetric` at `maxLines="2"` and `LargeOverviewText` at `maxLines="1"` with `ellipsize="end"`, and dynamically reduces muted-app row `capacity` (`0..3`) at higher font scales. Concise 1-to-1 translations and layout tests across `250×110 dp` (`4×2`) and `250×250 dp` (`4×4`) bounds must confirm zero clipped numbers or overlapping rows.
     - `3×1 Notiflow Quick Mute` (`QuickMuteWidgetProvider.kt`) uses short duration presets (`quick_mute_widget_15`, `quick_mute_widget_30`, `quick_mute_widget_60`, `quick_mute_widget_extend`) containing `<b>` and `<small>` HTML tags (`<b>1</b><small>hr</small>`). Translations must preserve valid inline `<b>`/`<small>` tags and compact unit abbreviations (`m`/`h` or locale standard) so preset buttons fit narrow `180 dp` hosts.
3. **Background native execution when Flutter is dead:**
   - `DigestNotifier` alarms (`7001`, `7002`), `NotificationHandlerListenerService`, and `AppWidgetProvider` broadcasts run when no Flutter engine exists.
   - Relying on Flutter-only `SharedPreferences` or `Locale.getDefault()` fails on Android 7–12 (`API 24–32`) when an in-app language override is active.
   - **Mitigation:** `AppLocalePrefs.localizedContext(context)` wraps `context` via `createConfigurationContext` whenever a non-system tag is stored in `notiflow_locale`, and `DigestNotifier` / `LargeOverviewWidget` format clock and weekday labels using that localized configuration and explicit `Locale` while honoring `DateFormat.is24HourFormat(context)`.
4. **Platform difference on Android 7–12 (`API 24–32`) versus Android 13+ (`API 33+`):**
   - On **API 33+**, `LocaleManager.applicationLocales` informs the Android OS of Notiflow's per-app locale, so the OS launcher's widget picker also displays localized widget titles and descriptions (`quick_mute_widget_label`, `widget_quick_overview`, `widget_live_dashboard`, and `@string/*_widget_description`), and Android's system **App languages** screen stays synchronized.
   - On **API 24–32**, Android has no OS-level per-app `LocaleManager`: Notiflow's Flutter UI, all placed home-screen widgets, widget error `Toast`s, and Digest/Insights notifications render in the user's selected in-app language via `AppLocalePrefs.localizedContext(context)`, while the OS launcher's widget-picker gallery continues to read manifest/provider labels in the device's system language (an inherent Android OS behavior below API 33).
5. **Concurrent saves, rapid switching, and Reset All races:**
   - Tapping **Reset All** immediately after applying a new language (or while `setAppLocale` is awaiting the platform channel) could allow an older save to overwrite post-reset defaults if unserialized. Tracking `_localeUpdate` and awaiting it inside `_handleResetAll` (plus holding `NativeScheduleStore.resetLock` during widget refreshes on reset) prevents stale resurrection.
6. **Preserving `1,200+` existing English widget test assertions:**
   - `test/` currently contains `36` test files (`19` widget test files) with `1,197 find.text`, `117 find.textContaining`, `22 find.widgetWithText`, and `15 find.byTooltip` calls asserting English copy, plus `203 MaterialApp(` test harnesses without `localizationsDelegates`.
   - **Mitigation:** Provide a `BuildContext` extension (`context.l10n`) returning `Localizations.of<AppLocalizations>(context, AppLocalizations) ?? AppLocalizationsEn()`. All `203` existing `MaterialApp` widget pumps continue resolving English strings with zero crashes and zero edits to unrelated tests, while new localization tests pump with full `AppLocalizations.localizationsDelegates` and `supportedLocales`.

---

## 7. Implementation context

All file paths, line numbers, and counts below were verified against commit `995d678` and describe **current unlocalized code** alongside the **proposed implementation plan**.

### 7.1 Verified codebase inventory (`995d678`)

- **Flutter Dart codebase (`lib/` — `78` `.dart` files, `~37,620` lines, `~1,644` user-facing string literals across `50` files):**
  - **Highest-density UI files:**
    - `lib/presentation/screens/settings_screen.dart` (`~266` strings, including `_buildAppearanceSection` at lines `1959–2090` and `_handleResetAll` at lines `792–805`)
    - `lib/presentation/screens/activity_screen.dart` (`~177` strings, plus canonical sentinel checks at lines `616`, `864`, `1439`, `1445` and manual month/12h formatters at lines `483–525`)
    - `lib/presentation/screens/dashboard_screen.dart` (`~104` strings, including time-of-day greetings and focus quotes)
    - `lib/presentation/widgets/selective_backup_dialogs.dart` (`~83` strings)
    - `lib/presentation/screens/import_rules_screen.dart` (`~80` strings)
    - `lib/presentation/widgets/whats_new_sheet.dart` (`~79` strings — localize sheet UI chrome + current/new release notes per Confirmed Decision #6)
    - `lib/presentation/widgets/import_summary_sheet.dart` (`~66` strings)
    - `lib/presentation/screens/app_details_screen.dart` (`~59` strings)
    - `lib/presentation/screens/schedule_editor_screen.dart` (`~58` strings)
    - `lib/presentation/screens/bulk_apply_screen.dart` (`~47` strings)
  - **Domain, data, and platform files returning user-facing English copy (to refactor to localization keys/enums or display-time mappers):**
    - `lib/domain/engine/app_category.dart` (`allAppsCategoryItem`, `10` built-in `defaultAssignableAppCategories`, and `'Uncategorized'`)
    - `lib/domain/models/rule_preset.dart` (`3` built-in rule presets with titles, descriptions, and badges)
    - `lib/domain/models/rule_template.dart` (default `'Focus Hours'` template)
    - `lib/domain/engine/schedule_evaluator.dart` and `lib/domain/engine/activity_grouping.dart:58`
    - `lib/data/services/app_update_controller.dart`, `lib/data/services/backup_inspection.dart`, `lib/data/services/backup_codec.dart`, `lib/data/repositories/schedule_repository.dart`
    - `lib/presentation/widgets/import_app_row.dart:93` (`'App name unavailable'` sentinel check)
  - **Manual English date, time, weekday, countdown, and plural formatters to unify via `package:intl` + ICU ARB plurals (honoring `ScheduleRepository.use24HourFormat`):**
    - Manual 12-hour `AM`/`PM` formatting: `lib/domain/models/schedule_rule.dart:44`, `lib/domain/models/overnight_schedule.dart:146`, `lib/presentation/screens/activity_screen.dart:500,520`.
    - Duplicated hardcoded English month arrays (`'Sept'` vs `'Sep'`): `lib/presentation/screens/activity_screen.dart:483,521`.
    - Duplicated weekday & recurrence summaries (`'Mon-Fri'`, `'Weekends'`, `'Every day'`, `'Mon'..'Sun'`): `lib/presentation/screens/insights_screen.dart:156`, `lib/presentation/widgets/dual_app_sheet.dart:314-328`, `lib/presentation/screens/app_details_screen.dart:1193-1207`, `lib/presentation/screens/bulk_apply_screen.dart:27-40`, `lib/presentation/screens/settings_screen.dart:2510-2513`, `lib/presentation/screens/schedule_editor_screen.dart:1490-1507`.
    - Countdown and daypart strings: `lib/presentation/widgets/quick_mute_card.dart:371-379`, `lib/presentation/screens/app_details_screen.dart:1209-1215`, `lib/presentation/widgets/activity_filter_sheet.dart:350`, `lib/presentation/screens/settings_screen.dart:417-423`, `lib/presentation/screens/dashboard_screen.dart:1457`.
    - Manual English `count == 1 ? '...' : '...s'` ternaries (`rule`/`rules`, `category`/`categories`, `VIP`/`VIPs`, `Window`/`Windows`, `app`/`apps`) → migrate to ICU `{count, plural, =0{...} one{...} few{...} many{...} other{...}}` messages.
  - **Theme, motion, and shared sheet widgets:**
    - `lib/main.dart:21-54,85` (`themeModeNotifier`, `updateAppThemeMode`, `GoogleFonts.config.allowRuntimeFetching = false`)
    - `lib/presentation/theme/app_theme.dart:13-22` (`AppTheme.headerTitleStyle`)
    - `lib/presentation/widgets/bottom_sheet_constraints.dart`, `lib/presentation/widgets/sheet_elements.dart`, `lib/presentation/widgets/frosted_search_bar.dart`
- **Native Android codebase (`android/app/src/main/` — `24` Kotlin files under `kotlin/com/notificationhandler/notification_handler/`, `3` widget string XML files totaling `52` `<string>` entries):**
  - **Home-screen widget XML resources (`res/values/`):**
    - `quick_mute_widget_strings.xml` (`18` `<string>` entries: widget picker labels `quick_mute_widget_label`, `widget_quick_overview`, `widget_live_dashboard`, `3×1` caption/description, HTML-styled preset labels `quick_mute_widget_15` / `_30` / `_60` / `_extend` / `_extend_compact`, `End now`, `Set up`, and `4` error/retry strings).
    - `medium_overview_strings.xml` (`10` `<string>` entries for `4×2 Notiflow Quick Overview` metrics, empty states, accessibility actions, and description, plus `5` `<style>` blocks that must stay in base `values/` only).
    - `large_overview_strings.xml` (`24` `<string>` entries for `4×4 Notiflow Live Dashboard` metrics, muted-app list states, `Until %1$s`, `Mutes at %1$s` / `Unmutes at %1$s`, `Mutes %1$s` / `Unmutes %1$s`, and accessibility description, plus `2` `<style>` blocks that must stay in base `values/` only).
  - **Home-screen widget Kotlin providers & helpers:**
    - `QuickMuteWidgetProvider.kt` (renders `3×1` widget & shared control bar, shows error `Toast`s, `refreshAll(context)` / `refreshNow(context)` triggers both `refreshControls` and `OverviewWidgets`).
    - `OverviewWidgets.kt`, `MediumOverviewWidget.kt`, `LargeOverviewWidget.kt`, `OverviewControls.kt`, `WidgetSchedule.kt` (line `36` `"App name unavailable"` fallback, and `LargeOverviewWidget.kt:131-139` `DateFormat.getTimeFormat` & `DateUtils.formatDateTime`).
  - **Summary notification channels & templates:**
    - `DigestNotifier.kt` (`2` notification channels `catch_up_digest` and `weekly_insights` with `4` hardcoded English strings, plus localized time range formatting).
    - `DigestPlanner.kt` (`9` live summary templates across `scheduledDigestText()` and `weeklyInsightsText()`, plus `5` legacy unit-test templates in `digestText()` — extract live templates into `res/values/strings.xml` with `<plurals>` while passing a lightweight strings interface into `DigestPlanner` so pure-JVM `DigestPlannerTest.kt` continues running without Robolectric overhead).
  - **Bridge, prefs, & manifest:**
    - `AppThemePrefs.kt` (`notiflow_theme` reference pattern for new `AppLocalePrefs.kt` using `notiflow_locale`).
    - `AndroidNotificationBridge.kt` (add `setAppLocale` and `getAppLocale` handlers, and clear `AppLocalePrefs` in `resetAllData` at line `499`).
    - `MainActivity.kt` (already declares `locale|layoutDirection` in `AndroidManifest.xml:27` `android:configChanges`, and `android:label="Notiflow"` stays unchanged).
    - `android/app/build.gradle.kts` (`compileSdk = 36`, `minSdk = 24`, `targetSdk = 36`, AGP `9.1.1` — add `androidResources { generateLocaleConfig = true }`).

### 7.2 Proposed 4-phase rollout plan

1. **Phase 1 — Infrastructure, Picker UI, Native Sync, Reset All & Guardrail Harness:**
   - Enable `flutter_localizations` and `generate: true` in `pubspec.yaml`, add `l10n.yaml`, seed `lib/l10n/app_en.arb`, add `context.l10n` (`AppLocalizationsEn()` test-safe fallback), add `appLocaleNotifier` + `'pref_app_locale'` startup hydration in `lib/main.dart`, and make `AppTheme.headerTitleStyle` locale-aware.
   - Build the **Settings → Appearance → Language** card and themed Language selection bottom sheet (`FrostedSearchBar`, **System default**, dual native + English rows, Cancel + brown `AppTheme.lightPrimary` Apply footer, error + Retry state).
   - Add `AppLocalePrefs.kt`, `setAppLocale`/`getAppLocale` on `com.notificationhandler/bridge`, `generateLocaleConfig = true`, API 33+ `LocaleManager` sync + startup reconciliation, and Reset All serialization/clearing across Flutter and Android.
   - Land `test/l10n/l10n_fidelity_test.dart` so every subsequent phase runs under automated parity and fidelity enforcement.
2. **Phase 2 — Flutter String Extraction, `intl` Consolidation & Sentinel Display Mapping:**
   - Extract the `~1,644` user-facing Dart strings into `lib/l10n/app_en.arb` by screen/module slice, keeping third-party notification fields and user-typed names untouched.
   - Consolidate manual English 12h/month/weekday/countdown/plural logic into shared locale-aware `intl` helpers honoring `ScheduleRepository.use24HourFormat` and ICU `plural` ARB entries.
   - Wire display-time localization mappers for `"Sensitive content hidden"`, `"Allowed: VIP breakthrough"`, `"App name unavailable"`, native schedule decision reasons, untouched built-in App Categories and Rule Presets, and `WhatsNewSheet` UI chrome + current release notes.
3. **Phase 3 — Native Android Resource Extraction & Wave-1 Translation Catalogs:**
   - Extract `DigestNotifier.kt` and `DigestPlanner.kt` strings and `<plurals>` into `android/app/src/main/res/values/strings.xml`, and route `AppLocalePrefs.localizedContext(context)` through `QuickMuteWidgetProvider`, `OverviewWidgets`, `MediumOverviewWidget`, `LargeOverviewWidget`, `WidgetSchedule`, and `DigestNotifier`.
   - Generate the approved Wave-1 LTR translation catalogs (`lib/l10n/app_<lang>.arb` and `android/app/src/main/res/values-<lang>/{strings,quick_mute_widget_strings,medium_overview_strings,large_overview_strings}.xml` — strings/plurals only, zero `<style>` duplication) strictly following the 1-to-1 English literal translation rule.
4. **Phase 4 — Targeted Verification & Layout Regression Sign-off:**
   - Run targeted guardrail tests, targeted widget layout/flow tests (`360 dp` phone, `600`/`900+ dp` tablet, Light/Dark, `1.4x–2.0x` text scale, header script fallback, Reset All, backup exclusion), and targeted native JUnit/widget tests per [test-protocol.md](test-protocol.md).

### 7.3 Automated parity and 1-to-1 fidelity guardrail suite (`test/l10n/l10n_fidelity_test.dart`)

To protect an English-only maintainer permanently against translation drift or hallucinated extra phrasing, `test/l10n/l10n_fidelity_test.dart` enforces:

1. **Exact key parity:** Every non-metadata key in `app_en.arb` exists in every `app_<lang>.arb` (and vice versa, with zero orphan keys). Every `<string>` and `<plurals>` name across `res/values/{strings,quick_mute_widget_strings,medium_overview_strings,large_overview_strings}.xml` exists in every `res/values-<lang>/` directory, and `res/values-<lang>/` contains zero `<style>` definitions.
2. **Exact placeholder & markup parity:** Every `{placeholder}` name in an ARB entry and every positional/printf specifier (`%1$s`, `%1$d`, `%2$s`, `%s`) plus inline HTML tag (`<b>`, `</b>`, `<small>`, `</small>`) in an Android XML string matches the English source entry 1-to-1.
3. **Zero user-facing semicolons (`AGENTS.md`):** Rejects any `;` character across all ARB string values and Android XML `<string>`/`<plurals>` values (after stripping standard XML entity escapes if any, though plain UTF-8 characters are required).
4. **Brand & technical token preservation:** If the English source contains `"Notiflow"`, `"VIP"`, or `"AES-256"`, verifies the exact token count is preserved (never translated or dropped).
5. **1-to-1 anti-bloat & structural fidelity checks:**
   - Rejects empty or whitespace-only values and rejects untranslated identical English copies on non-`en` locales unless the key is in a tiny explicit invariant allowlist (such as `"Notiflow"` or `"—"`).
   - Verifies newline (`\n`) count parity and sentence count parity so a 1-sentence English label cannot quietly become a 2-sentence explanation in another language.
   - Enforces script-calibrated character and word-ratio ceilings against the English source string (accounting for concise CJK/Hangul syllables vs longer German/Italian/Vietnamese phrasing while failing strings that exceed expected translation expansion with extra unprompted clauses such as `"in this app"`).

---

## 8. Verification

> **Current verification status:** **Not yet tested.** `NF-035` is an unimplemented specification (`Status: To do`). Follow [test-protocol.md](test-protocol.md) during implementation: run only targeted tests for affected files by default, ask the user before running any full test suite, and never inspect a connected phone screen without explicit user permission.

### Planned verification scenarios (do not claim coverage beyond tested cases)

| Category | Scenario & inputs / actions | Expected outcome |
| --- | --- | --- |
| **Positive — In-app switch** | Open **Settings → Appearance → App language**, select `Deutsch (German)`, and tap **Apply**. | Sheet closes, Appearance page and navigation labels rebuild immediately in German, `'pref_app_locale'` saves `'de'`, native `setAppLocale` stores `'de'` in `notiflow_locale`, Appearance row subtitle shows `Deutsch (German)`, and cold-restarting the app renders the first frame in German without an English flash. |
| **Positive — System default** | Set Language to **System default** (`null`) on a device whose OS locale is `it-IT`, then test `es-PE`. | `it-IT` resolves to Italian (`it`). Regional `es-PE` resolves via base language matching to Spanish (`es`). |
| **Boundary — Unsupported OS locale** | Set Language to **System default** on a device whose OS locale is `ja-JP` or `ar-EG`. | App resolves deterministically to English (`en`) in LTR layout without crashes or partial mixed locales. |
| **Boundary — Search & empty state** | Open the Language sheet (`>= 6` languages), type `"viet"` or `"tiếng"`, then type `"zzzz"`. | `"viet"` and `"tiếng"` both match `Tiếng Việt (Vietnamese)`. `"zzzz"` displays `No matching languages found` inside the themed panel without shrinking the sheet abruptly or losing the draft selection when cleared. |
| **Negative & cancellation** | Open the Language sheet, tap `हिन्दी (Hindi)`, then dismiss via **Cancel**, Android Back, top handle drag, or barrier scrim tap. | Draft selection is discarded. Active app language, `'pref_app_locale'`, and native `notiflow_locale` remain unchanged, and `setAppLocale` is not invoked. |
| **Negative — No-op & busy guard** | Apply the already-active language, or tap the Language row while `_isSavingLocale` or `_isResetting` is `true`. | Re-applying the active language performs zero disk/bridge writes. Tapping while saving or resetting is ignored (`enabled: false`). |
| **Failure & recovery** | Mock `setAppLocale` or `SharedPreferences` to throw an exception on **Apply**, then tap `Retry` with the mock restored. | No success toast appears. `appLocaleNotifier` stays synchronized with stored state, the Appearance Language card displays the inline error message and `Retry` button (`appearance-language-retry`), and tapping `Retry` completes the save and clears the error. |
| **Invariant — Third-party & user text untouched** | Record an English WhatsApp message (`"Dinner at 8?"`), create a custom saved rule `"Deep Work"`, add VIP `"Mom"`, and rename a category to `"My Chats"`, then switch Notiflow to German or Hindi. | `"Dinner at 8?"`, `"Deep Work"`, `"Mom"`, `"My Chats"`, and `"WhatsApp"` remain 100% verbatim in English, while Notiflow's surrounding UI chrome and untouched built-in categories render in German or Hindi. |
| **Invariant — Canonical DB sentinels** | Record a masked OTP notification (`"Sensitive content hidden"`), a `"Allowed: VIP breakthrough"` event, and a row with `"App name unavailable"` in English, then switch Notiflow to Italian or German. | Sensitive rows remain ungrouped in Activity (`activity_grouping.dart:58`), VIP breakthrough badge still renders (`activity_screen.dart:864`), package IDs remain hidden (`import_app_row.dart:93`), and all three Notiflow labels immediately render in Italian or German across historical rows. |
| **Native widgets & Digest notifications** | Place all 3 widgets (`3×1 Quick Mute`, `4×2 Quick Overview`, `4×4 Live Dashboard`), switch language to Spanish or German, trigger a widget error `Toast`, and fire Catch-up Digest (`7001`) & Weekly Insights (`7002`) with Flutter closed (check both API 24–32 `localizedContext` and API 33+ `LocaleManager`). | All 3 widgets refresh labels, empty states, localized times/weekdays, and accessibility descriptions immediately. Error `Toast`s, notification channel names/descriptions, and Digest/Insights summaries render in Spanish or German even when Flutter is not running. |
| **Android 13+ system settings sync** | On Android 13+ (`API 33+`), change Notiflow's language inside Android's system **App languages** settings, then resume or launch Notiflow. | Startup/resume reconciliation detects the `LocaleManager` change, updates `'pref_app_locale'` and `appLocaleNotifier`, and keeps Flutter UI and widgets in sync. |
| **Reset All & backup exclusion** | Switch language to `Tiếng Việt (Vietnamese)`, export a `.notiflow` backup, run **Settings → Backup & Data → Reset All**, restart the app, and import the `.notiflow` backup. Also test Reset All while a language save is in flight and on partial reset failure. | Reset All awaits any in-flight language save, resets Flutter, `notiflow_locale`, `LocaleManager`, notification channels, and all 3 widgets to **System default** (persisting across restart). Importing the `.notiflow` backup restores selected rules/categories/VIPs without changing the device's language. Partial reset failure keeps the error visible for retry. |
| **Typography, sheet layout & `2.0x` scale** | Focused widget tests on the Language bottom sheet and main screens in Light & Dark themes across `360 dp` phone (`1.0x`, `1.4x`, `2.0x` text scale), `600 dp` portrait tablet, and `900+ dp` split view across `en`, `de`, `hi`, `vi`, `pl`, and `ko`. | Sheet height stays `<= 85%` of screen height including top handle and safe area, Cancel and brown `AppTheme.lightPrimary` Apply buttons share `14 dp` corner radius and wrap right-aligned without overflow, `AppTheme.headerTitleStyle` uses locale-aware non-clipping typography (`height >= 1.25`) for `hi`/`vi`/`pl`/`ko`, and TalkBack reads dual native + English option labels and selected states. |
| **Guardrails & existing test compatibility** | Run `flutter test test/l10n/l10n_fidelity_test.dart` and targeted existing English widget tests. | All parity, placeholder, zero-semicolon, brand, and 1-to-1 anti-bloat checks pass, and existing `MaterialApp` widget tests without explicit `localizationsDelegates` continue passing in English via `AppLocalizationsEn()` fallback. |

---

## 9. Maintenance

### 9.1 Step-by-step workflow for an English-only maintainer

Whenever a future feature, bug fix, or UI revision adds or changes user-facing Notiflow text:

1. **Author the English source string first:**
   - For Flutter UI: add or update the key in `lib/l10n/app_en.arb` alongside its `@key` metadata (`description` and typed `placeholders`). Never hardcode user-facing literals directly in Dart widgets, domain models, or services.
   - For native Android widgets or Digest/Insights notifications: add or update the `<string>` or `<plurals>` entry in base `android/app/src/main/res/values/` (`strings.xml`, `quick_mute_widget_strings.xml`, `medium_overview_strings.xml`, or `large_overview_strings.xml`). Keep `<style>` elements in base `res/values/` only.
   - Enforce Notiflow copy rules in English before translating: zero semicolons (`;`), app display names only (never package IDs), and `"Notiflow"` brand casing.
2. **Update every active Wave-1 locale catalog under the strict 1-to-1 translation contract:**
   - Add the corresponding key to every `lib/l10n/app_<lang>.arb` and/or `android/app/src/main/res/values-<lang>/*.xml`.
   - Apply the mandatory 1-to-1 rule: translate **only** the exact meaning of the English string with zero extra words, zero added context (never turn `"This is a feature"` into `"This is a feature in this app"`), exact `{placeholder}` / `%1$s` / `<b>` / `<small>` parity, untranslated `"Notiflow"`, and zero semicolons.
   - For `WhatsNewSheet`: translate any new or updated current-version release notes alongside UI chrome. Older historical release blocks do not require retroactive edits.
3. **Regenerate and run automated guardrails:**
   - Run `flutter gen-l10n` to verify compile-time Dart code generation.
   - Run `flutter test test/l10n/l10n_fidelity_test.dart` so key parity, placeholder parity, HTML tag parity, brand invariants, semicolon checks, and 1-to-1 anti-bloat ratio checks verify every non-English file automatically without requiring the maintainer to read those languages.
4. **Keep storage, Reset All, and documentation synchronized:**
   - If a new internal status marker or built-in category/preset is introduced, store a canonical English sentinel or stable ID and map it to `AppLocalizations` at display time rather than persisting translated strings in SQLite or `SharedPreferences`.
   - Verify Reset All behavior per [reset-all-protocol.md](reset-all-protocol.md) whenever new persisted preferences are added.
   - Keep this document, [APP_FEATURES.md](../APP_FEATURES.md), [backlog.md](backlog.md), [settings-layout.md](settings-layout.md), [ui-component-inventory.md](ui-component-inventory.md), [quick-mute-widget.md](quick-mute-widget.md), [catch-up-digest.md](catch-up-digest.md), [weekly-focus-insights.md](weekly-focus-insights.md), [app-categories.md](app-categories.md), and [whats-new.md](whats-new.md) updated as rollout phases ship.

### 9.2 Open follow-up items and known limitations

- **Pending Wave-1 count sign-off:** Confirm `6` Core LTR languages (`en`, `hi`, `it`, `de`, `vi`, `es`) versus `8` Extended LTR languages (`+ pl`, `ko`) with the user before Phase 1/3 catalog generation begins.
- **Deferred Wave-2 RTL support:** Supporting Arabic (`ar`), Urdu (`ur`), or Hebrew (`he`) in a future ticket requires migrating the `112` directional padding/alignment/positioning call sites and `24` directional icons across `lib/presentation/`, reviewing horizontal swipe-to-delete and `AppToast` slide directions, and setting `android:supportsRtl="true"` in `AndroidManifest.xml` with full RTL widget layout verification.
- **Android 7–12 (`API 24–32`) OS widget-picker catalog limitation:** Below Android 13 (`API 33`), the launcher's own widget-picker drawer uses the OS system locale rather than Notiflow's in-app override, whereas placed home-screen widgets, widget error toasts, Digest/Insights notifications, and the entire Notiflow app use Notiflow's selected language across all supported Android versions (`minSdk = 24` through `targetSdk = 36`).
