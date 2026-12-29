# Animation protocol

## Status and scope

This protocol guides new and changed app-owned animations. It complements
the [UI design protocol](ui-design-protocol.md),
[UI element protocol](ui-element-protocol.md), and
[test protocol](test-protocol.md). Existing animations have not all been
reviewed against it. The current app UI and theme are the design reference;
older design images may not reflect the current implementation.

## Design and behavior

- Give motion a purpose: communicate a change or add a restrained moment of
  delight without delaying interaction or obscuring content.
- Prefer brief, naturally eased transitions. Choose duration for the effect
  rather than applying one number universally. Avoid unnecessary continuous
  motion, flashing, and animations that replay on unrelated rebuilds.
- Respect the platform's reduced-motion or disabled-animation preference:
  show the meaningful final state immediately and omit decorative movement.
- Keep loading, unavailable, and error states distinct from real data. A
  visual count animation must not change the underlying value, navigation, or
  screen-reader meaning; expose the actual value rather than intermediate
  animated numbers to accessibility services.
- Stop or settle decorative work when it is not visible, and dispose of
  controllers. Avoid unnecessary rendering or battery use.
- Use existing theme tokens and layouts; test legibility in light and dark
  modes, on phone and tablet, and with enlarged text.

## Appearance animation setting

The **Animations** switch defaults to On, applies immediately, persists across
restarts, and returns to On with Reset All. When Off, it skips the covered
presentation animations: Dashboard staggered card cascade, rolling odometer
Dashboard and Weekly Insights counts, chart and bar entrances, tactile
press-down scale feedback (`TactilePress` across buttons, cards, sheets, and
dialogs), the Dashboard greeting,
Insights and Digest summary icons, Digest title transitions, Quick Mute's
fluid morph, sanctuary breathing icon aura and progress easing, `StitchSwitch`
thumb spring, `MainNavigationShell` tab crossfade and phone navigation
selection highlight and icon/label colors, `AppPageRoute` shared-axis
transitions, `AppHeroIcon` app-icon Hero flights, Schedule Editor's conditional
form sizing and 24-hour active-window preview bar, App Details' shield status
badge morph and rule card press/toggle/removal transitions, Settings' tablet
split-view detail crossfade and Hub tile press feedback, Activity's filtered list
crossfade, capped first-load row cascade, record/Digest card press feedback, and
grouped-event/Digest expand-collapse transitions, Add Apps/Bulk Apply's selection
checkmark scale and Bulk Apply's selected-count transitions, `FrostedSearchBar`'s
focus border and clear-button transitions, `AppConfirmationDialog` and
`RateAppDialog`'s scale/fade entrance and action press feedback,
`PermissionScreen`'s OEM accordion sizing and action press feedback, the Rules/History
selector, Apps floating-action repositioning and navigation entry/exit, Activity
History's Manage apps entry/exit, the shared Activity and VIP People search capsule and icon transition,
and the Activity filter/clear-icon transition.
Final values and states must remain visible.

**Exception for current and future features:** The switch must not disable
loading indicators or functional progress and countdown updates. For example,
loading spinners and time-dependent progress continue working; an animated
chart or metric entrance is presentation motion and can be skipped. Timed
actions, including toast dismissal and Undo, must retain their normal timing.
Do not mute a whole animation subtree if doing so would freeze these behaviors.
The platform's accessibility and reduced-motion preferences remain separate
and must still be respected.

## Verification and maintenance

Test initial, changed, interrupted and unavailable states where applicable,
including reduced motion, accessibility semantics and repeated navigation.
For the switch, verify both its presentation-motion scope and the
loading, progress, countdown and timed-action exceptions when it is Off.
Use focused tests and device checks under the test protocol; record limitations
instead of claiming comprehensive accessibility or performance coverage.
Document feature-specific motion and timings in the relevant feature document.

## References

- [Material Design: duration and easing](https://m1.material.io/motion/duration-easing.html)
- [Flutter: disableAnimations](https://api.flutter.dev/flutter/widgets/MediaQueryData/disableAnimations.html)
- [W3C: animation from interactions](https://www.w3.org/WAI/WCAG22/Understanding/animation-from-interactions.html)
