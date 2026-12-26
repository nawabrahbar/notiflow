# UI design protocol

## Status and scope

This protocol guides changes to Notiflow's app-owned UI. It complements the
[UI element](ui-element-protocol.md), [dialog](dialog-design-protocol.md),
[bottom-sheet](bottom-sheet-protocol.md), and [test](test-protocol.md)
protocols. It is a standard for affected work,
not a claim that every existing screen already conforms.

## Before changing a screen

- Read the [UI element protocol](ui-element-protocol.md), the
  [component and screen inventory](ui-component-inventory.md), relevant
  feature documentation and UI protocols, then inspect the existing screen,
  related components and applicable design references.
- Follow the [animation protocol](animation-protocol.md) when adding or
  changing motion.
- Treat the current app theme and established component patterns as the
  implementation reference. The design-reference files provide visual context;
  do not introduce a separate palette when the app already has theme tokens.
- Identify related screens and states that should remain visually consistent.
  Follow the UI element protocol for every element, including one-off and
  screen-local elements. Reuse an equivalent shared component; when creating
  another instance of a matching local element, extract and use a shared
  implementation for both.
- Distinguish presentation from behavior. Matching another screen must not
  introduce misleading controls, change existing actions or alter data. Discuss
  material behavioral decisions before implementing them.

## Presentation and interaction

- Use themed light and dark surfaces, outlines, semantic colors and typography.
  Related cards and controls should share spacing, corner radii, icon sizing,
  text hierarchy and interaction affordances unless a documented difference is
  needed for their content or behavior.
- Show app display names, not package identifiers, in user-facing content.
  Explain empty, disabled, unavailable and error states without implying success.
- Do not use semicolons in app-owned user-facing text, descriptions, errors,
  toasts or notifications. Use clear sentences instead. Preserve technical
  syntax, user-provided content and compatibility data where needed.
- Keep actions and status understandable without color alone. Preserve
  meaningful labels, focus, semantics and usable tap targets.
- Use the shared `FrostedSearchBar` for app-owned search fields so their visual
  style stays consistent. The parent controls placement and retains each
  search's filtering, loading, and disabled behavior.
- Accommodate phone and tablet widths, long names and enlarged text. Prefer
  flexible layouts and scrolling over clipping, fixed heights or shrinking text.
- Preserve navigation, cancellation, confirmation and error handling when
  changing presentation. Apply the more specific dialog or sheet protocol to
  those surfaces.

## Visual consistency and pre-install gate

For every new or changed app-owned UI, review the affected screen or surface
as a composition, not just each component in isolation. An existing component
is not automatically a good reference: compare its size and role with its
surroundings and check the established theme and relevant protocol. A design
system should provide consistency without forcing different roles to look
identical or changing behavior.

Before installing a UI change on the phone:

1. **Compare in context.** Review the changed screen, sheet or dialog and its
   relevant states against related, equivalent controls and surfaces. Check
   visual hierarchy, typography, spacing, alignment, colors, shapes, outlines
   and overall density. Include adjacent controls and the complete row or
   panel; matching a field to a distant reference alone is insufficient.
2. **Check control proportions.** Compare fields with adjacent buttons for
   perceived height, vertical alignment, padding and visual weight. Keep
   touch targets usable; compact styling must not make an action difficult to
   tap. Allow differences when the controls have different roles or content,
   but do not leave an accidental mismatch.
3. **Check text and content.** Compare entered text, placeholders, labels,
   helper text and action text with the surrounding typography. Ensure
   essential labels and ordinary placeholders fit at the intended default
   viewport; check long content and enlarged text for clipping, overlap and
   loss of meaning. Use flexible layout, wrapping or scrolling where
   appropriate rather than disabling text scaling or forcing small text.
4. **Review realistic states.** Cover applicable light and dark themes, phone
   and tablet widths, enlarged text, keyboard/insets, empty and populated
   content, and focus, disabled and error states. Preserve existing actions,
   semantics and accessibility. Add focused regression tests for measurable
   layout and behavior, including the newly identified issue.
5. **Establish visual evidence.** Inspect an off-device rendered preview or
   test-generated image of the affected UI when available, alongside targeted
   layout tests and the implementation. A passing test, successful build, or
   reused component by itself does not establish visual consistency. Do not
   claim a visual review occurred if the rendered output could not be inspected.
6. **Resolve or stop.** Fix inconsistencies introduced or exposed by the
   change within its agreed scope, then repeat the relevant review. If the
   intended design needs a material decision, or adequate visual evidence is
   unavailable, report the blocker and obtain the necessary user input before
   installing. Do not install and rely on the phone to discover a known or
   unchecked issue.

Phone installation or launch does not authorize inspecting its screen,
capturing screenshots, dumping its UI or simulating interaction. Phone
inspection requires explicit user permission as described in `AGENTS.md`;
use off-device evidence where possible. These checks reduce risk but cannot
guarantee every visual issue is caught.

## Verification and maintenance

- Update affected feature documentation and tests with the implementation.
  Follow [test protocol](test-protocol.md), including its targeted-test and
  full-suite permission rules.
- Check relevant light and dark themes, phone and tablet sizes, enlarged text,
  long labels, empty and unavailable states, and the interactions touched by
  the change. Compare related components when visual consistency is the goal.
- Report the checks actually performed and any remaining device or accessibility
  verification. Automated tests and installation alone do not establish that
  every layout or interaction works.
- Update this protocol when an agreed, reusable design requirement changes.
