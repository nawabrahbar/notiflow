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
