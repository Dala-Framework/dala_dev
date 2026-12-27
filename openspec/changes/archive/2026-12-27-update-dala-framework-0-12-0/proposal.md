# Proposal

## Why

The local Dala framework has advanced to 0.12.0 (`/Volumes/Manh500G1/Dala/dala` mix.exs/CHANGELOG, 2026-12-27), but `dala_dev` still describes Dala as v0.8.0 in agent guidance and examples. Updating these references keeps this tooling repo's guidance accurate for current Dala behavior and confirms no dala_dev code changes are needed for the 0.12.0 upgrade.

## What Changes

- Update `AGENTS.md` Dala framework context from v0.8.0 to v0.12.0, summarizing the relevant 0.9.0–0.12.0 changes that matter when working across the Dala/dala_dev/dala_new repos (protocol v4 native-rebuild requirement, `mix dala.deploy --native` alignment, DSL/renderer/ML/GPU evolution) based on Dala's changelog.
- Update stale version examples in `guides/tui.md` that show Dala `0.8.0`.
- Audit dala_dev code paths that interact with Dala apps (deploy/native flags, TUI remote RPC to `Dala.Test`/app version, generators) for 0.12.0 compatibility; record result. No code changes are planned unless the audit finds a concrete incompatibility.
- Keep existing unrelated in-progress worktree changes untouched.

## Capabilities

### New Capabilities

<!-- None. This change does not introduce a new spec-level capability. -->

### Modified Capabilities

<!-- None. No existing spec-level requirements change. This is a docs/compatibility-alignment change; `.openspec.yaml` sets `skip_specs: true`. -->

## Impact

- Affected docs: `AGENTS.md`, `guides/tui.md` (and only other docs found to contain stale Dala version claims).
- Affected code: none expected; audit covers `lib/mix/tasks/dala.deploy.ex`, `lib/dala_dev/tui/remote.ex`, `lib/mix/tasks/dala.gen.live_screen.ex`, and related Dala-facing references.
- APIs/dependencies/systems: no dependency or API changes in dala_dev; aligns guidance with Dala 0.12.0 (notably protocol v4 requires native runtime rebuild via `mix dala.deploy --native`, which dala_dev already supports).
- Risk: low, documentation-focused; main risk is stale/inaccurate guidance if version summary is not grounded in Dala changelog.
