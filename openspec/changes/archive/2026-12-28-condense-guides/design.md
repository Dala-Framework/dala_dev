# Design

## Context

`guides/` contains 6 Markdown guides (~3,480 lines total). They overlap with each other and with `README.md` (command overview, setup, workflows), and their structures differ. The largest files are `dala_commands.md` (~1,100 lines) and `architecture.md` (~813 lines). See proposal.md for motivation and scope.

Constraints:
- Scope is all 6 guides; editorial condense/restructure only (user confirmed scope; details assumed).
- Preserve technical meaning, command names/flags, and platform-specific notes.
- No code/runtime/API/spec behavior changes; `skip_specs: true`.

## Goals / Non-Goals

**Goals:**
- Make each guide scannable: clear purpose, predictable sections, short paragraphs, tables/bullets where they help.
- Reduce duplication by making README/task help the source of truth for exhaustive command lists and keeping guides focused on intent and workflow.
- Keep enough concrete examples for common tasks (deploy, connect, watch, release, debug).

**Non-Goals:**
- Rewriting product behavior, adding new guides, or changing CLI semantics.
- Full factual audit of every command/example against current implementation (only obvious clarity/correctness fixes encountered while condensing).
- Restructuring `docs/` or `README.md` beyond optional cross-link consistency.

## Decisions

### 1. Use guide-type structures (not one rigid template)
- **Decision:** Standardize by guide type:
  - `beginner_guide.md`: Purpose → Prerequisites → Setup/First run → Next steps.
  - `development_workflow.md`: Purpose → Prerequisites → Common workflows (run/update/debug) → Troubleshooting pointers.
  - `release_and_packaging.md`: Purpose → Prerequisites → Build/package/publish per platform → Common issues.
  - `dala_commands.md`: Purpose → compact command index grouped by workflow (core/device/dev/release/utilities), each entry with one-line purpose + key flags/example + "see `mix help <task>`".
  - `architecture.md`: Purpose → system map → key layers/data flows → key modules/seams → gotchas/pointers (link AGENTS/build_release for deep operational detail).
  - `tui.md`: Purpose → quick start → keybindings → panels/features → pointers.
- **Why:** Guides serve different readers; a shared skeleton improves consistency while avoiding forced sections.
- **Alternatives:** One identical template for all guides (rejected: makes reference/architecture docs awkward). Leave structures as-is (rejected: doesn't solve the request).

### 2. Make `dala_commands.md` an index, not a manual
- **Decision:** Collapse per-command long-form prose into a scannable table/index with the minimum useful context; keep only representative examples.
- **Why:** It is the biggest source of bloat and duplicates `README.md`/`mix help`.
- **Alternatives:** Keep full per-command sections but edit wording (rejected: remains long/duplicative).

### 3. Deduplicate by linking
- **Decision:** Replace repeated setup/command explanations with links to the canonical guide/README section (e.g., beginner links to install/doctor; workflow links to commands guide; architecture links to AGENTS/build_release).
- **Why:** Shorter docs and a single place to update.
- **Alternatives:** Keep each guide self-contained (rejected: conflicts with "shorter").

### 4. Preserve accuracy with lightweight verification
- **Decision:** While condensing, keep command/task names and flags aligned with existing guide/README wording; when trimming examples, prefer fewer verified examples over many variants.
- **Why:** Prevents editorial cleanup from introducing wrong commands.
- **Alternatives:** No verification pass (riskier). Full command audit (out of scope).

## Risks / Trade-offs

- [Over-condensing removes useful detail] → Keep "quick start" + one representative example per common workflow; retain platform gotchas that affect usage.
- [Links increase navigation hops] → Link only to stable local docs/sections; keep each guide usable on its own for its main task.
- [Hidden stale content survives] → Record obvious stale/unclear spots encountered during implementation as follow-up notes; do not broaden scope.
- [Inconsistent terminology across guides] → Use consistent names (`dala_dev`, `mix dala.*`, device/simulator/emulator terms) during editing.

## Migration Plan

- Docs-only change; apply by editing the six guide files in place.
- Rollback: revert the guide edits (single commit/change).
- No deployment, migration, or runtime verification required; review with Markdown/read-through and existing doc references.

## Open Questions

- None blocking. (Assumption: no sections must be preserved verbatim; editorial-only updates unless an obvious correctness fix is required.)
