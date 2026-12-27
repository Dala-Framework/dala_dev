# Tasks

## 1. Confirm Dala 0.12.0 baseline

- [x] 1.1 Confirm the local Dala framework target is 0.12.0 by checking `/Volumes/Manh500G1/Dala/dala/mix.exs` and `CHANGELOG.md` (`0.11.0`/`0.12.0` entries); record any 0.12.0-breaking/operational notes relevant to dala_dev (protocol v4 requires native rebuild via `mix dala.deploy --native`).
- [x] 1.2 Audit dala_dev Dala-facing code for 0.12.0 compatibility (`lib/mix/tasks/dala.deploy.ex` for `--native`, `lib/dala_dev/tui/remote.ex` for `Dala.Test`/version RPC, `lib/mix/tasks/dala.gen.live_screen.ex` for Dala APIs). Verify by noting any concrete incompatibility; if none, no code change is required.

## 2. Update dala_dev Dala version guidance

- [x] 2.1 Update `AGENTS.md` to reference Dala 0.12.0 (replace the stale v0.8.0 headline/context and "New in v0.8.0" framing) with a concise, changelog-grounded summary of relevant 0.9.0–0.12.0 changes for this repo (protocol v4/native rebuild, DSL/render/ML/GPU evolution as applicable). Verify with `rg -n "Dala v0\\.8\\.0|New in v0\\.8\\.0" AGENTS.md` returning no stale v0.8.0 framing.
- [x] 2.2 Update `guides/tui.md` sample output that shows Dala `0.8.0` to `0.12.0` (or clearly label as example) so docs match the target version. Verify with `rg -n "0\\.8\\.0" guides/tui.md` returning no unintended stale version strings.

## 3. Verify alignment

- [x] 3.1 Run a focused stale-reference check (`rg -n "Dala v0\\.8\\.0|\\bv0\\.8\\.0\\b" AGENTS.md guides/tui.md README.md guides`) and confirm remaining `0.8.0` mentions, if any, are unrelated historical/test fixture data outside the updated docs.
- [x] 3.2 If any code change was required by 1.2, run the smallest relevant tests for the touched area and confirm they pass; if no code changed, verify `git diff --name-only` shows only intended doc/openspec planning artifacts for this change.
