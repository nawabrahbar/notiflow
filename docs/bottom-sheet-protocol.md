# Bottom-sheet UI protocol

## Status and purpose

This is the working design and behavior standard for modal bottom sheets in
Notiflow. It captures the presentation established by **Choose what to restore**
and **Review restore**, so new or revised sheets can feel consistent across
the app.

The standard is a target, not a claim that every existing sheet already
conforms. Apply it when creating or revising a sheet; do not expand a focused
change into an unrelated redesign of every modal.

## Scope and surface choice

- Use a **bottom sheet** for multi-section content, app or category selection,
  contextual details, and flows with several related actions.
- Keep a short, focused **alert dialog** for a brief yes/no decision, a small
  destructive confirmation, or a compact one-off input. Do not convert a
  dialog to a sheet solely for visual consistency when that would make the
  interaction less clear.
- Use the platform picker for platform-owned choices such as schedule time.
- Do not stack multiple sheets unless the next step genuinely needs a separate
  review or confirmation. If the flow returns to an earlier sheet, preserve the
  user's selections.

## Required presentation

### Layout and sizing

- Respect safe areas and keep content reachable above the keyboard and system
  insets.
- **Every app bottom sheet must be at most 85% of the screen height in total**,
  including its handle and safe-area padding. Constrain the sheet itself, not
  just its scrollable content. Short sheets should size to their content.
- Constrain wide sheets on tablets; the backup sheets use a 640 logical-pixel
  maximum width.
- Make long content scrollable rather than clipping or shrinking text.
- Use the app's light or dark theme surfaces, outline colors, and semantic
  colors. Avoid introducing a separate palette for a single sheet.
- Include the reference sheet's centered top handle and leave clear spacing
  before the heading. Check both the list and editor states where applicable.
  A visual handle must not change the sheet's dismissal or pending-operation
  behavior.
- Group related controls into rounded, outlined panels instead of presenting a
  long, undifferentiated list.

### Heading hierarchy

- Give the sheet a clear title. Use the import-sheet pattern: a 40-by-40
  themed icon container, a 22-pixel icon, and the theme's `headlineSmall` title
  style.
- Put a semantically matching icon before each section heading. Section
  headings follow the import-sheet style: `bodyMedium`, bold, with 0.4 letter
  spacing; section icons are 20 pixels. The Clear Activity and Filter Activity
  sheets use the shared compact `bodySmall` variant for their uppercase
  section headings.
- Do not add decorative or repeated icons that compete with the title or
  controls. Reuse an established icon for the same concept where possible.
- Keep explanatory text visually subordinate to headings and action labels.
  Use the theme's body styles and preserve normal text scaling.

### Content and controls

- Use concise, user-facing language that explains what a selection or action
  does and any meaningful consequence.
- Display **app names**, never package identifiers, in user-visible lists,
  subtitles, summaries, or details. When an app name is unavailable, use a
  neutral fallback such as “App name unavailable”; do not reveal its package
  identifier.
- Format dates and times for people, using localized display values rather
  than raw timestamps or serialized values.
- Keep section labels and category names readable and consistently
  capitalized.
- Use one visually primary action. Keep secondary navigation or cancellation
  actions distinct and reachable; let buttons wrap on narrow screens.
- Sheet action buttons must share Cancel's rounded-rectangle shape (14 logical
  pixels corner radius), not mix pill-shaped primary buttons with rounded
  secondary buttons. Non-destructive primary actions, including Create and Save,
  use the app's brown `AppTheme.lightPrimary` background with white text in both
  light and dark themes. Keep destructive actions in their semantic error colors
  and preserve disabled and loading states.
- Right-align the footer action group, with Cancel before the primary action.
  Let buttons wrap when needed and keep each wrapped row right-aligned.
- Label navigation accurately: use **Back** when it returns to a prior step
  with state preserved, and **Cancel** when it abandons the current flow.
- Keep destructive actions explicit about their scope. Disable an action when
  it cannot apply, and explain empty or unavailable content rather than
  showing technical placeholders.
- Give each selectable control an adequate tap target, a clear selected state,
  and accessible semantics. Do not rely on color alone.
- When a switch sits next to a 24 dp action icon, use `SheetCompactSwitch` so
  their visual heights are comparable while the switch retains a 48 dp touch
  target. Apply the same proportion check to other adjacent controls.

## Must not

- Do not show package IDs, raw timestamps, serialized data, stack traces, or
  implementation details to users.
- Do not put unrelated choices into one panel or make users scan a flat wall
  of text and controls.
- Do not hide important consequences in a secondary section or make a
  destructive action appear harmless.
- Do not use a sheet as a substitute for progress feedback. While work is
  running, show one clear progress state; avoid duplicate loaders.
- Do not silently discard selections when navigating Back, and do not label a
  dismissal as a successful confirmation.
- Do not force fixed heights or smaller text to accommodate long content.
- Do not present an empty, unavailable, or unselected section as if it contains
  data.

## Flow and state

- Selection sheets should make defaults and required choices clear.
- Review sheets should summarize the effective selection in readable terms.
  Show merge or replace behavior only when that behavior applies to selected
  data.
- If a section is empty, missing, or unavailable, state that plainly and avoid
  misleading action labels.
- Destructive confirmation copy should name what will be removed and the
  affected scope. Keep canceling safe and non-mutating.
- After successful work, close the sheet and use the app's normal success
  feedback; on failure, keep the error visible and do not report success.

## Verification checklist

For each new or revised sheet, verify the cases relevant to its behavior:

- Light and dark themes; phone and tablet widths.
- Normal and enlarged text, narrow screens, scrolling, keyboard/safe-area
  insets, and wrapped actions.
- Primary and Cancel buttons have matching rounded shapes; enabled
  non-destructive primary actions have brown backgrounds and white text in both
  themes, while destructive actions retain semantic error colors.
- Measure the complete sheet, including its handle and safe-area padding, and
  confirm that it does not exceed 85% of the screen height.
- Every selection default, empty state, unavailable state, and disabled action.
- Cancel, Back, dismissal, and confirmation separately; Back must preserve
  selections where the flow promises that.
- Destructive actions affect only the described scope; cancellation leaves
  data unchanged.
- Loading and failure states do not show duplicate progress indicators or
  success-shaped feedback.
- App names and localized dates are displayed; package identifiers and raw
  timestamps are not.
- Accessibility labels and control semantics remain understandable without
  color.

## Existing implementation references

- `lib/presentation/widgets/selective_backup_dialogs.dart` contains the
  shared import/export sheet sizing, themed panels, icon-led headings, and
  action styles.
- `lib/presentation/widgets/bottom_sheet_constraints.dart` supplies the common
  maximum height applied to app-owned modal sheets.
- `lib/presentation/screens/import_rules_screen.dart` builds the restore
  selection/review flow and preserves its draft when returning with Back.
- `docs/selective-backup.md` documents backup data and restore semantics.
- `lib/presentation/screens/activity_screen.dart` contains the Activity detail
  and clear-data sheets. The detail header uses the same 42-by-42 app-icon size
  as Activity log cards and omits the package identifier. Clear Activity uses
  the icon-led, themed selection-sheet structure and describes the data it
  removes. This alignment does not imply that every other app sheet has been
  migrated.
  Current filter-scoped clearing, confirmation, and single-message detail
  behavior are documented in [Dashboard and Activity UI](dashboard-activity-ui.md).

### Current reference: Clear Activity sheet

The following describes the current implementation, not a requirement that
every sheet copy it. Dimensions are logical pixels before accessibility text
scaling. Theme text styles below are defined in `app_theme.dart`; colors follow
the current light or dark theme.

- **Surface and layout:** The modal has a platform-provided drag handle,
  safe-area handling, a maximum width of 640 and a maximum total height of 85%
  of the screen. Its content scrolls with padding `24, 8, 24, 24` (left, top,
  right, bottom). The sheet uses the low container surface. Shared panels use
  the container surface, 14 padding, 14 corner radius and a themed
  outline-variant border at 35% opacity in light mode or 30% in dark mode.
- **Title and warning:** The scope-specific title uses `headlineSmall`
  (Newsreader 22, weight 600). Its delete-sweep icon is 22 inside a 40 × 40
  secondary-container tile with 12-radius corners and a 12 gap before the
  title. After a 16 gap, the warning panel has a 20 error-colored icon, a 10
  gap and `bodyMedium` text (Plus Jakarta Sans 15, weight 400).
- **Clear-matching panel:** A 12 gap precedes a panel with a `bodyMedium`
  summary at weight 600 and `bodySmall` detail (13) separated by 2. Its
  outlined delete icon button uses an 18 icon, error-colored foreground and
  border, 12-radius corners and a scope-specific tooltip/accessibility label;
  it has no visible text label. The summary and button are side by side with
  a 12 gap, or stacked with a 12 gap when the panel is narrower than 260 or
  text scale exceeds 1.25. Clear-all opens the shared destructive confirmation
  dialog; cancel preserves selections.
- **App heading and rows:** After a 16 gap, **APPS TO CLEAR** uses the shared
  compact section heading: `bodySmall` (13), weight 700, 0.4 letter spacing,
  with a 20 icon and an 8 gap. Another 8 gap precedes the app panel. Each
  checkbox row has zero additional horizontal content padding, a 32 × 32 app
  icon with 9-radius corners, and an 18 fallback icon when image bytes are
  unavailable. App display names use `bodyMedium` (15, weight 400); a
  non-primary profile has a profile-number subtitle. This is distinct from
  the shared compact backup/review app row, whose name uses 13.5.
- **Bottom actions:** After a 20 gap, **Cancel** is outlined and
  **Clear selected (N)** is filled with the error/on-error colors and a
  delete icon. The buttons use 14-radius corners and 14 vertical padding;
  horizontal padding is 16 for Cancel and 12 for Clear selected. A gap of 8
  separates their flexible widths in a 1:2 ratio. Labels, checkbox and button
  interaction use their Flutter/theme defaults where not explicitly styled.
- **Selection and effects:** No app is initially selected, so Clear selected
  is disabled. Selection is by app and profile; the count is the number of
  selected profiles. Clear selected acts on the captured matching records
  without an extra confirmation. Clear-all requires confirmation. Both remove
  matching records from Activity views while preserving Insights counts and
  held notifications; changed or later records are not included. Empty scopes
  show a toast instead of opening the sheet. See the linked Activity document
  for failure feedback and scope details.

The implementation currently lays out the bottom actions in a row rather than
explicitly wrapping them. Focused widget checks cover light and dark phone,
1.4× phone text and a tablet; they do not establish all text scales, TalkBack
behavior or physical-device layouts.

Filter Activity reuses the same panel, app selection rows, icon slots and button
styles for secondary actions. Clear and Cancel scroll with the filters; a
text-only Apply button floats above the content and aligns after Clear and
Cancel at the bottom, matching their height and corner radius. They
retain their filter-draft semantics and are not destructive Activity deletion
actions. The clone subtitle remains smaller than the app name.

This protocol describes presentation and interaction expectations; it does
not change backup semantics, data retention, or which actions require user
confirmation.

For app-owned dialogs, see [Dialog design protocol](dialog-design-protocol.md).
