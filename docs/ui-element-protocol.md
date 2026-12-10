# UI element protocol

## Status and purpose

This is the working standard for **every** app-owned UI element, whether it is
currently shared, screen-local, or used only once. It applies whenever an
element is created or changed on a screen, dialog, sheet, or shared widget.
Its goals are to preserve the app's established design, prevent new instances
from drifting away from existing ones, and make a change to a repeated pattern
reach its relevant instances without changing what their controls do.

It is a target for affected work, not a claim that existing elements already
comply or that all visually similar elements must become identical. It does
not approve a redesign of unrelated screens or a change to feature behavior.
Read this alongside the [UI design protocol](ui-design-protocol.md), the
[component inventory](ui-component-inventory.md), the relevant feature
documentation, and the more specific
[bottom-sheet](bottom-sheet-protocol.md) or
[dialog](dialog-design-protocol.md) protocol when applicable.
When updating this document, follow the
[documentation protocol](documentation-protocol.md).

**Current implementation:** Some patterns, including the search field, are
already shared. Others remain screen-local or have documented inconsistencies;
see the inventory's known differences. This protocol does not mean that the
app-wide consolidation has been implemented or visually verified.

## Before changing an element

1. Identify the element's purpose, user-visible states, actions, and affected
   screens, even if it is currently used only once. Search the component
   inventory and source for existing implementations and call sites before
   creating a new one; the inventory is a starting point, not proof that all
   instances have been recorded.
2. Compare the actual elements and their relevant states, not just their
   names. Establish the applicable existing design from the protocols, feature
   documentation, shared implementation, and source: typography, sizes,
   spacing, shape, colors, icons, alignment, interactions, and responsive
   behavior. Check the current implementation when documentation and behavior
   disagree; do not silently select a conflicting design.
3. If an equivalent shared element exists, use it for the new or changed
   instance. If the matching element exists only locally, extract it into a
   reusable component or shared style and use it for both the existing and new
   instances. Include other equivalent instances that must stay in sync; do
   not leave a second copy solely because it is on another screen.
4. If no equivalent element exists, build the new one using the theme and
   applicable established patterns. Do not invent a separate visual language
   for a one-off element. Make it reusable when it represents a pattern that
   is repeated; a screen-local helper alone does not make it reusable across
   screens.
5. If reuse would change behavior or an intentional design, preserve the
   difference with a clear variant or keep the elements separate. Discuss a
   material behavior or design decision before implementing it. Converting
   equivalent instances to shared code is not permission to redesign unrelated
   elements or flows.
6. When changing a shared element, inspect all its existing call sites and
   identify which appearances and states will change. A change to a shared
   component must not silently break screens outside the immediate feature.

### Choosing the reference and resolving differences

- For a repeated element, use its existing shared implementation and
  documented variants as the starting point. For a sheet or dialog, apply its
  specific protocol as well. If the element is not yet shared, compare its
  existing uses and the applicable feature documentation before extracting it.
- If an existing implementation conflicts with a protocol, record the
  discrepancy; do not describe the implementation as compliant merely because
  it already exists. If resolving the discrepancy requires a material visual
  or behavioral decision, discuss it before changing the affected design.
- If two existing instances look different, determine whether the difference
  reflects a distinct role, context, or documented requirement. Preserve a
  justified difference as a variant; do not arbitrarily choose one version and
  make all others match. If the intended design is unclear, surface the
  alternatives and obtain a decision.
- When a requested change intentionally updates the standard appearance, make
  the agreed change at the shared source and check every affected use. Update
  the applicable protocol and inventory if they describe the previous design.
  Do not claim that a change in one screen reaches another unless both actually
  use the shared implementation or shared style.

### Reuse decision

| Situation | Required approach |
| --- | --- |
| A suitable shared element already exists | Use it; extend its explicit variants only when the existing API cannot express a necessary difference. |
| A matching element exists only inside another screen | Extract the common element or style, migrate the existing use and the new use, and check other equivalent uses. |
| Several copies of the same pattern exist | Consolidate the equivalent copies affected by the work into one implementation; preserve necessary variants and verify each migrated call site. |
| Only part of an element matches | Share that visual or behavioral primitive when it has a clear common role; keep the differing composition or feature logic separate. |
| No matching element exists | Use theme styles and applicable protocols; define a reusable element if the new pattern is repeated. |
| The match is uncertain or would change meaning | Compare roles and documented behavior; ask for a decision on material differences rather than forcing reuse. |

## Shared design and ownership

- Apply this standard to existing and new elements, not only to shared
  components. Use the active `AppTheme` color, text, and component styles and
  established app patterns. For the same element and role, keep typography,
  color, spacing, shape, icon size, alignment, and states consistent. The
  specific sheet and dialog protocols take precedence for those surfaces.
- Keep the presentation in one shared implementation where the pattern is the
  same. Prefer meaningful variants such as primary, secondary, destructive,
  compact, or selected over separate copied styles. Add only variants that
  have real uses; do not make a generic widget that hides important
  differences or requires unrelated controls to look alike.
- Let the caller own feature-specific data, selection, filtering, navigation,
  persistence, and callbacks. The shared element must expose the states and
  semantics its callers need, including disabled, loading, error, and
  destructive states where applicable. Do not turn an error into an empty or
  success state just to share a component.
- Preserve existing labels, app display names, icon-loading and fallback
  behavior, focus, keyboard handling, cancellation, confirmation, and data
  scope unless a change is explicitly agreed. Never show package identifiers
  as app names.
- Use the existing shared `FrostedSearchBar` for app-owned search fields.
  Parents remain responsible for placement, focus, filtering, loading, and
  keyboard behavior. Reuse other shared elements listed in the inventory when
  appropriate; do not duplicate them merely to adjust one screen.
- When a documented exception is necessary, describe its purpose and affected
  context in the relevant feature or component documentation. An exception is
  not permission to copy a shared element without explaining why reuse is
  unsuitable.

## Element families to compare

When these elements are affected, compare their other applicable uses before
choosing a shared widget, style, or token. This list guides discovery; it does
not claim that every family is already shared or that every member belongs in
one component.

| Family | What must remain consistent or be explicitly varied |
| --- | --- |
| Navigation and headers | Page titles, back and navigation controls, labels, actions, spacing and responsive placement; preserve routes and navigation behavior. |
| Sheet and dialog elements | Surface, heading hierarchy, icon, sections, actions, sizing, scrolling and safe areas; preserve each flow's dismissal and confirmation semantics. |
| Buttons and icon actions | Primary, secondary and destructive roles, size, shape, labels, disabled and busy states; preserve each action and its accessible name. |
| Text, icons and dividers | Theme typography and iconography, hierarchy, size, color, alignment and spacing; preserve meaning, scaling and readability. |
| App icons, rows and cards | Icon source and fallback, size, names, subtitles, spacing and selection affordances; preserve installed, unavailable and feature-specific states. |
| Search and input | Field styling, labels, focus, clear actions and keyboard layout; retain each field's filtering, validation and placement. |
| Sections, surfaces and metrics | Typography, padding, outlines, corners and hierarchy; distinguish navigable cards from informational ones. |
| Badges, chips, switches and selectors | Text, icon, color, selected and disabled states; preserve the distinct meaning of status, counts, filters, presets, settings and actions. |
| Empty, loading and error states | Clear message, icon, alignment and retry action where relevant; never present a failure as an empty result. |
| Guidance, progress and feedback | Instruction rows, banners, toasts, charts and progress indicators should use suitable patterns while retaining their meaning, timing, data and actions. |

Use the existing inventory to find current implementations and intentionally
different variants. This list is not exhaustive: the same discovery and design
rules apply to any other app-owned element. A shared visual primitive may be
appropriate even when complete rows or controls must remain separate.

## Detailed element checks

Apply the following checks to both existing and new elements. Use values from
the applicable shared implementation and design documentation rather than
inventing new per-screen numbers.

### Typography, icons, and layout

- Match the established text role and font, weight, size, line height, color,
  capitalization, and spacing. A title, subtitle, label, and helper message
  have different roles even when they appear in the same row.
- Match the icon's meaning, visual size, container, placement, and alignment
  for the same role. Preserve icon placeholders and loading behavior so
  content does not jump when an app icon arrives. Use feature-appropriate
  fallbacks when an app is missing or unavailable.
- Compare padding, gaps, corner radii, outlines, shadows, surface colors,
  alignment, and dimensions with the existing equivalent element. Use theme
  tokens and the established component, rather than copying its constants into
  another file. Do not assume that two visually different roles require the
  same measurements.
- Check composition as well as an individual control: a search field can be
  shared while the list fade, position, keyboard inset, and bottom action
  spacing are still different. Share a surrounding layout only when its
  behavior also fits.

### Inputs, actions, and selectable elements

- Check default, focused, pressed, selected, disabled, busy, and error states
  where applicable. Preserve clear, submit, retry, and keyboard actions, and
  make disabled controls visually and semantically distinguishable.
- Keep equivalent primary, secondary, and destructive actions consistent in
  shape, text hierarchy, spacing, and enabled states. Preserve action order,
  labels, scope, confirmation, and dismissal. Wrap actions when the available
  width or text scale requires it.
- Treat a status badge, a filter, a toggle, and a destructive action as
  different meanings even if all have a pill shape. Share their underlying
  styling only where suitable; expose the correct role, label, selected or
  toggled state, and tap behavior.
- Keep state ownership explicit. A reusable input or row must not unexpectedly
  reset a query, discard a selection, fire an action twice, change a disabled
  item, or alter data when it is dismissed.

### Sheets, feedback, and data-dependent content

- Follow the [bottom-sheet protocol](bottom-sheet-protocol.md) for sheet
  headings, sections, controls, complete-height limit, safe areas, and
  scrolling. Follow the [dialog protocol](dialog-design-protocol.md) for
  focused decisions and input. Do not convert one surface to the other solely
  to make sharing easier.
- Keep loading, no results, unavailable data, and failure distinct. A retry
  control must retry the correct operation, and failed or cancelled actions
  must not show success. Use existing feedback components where appropriate.
- Display app names instead of identifiers and preserve the source, loading
  order, missing-app state, and fallback rules for icons and names. Do not
  replace stored or cached data with a different source just to reuse a row.
- For lists and cards, preserve ordering, selection, counts, action scope, and
  scroll behavior. Reuse shared pieces without turning a non-interactive
  status into a control or making a nested action trigger its parent.
- Account for data changing while a screen or sheet is open: an item may
  become unavailable, an operation may still be running, or a displayed count
  may change. The element must reflect the caller's current state without
  silently discarding user input or reporting an unfinished action as done.

## Examples of applying the rule

- **A new app search:** use `FrostedSearchBar`; do not recreate its rounded
  field, blur, icons, or clear button. The caller still owns the query and
  filtering. If the surrounding floating-list layout is also equivalent to
  an existing local layout, extract that shared layout separately without
  changing either search's behavior.
- **A new sheet heading:** check the sheet protocol and existing sheet
  headings. If the matching heading is implemented locally, extract the
  common heading and use it in both places rather than copying its icon box,
  title, and spacing. A different sheet action or dismissal policy remains
  the responsibility of its flow.
- **A new app row:** check the existing icon and compact-row components before
  building another. Reuse a suitable row or extract the common portion, but
  preserve whether the row selects, opens details, removes an item, or is
  disabled, as well as its icon fallback and subtitle.
- **A new status pill:** reuse a matching badge presentation where its role
  fits, but do not treat an Activity event status as the same state as an
  app's Rules status merely because both are pill-shaped.

These are application examples, not a claim that every sheet heading, app row,
or badge is already shared.

## Known boundaries and unresolved decisions

- The [component inventory](ui-component-inventory.md) records current
  implementations and known discrepancies; it is source-based, not a complete
  visual or accessibility audit. Inspect the affected implementation and
  states before treating a pattern as the reference.
- Which local elements should become shared, and which of their differences
  should remain variants, must be determined for each affected pattern. This
  protocol does not decide a new appearance for an existing inconsistency.
  When that choice materially changes design or behavior, present the options
  and recommendation to the user and obtain a decision.
- Native launcher and system interfaces have different rendering boundaries.
  A shared Flutter implementation cannot guarantee changes propagate to those
  surfaces; check their separate documentation and implementation.

## Responsive and accessible behavior

- Accommodate phone and tablet widths, light and dark themes, long or
  localized labels, and enlarged text. Let content scroll and actions wrap
  when necessary; do not clip or shrink text to force a layout to fit.
- Keep controls reachable above safe areas and the keyboard. Preserve focus
  order, readable labels, usable touch targets, and screen-reader roles and
  selected/disabled states. Communicate status and destructive actions without
  relying on color alone.
- Respect reduced-motion behavior where the element animates. A decorative
  element must not appear interactive or obscure an interactive control.
- Flutter widgets cannot be directly reused by Android launcher widgets or
  system-owned interfaces. Follow the relevant native design and accessibility
  requirements and keep equivalent meaning consistent without promising
  pixel-identical rendering.

## Verification and maintenance

For each affected element and its call sites:

1. Verify the shared design across relevant screens and variants, including
   normal, selected, disabled, busy, empty, unavailable, and error states as
   applicable. Check that long names, icons and fallback content remain correct.
2. Exercise the original interactions, including keyboard, navigation,
   selection, confirmation, Back and cancellation where applicable. Confirm
   that a visual refactor has not changed data scope or side effects.
3. Check light and dark themes, relevant phone and tablet sizes, enlarged text,
   scrolling, and safe-area or keyboard insets. Review screen-reader semantics
   and focus; record any device or TalkBack checks not performed. Follow the
   specific sheet or dialog checklist for those surfaces.
4. Add or update focused tests for affected behavior and shared call sites,
   analyze changed Dart files, and follow the
   [test protocol](test-protocol.md). A full local suite requires the user's
   explicit permission for that run.
5. Update the [component inventory](ui-component-inventory.md) and relevant
   feature documentation when implementations or behavior change. Record
   necessary variants and known gaps instead of claiming complete coverage.

When handing off a change, identify the elements and screens updated, any
intentional differences or known unconverted uses, and the checks actually
performed. If a necessary shared migration cannot be completed, say which
instances remain separate and why rather than implying all instances are
synchronized.

### Representative regression scenarios

Select scenarios relevant to the changed element and verify their expected
outcomes; add feature-specific cases where needed:

| Scenario | Expected outcome |
| --- | --- |
| Add a new instance of a matching local element | Both the existing and new instances use the shared implementation and retain their intended appearance and actions. |
| Change a shared visual style | Every relevant call site receives the intended change; documented variants and unrelated behaviors remain intact. |
| Select an item, filter the list, and clear the filter | Existing selection and filtering behavior is preserved; an item does not become selected or unselected solely due to the visual refactor. |
| Confirm, cancel, press Back, or dismiss an overlay | Each path keeps its existing outcome; cancellation and dismissal do not perform a destructive or mutating action. |
| An action fails or is retried | The failure is visible, the correct operation can be retried where supported, and no success is reported prematurely. |
| A control is disabled or an action is already running | The affected action cannot be triggered when its feature disallows it; the state remains understandable. |
| Data changes while an element is visible | The UI reflects the updated state without inventing success, losing unrelated input, or exposing an app identifier. |
| Open on a narrow phone, tablet, or with enlarged text | Content and actions remain readable and reachable without layout overflow; use the relevant test-protocol sizes and scales. |
| Navigate with a screen reader or keyboard | The affected controls expose meaningful labels, roles, state and focus order; record when a real-device accessibility check has not been performed. |

This checklist is not exhaustive. Add cases when an affected element has
additional behavior or a new inconsistency is discovered.
