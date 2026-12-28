# Proposal

## Why

The six guides in `guides/` total ~3,480 lines and have grown uneven in length and structure (`dala_commands.md` alone is ~1,100 lines), which makes them slow to scan and duplicates information already covered by README and task help. Condensing and standardizing them will make the docs easier to maintain and faster for developers/agents to use.

## What Changes

- Editorially condense all six guides (`architecture.md`, `beginner_guide.md`, `dala_commands.md`, `development_workflow.md`, `release_and_packaging.md`, `tui.md`) for clarity and brevity while preserving their technical meaning.
- Apply a consistent, lightweight structure across guides (clear purpose/overview, prerequisites where relevant, focused how-to/reference sections, troubleshooting/notes only where needed).
- Remove or collapse redundant command examples and repeated explanations; link to README or other guides instead of duplicating content.
- Keep command names, flags, file paths, and platform-specific behavior accurate; do not introduce product/behavior changes.
- Out of scope: new features, CLI/API behavior changes, and broad factual rewrites beyond small clarity fixes needed to keep condensed text correct.

## Capabilities

### New Capabilities

<!-- None. This is a docs-only editorial change with no spec-level behavior changes. -->

### Modified Capabilities

<!-- None. No existing spec requirements change. `skip_specs: true` is set in .openspec.yaml. -->

## Impact

- Affected docs: `guides/architecture.md`, `guides/beginner_guide.md`, `guides/dala_commands.md`, `guides/development_workflow.md`, `guides/release_and_packaging.md`, `guides/tui.md`.
- Possible small cross-links: `README.md` (only if needed for consistency; prefer leaving README unchanged).
- No code, runtime, API, dependency, or test behavior changes.
- Assumption (user confirmed scope = all 6 guides; details not specified): editorial restructuring only, preserving existing technical meaning; any obviously stale statements discovered during editing should be noted, not expanded into a separate content-update effort.
