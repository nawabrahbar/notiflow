# App Categories (NF-018)

## 1. Status and purpose

- **Status:** Implemented on branch `feat/custom-app-categories` (PR #32), rebased onto `main` with the floating-navigation and action animations. The More-sheet test scrolls its chip into view before tapping; focused verification is described below.
- **Problem:** Notiflow previously shipped with a fixed, hardcoded list of 10 app categories (`All apps` plus 9 built-in categories) rendered as a long horizontally scrolling chip strip. Users could not create custom categories, rename or delete existing categories, or view categories without horizontal thumb-scrubbing.
- **Goal:** Let users create custom app categories with curated icons, edit or delete both custom and built-in categories (except `All apps`), and replace the long horizontal chip strip with a compact top row plus a 2-column `All Categories` bottom sheet.
- **Non-goals:**
  - Replacing local categories wholesale from a backup. Optional category
    export/import uses a non-destructive merge; see [Selective backup](selective-backup.md).
  - Separate per-copy category overrides for Dual Apps (`pref_app_categories` remains keyed by `packageName`).

---

## 2. Decisions

- **`All apps` (`all`) is permanent and undeletable:** It always stays first and cannot be edited or removed.
- **All other categories (custom and built-in) can be edited or deleted:**
  - Renaming or changing the icon of a category preserves its `id` and all existing app assignments.
  - Deleting a category removes its manual assignments from `pref_app_categories`; affected apps revert to automatic classification or `'uncategorized'` if their auto-matched built-in category was also deleted.
- **Dedicated management in Settings → App Categories:** Mirrors **Settings → Saved Rules** with Add, Edit, Delete, and **Restore default categories** (shown when categories differ from defaults).
- **Top Chips + `More (N)` 2-column bottom sheet:**
  - When there are more than 4 total categories, `AppCategoryChips` shows up to 3 quick chips (`All apps` + top categories) plus `More (N)` to open the `All Categories` bottom sheet.
  - If the currently selected category lives in the `More` list, it is surfaced into the top row so the active filter remains visible.
  - `All Categories` bottom sheet provides a 2-column grid with app counts and **`Manage`**, which closes the sheet and opens **Settings → App Categories**. It has no creation action; all creation and editing happens in Settings.
- **Curated icon registry (`iconId`):** Icons are stored as stable string identifiers mapped to constant Material `IconData` values in `appCategoryIcons` (20 icons) so Flutter icon tree-shaking works safely in release builds.

---

## 3. Entry points and layout

1. **Add Apps (`AddAppsScreen`) and Apply Rules (`BulkApplyScreen`):**
   - `AppCategoryChips` sits above the app list in both screens.
   - Tapping `More (N)` opens `showAllCategoriesSheet` (`bottomSheetConstraints`, 28 dp top corners, drag handle, 2-column grid).
   - Tapping **`Manage`** pops the sheet and opens Settings App Categories through `SettingsScreen(initialCategory: SettingsCategory.appCategories, openInitialCategory: true)`. Below 900 dp it uses the exact `_SettingsCategoryPage` used by the Settings hub, including its Newsreader title and Back control. Back returns to Add Apps / Apply Rules; at 900 dp and above it uses Settings' existing split view with App Categories selected. Both entry points share the same management controls and repository data.
2. **Move In (`MoveAppsSheet`):**
   - Opened from Add Apps when a specific assignable category is selected; displays the resolved category name and icon.
3. **App Details (`AppDetailsScreen`):**
   - Displays the resolved category name (custom or built-in) in the app profile card.
4. **Settings (`SettingsScreen`):**
   - `SettingsCategory.appCategories` appears in the Settings hub (`< 900 dp`) and master-detail split view (`>= 900 dp`) right after **Saved Rules**.

---

## 4. Controls and flow

- **Backup:** Export and import offer an unchecked App categories choice.
  Exports include category definitions and manual assignments. Import merges
  categories by case-insensitive name, remaps colliding IDs, and preserves local
  icons and existing assignments. It never deletes local categories; absent or
  unchecked category data leaves them unchanged. Unsupported/invalid category
  sections are disabled without preventing other supported sections from import.

- **Create / Edit Category Bottom Sheet (`showAppCategoryEditorSheet`):**
  - Opened by Settings' Add category or Edit controls, with the shared icon-led sheet heading, drag handle, scrollable content and safe-area padding. Total height is capped at 85% of the screen and width at 640 dp; keyboard space is reserved and actions wrap for enlarged text.
  - **Name field:** Required, trimmed, max 30 characters, case-insensitive unique against `All apps` and all existing categories. Inline validation errors appear for empty, over-length, or duplicate names.
  - The name field uses the shared compact sheet input component also used by
    the VIP editor; its validation remains category-specific.
  - Opening Add or Edit does not focus the name field or open the keyboard automatically. Tap the name field to start typing.
  - Both sheets leave 20 dp below the heading before the name field.
  - **Icon picker:** 20 curated Material icons (`44 × 44 dp` touch targets with semantic labels).
  - **Actions:** `Cancel` and `Create` / `Save` (with loading indicator while persisting).
    Create and Save use the same rounded shape as Cancel, with a brown background and white text in both themes.
    The footer buttons are right-aligned, including when they wrap.
  - Cancel, Back and barrier dismissal do not save. Invalid input or save failure keeps the sheet open with an inline error; persistence failures are logged. Saving disables the input, icon choices and action buttons.
- **Delete Category (`_showDeleteCategoryDialog`):**
  - Confirmation dialog (`AppConfirmationDialog`, destructive styling) explaining that assigned apps return to automatic or `Uncategorized`.
- **Restore Default Categories (`_confirmRestoreDefaultCategories`):**
  - Visible in Settings → App Categories whenever `hasModifiedDefaultCategories` is true; restores the 9 built-in categories and drops custom category assignments after confirmation.

---

## 5. Data and invariants

- **Model (`AppCategoryItem` in `lib/domain/engine/app_category.dart`):**
  - Fields: `id` (`String`), `label` (`String`), `iconId` (`String`), `isBuiltIn` (`bool`).
  - Custom IDs are generated as `'custom_<microsecondsSinceEpoch>'`.
- **Preferences (`ScheduleRepository`):**
  - `pref_managed_app_categories`: JSON array of `AppCategoryItem`s (absent on fresh install/reset, meaning the 9 built-in categories apply).
  - `pref_app_categories`: JSON map of `packageName -> categoryId`.
- **Startup & Orphan Safety (`ScheduleRepository.initialize`):**
  - `pref_managed_app_categories` is loaded **before** `pref_app_categories`.
  - Any `pref_app_categories` entry whose `categoryId` is no longer present in `_managedCategories` is silently dropped instead of throwing `FormatException`.
- **Reset All (`ScheduleRepository.resetAllData`):**
  - Clears `pref_app_categories` and `pref_managed_app_categories` and restores `_managedCategories` to the 9 built-in defaults (see [Reset All protocol](reset-all-protocol.md)).

---

## 6. Interactions and risks

- **Deleted category while selected:** `AddAppsScreen` and `BulkApplyScreen` check whether `_selectedCategory` / `_category` still exists in `repository.allAppCategories` and fall back to `'all'` if it was deleted in Settings.
- **Enlarged text & narrow widths (`360 dp`, `2.0x` text scale):**
  - `AppCategoryChips` stays single-row horizontally scrollable to avoid multi-row wrapping pushing lists into overflow when the keyboard is open.
  - `All Categories` bottom sheet uses `IntrinsicHeight` 2-card rows so long names wrap cleanly without clipping.

---

## 7. Implementation context

- [app_category.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/domain/engine/app_category.dart)
- [schedule_repository.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/data/repositories/schedule_repository.dart)
- [app_category_chips.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/presentation/widgets/app_category_chips.dart)
- [app_category_editor_sheet.dart](../lib/presentation/widgets/app_category_editor_sheet.dart)
- [move_apps_sheet.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/presentation/widgets/move_apps_sheet.dart)
- [settings_screen.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/presentation/screens/settings_screen.dart)
- [add_apps_screen.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/presentation/screens/add_apps_screen.dart)
- [bulk_apply_screen.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/presentation/screens/bulk_apply_screen.dart)
- [app_details_screen.dart](file:///home/antigravity/nawabrahbar/notiflow/lib/presentation/screens/app_details_screen.dart)

---

## 8. Verification

- **Automated tests:**
  - `test/presentation/app_categories_test.dart`: Covers repository CRUD, validation, orphan cleanup, Reset All, absence of creation in All Categories, Manage navigation/header parity, and Settings creation/edit/deletion/restoration. Sheet checks cover light/dark themes, phone/tablet widths, enlarged text, keyboard clearance, height limits, validation and non-mutating Cancel/Back/barrier dismissal.
  - `test/presentation/new_screens_test.dart` & `test/presentation/appearance_settings_test.dart`: Updated and passing in CI.
- **Pending checks:**
  - Device verification: Light/Dark themes, `360 dp` phone & tablet split view, `2.0x` text scale, `More` sheet scrolling with many custom categories, and TalkBack navigation.
