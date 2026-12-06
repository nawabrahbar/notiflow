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

Use app display names, never package identifiers, in user-facing app lists,
summaries, and dialogs.

When adding or changing locally stored user data or app settings, update and
verify Reset All as described in [`docs/reset-all-protocol.md`](docs/reset-all-protocol.md).

When changing app code, UI, or behavior, update affected tests and run the
verification gates described in [`docs/test-protocol.md`](docs/test-protocol.md)
before finishing or preparing a commit.

Use app display names, never package identifiers, in user-facing app lists,
summaries, and dialogs.
