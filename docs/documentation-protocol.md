# Documentation protocol

Use this protocol when creating or substantially revising Markdown in this
repository. The goal is to make documents useful to someone who did not take
part in the discussion, especially when planning or implementing a feature.

## Principles

- Be thorough and specific about the document's actual scope. A feature plan
  needs more detail than a short README correction; mark irrelevant sections
  as not applicable rather than inventing content.
- Separate **agreed requirements**, **proposals**, **unresolved decisions** and
  **current implementation**. Never turn a suggestion into an approved
  requirement or claim proposed work has shipped.
- Capture known limitations, uncertainty, dependencies and contradictions.
  Update directly affected documentation when behavior changes; do not rewrite
  unrelated documents just to follow this protocol.
- Do not claim that a checklist covers every possible scenario. Actively look
  for missing cases, document known risks, and add cases when discovered.
- Keep secrets, private data and real message content out of documentation and
  examples. Do not promise security, compatibility or performance that has not
  been established.

## Feature document checklist

As applicable, document:

1. **Status and purpose:** problem, intended audience, goal, scope and explicit
   non-goals; current versus proposed behavior.
2. **Decisions:** confirmed choices, defaults, alternatives rejected, pending
   questions and who must decide them. Preserve meaningful context and reasons.
3. **Entry points and layout:** exact page, dialog, sheet, navigation and
   placement; phone/tablet and light/dark behavior where relevant.
4. **Controls and flow:** labels, inputs, defaults, disabled states, selection
   rules, actions, confirmations, cancellation, Back, loading, success and
   failure feedback; side effects and navigation after each action. Mark
   suggested wording and layouts as proposals.
5. **Data and invariants:** sources, output shape, identities, relationships,
   retention, persistence, lifecycle, migration, compatibility, privacy,
   security, permissions and external dependencies. Describe behavior when
   data is missing, old, partial, duplicated, conflicting or invalid.
6. **Interactions and risks:** effects on existing features, background work,
   concurrent changes, interrupted operations, performance, accessibility,
   localization and recovery. Identify which guarantees need verification.
7. **Implementation context:** relevant files, APIs and existing behavior,
   checked against the repository. Distinguish references from an approved
   implementation design.
8. **Verification:** concrete positive, negative, boundary, cancellation,
   failure, recovery and regression scenarios with inputs/actions and
   expected outcomes. Include platform, accessibility and device checks when
   relevant; clearly identify what has and has not been tested.
9. **Maintenance:** update status, links, version-specific assumptions,
   follow-up decisions and known limitations as the work evolves.

## Before considering the document ready

- Trace the primary journey and alternate paths from start to finish.
- Check destructive actions, repeated operations, empty states and changes
  happening while a flow is open.
- Check old/new format compatibility and failure handling when persistence,
  files or network are involved.
- Cross-check related documentation and existing code; list unresolved choices
  rather than silently filling them in. Ask the user when a decision materially
  changes behavior or scope.
- Record known scenarios explicitly, including ones that must **not** happen.
