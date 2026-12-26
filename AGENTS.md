# Repository instructions

Document every new feature, feature update, and bug fix in `docs/`. Update the
relevant existing Markdown file, or create one when no suitable document exists.
Keep documentation aligned with the implemented behavior.
`APP_FEATURES.md` is the main documentation entry point. Keep its documentation
index linked to every Markdown file under `docs/`, including new files.

When creating or substantially revising Markdown documentation, follow
[`docs/documentation-protocol.md`](docs/documentation-protocol.md). Adapt the
protocol to the document's purpose; do not invent decisions or claim that all
possible scenarios have been covered.

Before changing the UI, read [`docs/ui-design-protocol.md`](docs/ui-design-protocol.md),
[`docs/ui-component-inventory.md`](docs/ui-component-inventory.md), and the
relevant feature and component design documentation.

For repeated equivalent UI elements, use one reusable component or template
across their applicable uses, not separate copies or decoration alone when the
whole control is shared. Preserve genuinely different roles and behaviors
with appropriate variants, and check every affected use.

For new or revised bottom sheets, compare the complete sheet against the
relevant reference, including its top handle, themed surface, and spacing
above the heading. Reuse shared elements and add a focused layout regression
test; do not omit the handle or let the heading touch the sheet's top edge.
Preserve the sheet's existing dismissal and pending-operation behavior.

For every UI change, perform the visual-consistency review and pre-install
gate in [`docs/ui-design-protocol.md`](docs/ui-design-protocol.md). Review
controls together in context, not only against their individual references.
Do not install a UI change on the phone if that review is incomplete or a
relevant inconsistency remains unresolved. Phone inspection still requires the
user's explicit permission.

Use app display names, never package identifiers, in user-facing app lists,
summaries, and dialogs.

Never use semicolons in user-facing app text, descriptions, messages, or
notifications. Rewrite the copy as clear sentences instead. Preserve
semicolons in technical syntax and compatibility data when needed.

When adding or changing locally stored user data or app settings, update and
verify Reset All as described in [`docs/reset-all-protocol.md`](docs/reset-all-protocol.md).

When changing app code, UI, or behavior, update affected tests and run the
targeted checks described in [`docs/test-protocol.md`](docs/test-protocol.md)
before finishing or preparing a commit. By default, test only the affected
page or feature and directly impacted shared logic. Before every full-suite
run or rerun, explain the specific reason targeted checks are insufficient,
identify the proposed suite, and ask for the user's permission. Wait for
explicit approval; permission to implement, build, install, or commit does not
authorize a full test run. Documentation-only changes do not require app tests.

## Coordinator and nested-session workflow

Before implementing a backlog item, discuss its intended behavior and scope
with the user and obtain confirmation. Selecting an item is not a substitute
for that discussion. For every ticket, independently assess the request,
discuss relevant alternatives and tradeoffs, and share a recommendation rather
than simply following the user's initial idea or asking them to choose.

The main session is the user's primary point of contact. It analyzes requests,
plans and distributes implementation work, reuses suitable available nested
sessions or creates them when needed, and monitors their progress. Assign clear
ownership of shared files and serialize builds and device operations to avoid
conflicting edits or artifacts. The coordinator must independently review
delegated changes and coordinate verification before reporting work complete.

Plan permission-sensitive steps as coordinator-owned work wherever possible.
Before attempting an action they anticipate requires approval, nested sessions
should send the coordinator the exact proposed action, its reason, and any
prerequisites. The coordinator requests the user's permission in the main
session through the applicable permission mechanism, executes only if allowed,
and returns the actual outcome, not merely an "approved" message.

While awaiting a result, nested sessions should continue independent work when
possible and otherwise remain waiting on that prerequisite. Track the assignment
as waiting or blocked, not complete. Resume the same session with its retained
context when the prerequisite is resolved; an idle session or ended turn does
not mean the assignment is finished.

These conventions do not transfer permissions or override runtime gates. If a
nested session unexpectedly encounters a permission gate or denial, do not
repeat the protected action in another session or change permission settings to
bypass it. Follow the runtime's approval instructions in the requesting session.
The app may end an unattended turn when approval is unavailable; the coordinator
cannot guarantee a continuously paused turn or an approval popup.

When asked for a commit message, provide a complete commit command on one line,
including for larger changes. When asked to write a commit message or command,
remind the user to consider whether the app version should be updated. Do not
change the version unless the user requests it.
Do not include a Copilot Co-authored-by trailer in commit messages or commands.

Never uninstall Notiflow from a device, including during installation or
updates. If an install would require uninstalling, stop and inform the user.
Before installing, verify that the exact APK contains the current requested
changes; build a fresh APK when needed. Never install an old or unverified build.
Always install a verified debuggable APK for phone testing so database access
and device tests are available.
After app changes, install the verified current build on the connected phone
and immediately launch it after a successful install, without uninstalling.
If subsequent device tests stop the app, launch it again afterward. If an
in-place update fails, stop and inform the user.

Installing and launching the app does not authorize phone inspection. Only
inspect the phone when the user explicitly asks. Do not automatically capture
screenshots or recordings, dump UI hierarchies, inspect screen contents, or
simulate taps, swipes, or typing for verification after a build or launch.
Otherwise, use targeted automated tests and build checks for verification.

When asked for manual test steps, identify the changes in the app version
installed on the device using available build and installation evidence.
Give UI navigation directions, the actions to perform, and the expected
behavior to validate for each relevant change. If the installed version or
its changes cannot be confirmed, state the uncertainty rather than guessing.
A request for steps alone does not authorize phone-screen inspection.

Use app display names, never package identifiers, in user-facing app lists,
summaries, and dialogs.
