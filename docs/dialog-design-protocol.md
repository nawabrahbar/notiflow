# Dialog design protocol

## Status and scope

This protocol guides app-owned dialogs and future dialog changes. It complements
the [bottom-sheet protocol](bottom-sheet-protocol.md): use sheets for richer
multi-section flows and dialogs for focused decisions, compact input, and
blocking progress. Native file pickers retain their platform UI. Time pickers
use Flutter's Material `showTimePicker` through the shared `showAppTimePicker`
helper (`lib/presentation/widgets/app_time_picker.dart`), which enforces
Notiflow's in-app 12h/24h setting (`ScheduleRepository.use24HourFormat`) via
`MediaQueryData.alwaysUse24HourFormat` across Schedule Rule Editor (start/end),
Catch-up Digest (morning/evening), and Overnight Quick Mute (start/end)
regardless of the phone's OS clock format.

The approved work harmonizes existing dialogs without changing their actions,
defaults, data scope, or navigation. Converting input dialogs to sheets is a
separate decision. Dialogs opened from a sheet remain dialogs.

Shared confirmation presentation lives in
`lib/presentation/widgets/app_dialog.dart`; input and progress dialogs reuse its
surface, shape and action styles while retaining their specialized layouts.
The pasted-backup field owns its controller for the lifetime of the dialog,
including its closing animation.

## Presentation

- Use the app's themed low surface, rounded corners, and typography: the
  `headlineSmall` family and weight for dialog titles, `bodySmall` for
  explanatory text, and `labelLarge` for actions. Follow the active light or
  dark theme; do not introduce a separate palette.
- Keep titles concise and content readable. Show app display names, not package
  identifiers. Use an icon only when it clarifies the purpose; avoid redundant
  decoration.
- Style the safe or secondary action as an outlined button and the main action
  as a filled button, with rounded corners and clear labels. For destructive
  actions, use the theme's error and on-error colors and state what will be
  removed and what remains.
- Content and actions must fit narrow screens, large text, and keyboard insets.
  Scroll long dialog content instead of clipping it; allow actions to wrap.
  Dialogs are not subject to the 85% bottom-sheet height rule.
- Maintain accessible contrast, labels, focus, and tap targets. Do not rely on
  color alone to communicate a destructive action.

## Behavior and safety

- Cancellation, system Back, and dismissing the barrier must not perform an
  action. Preserve each dialog's existing dismissal behavior unless a change
  is explicitly approved.
- Confirm destructive operations only after an explicit action. Do not change
  which records are affected, existing confirmation labels, or the handling of
  errors solely to standardize appearance.
- Input dialogs retain their values, validation, keyboard behavior and result
  semantics. Never log pasted backup content.
- A blocking progress dialog has one progress indicator, an understandable
  message and the existing dismissal policy. Do not imply completion before
  the operation completes.
- Use sheets and dialogs according to their purpose, not solely for visual
  uniformity. Do not stack another sheet over an existing sheet just to show a
  brief confirmation.

## Existing flows in scope

- Settings: clear Insights, reset data, delete a saved rule, and update choice.
- Rules page: delete selected apps and their rules.
- History: confirm deletion of an app's recorded history.
- Vault and bulk-apply result sheets: confirm removal or undo actions.
- Schedule editor: confirm a duplicate rule.
- Import: paste backup content and blocking import progress.
- App details: choose a custom mute duration.

Clear Activity already uses a bottom sheet. Platform-owned file pickers and
Flutter's Material time picker (invoked via `showAppTimePicker` to enforce
`ScheduleRepository.use24HourFormat` via `MediaQueryData.alwaysUse24HourFormat`
regardless of the phone's OS clock format) are outside this protocol's custom
dialog layout rules. The list describes current entry points;
it is not a claim that every possible screen size or future dialog is covered.

## Verification

For affected dialogs, exercise the relevant cases:

- Light and dark themes, narrow phones, tablets, enlarged text, long app or
  rule names, and keyboard insets. Titles, content, and actions remain
  reachable without overflow.
- Confirm, cancel, Back, and barrier dismissal preserve their existing
  outcomes; cancellation never mutates data.
- Destructive actions affect only the described data. Input values and
  validation remain unchanged; failures do not look like success.
- Confirmations opened from a sheet return to that sheet. Import progress
  remains non-dismissible while work is running and uses one indicator.
- Existing UI text uses display names, and screen-reader labels and focus are
  understandable.

Add regression tests for changed behavior and test representative dialogs on
device. This checklist is not exhaustive; update it when new cases are found.
