# Design

## Context

See `proposal.md` (Why/What). The project is an Elixir Mix tool (`lib/dala_dev/`, `lib/mix/tasks/`) with ExCoveralls configured (`mix.exs`, `mix coveralls`). Current baseline: 49.0% overall line coverage (ExCoveralls, whole `lib/`, measured locally). The codebase has 151 lib modules and 139 test files; a name-based heuristic shows 73 lib modules without a direct same-name test file, with the largest gaps in Mix tasks and server/LiveView modules. Existing conventions (`AGENTS.md`, `unit-test-coverage` spec) require documented public seams to have direct tests and device-independent logic to be testable without real devices.

Constraints:
- Default unit tests must not require connected Android/iOS devices, emulators, or external mobile toolchains.
- Coverage target is overall >= 80% line coverage measured by ExCoveralls for the whole `lib/` scope (confirmed).
- No user-facing CLI behavior changes are intended; changes should preserve existing contracts.

## Goals / Non-Goals

**Goals:**
- Reach and be able to verify >= 80% overall ExCoveralls line coverage for `lib/`.
- Close coverage gaps primarily in deterministic, high-risk modules (public seams, parsers, command builders, config/path resolution, task orchestration paths).
- Add device-independent tests for Mix tasks and server modules by exercising existing pure/seam/render paths.

**Non-Goals:**
- Requiring real-device or emulator integration for the coverage target.
- Redesigning product/runtime behavior, CLI UX, or deployment workflows.
- Introducing coverage exclusions by default; any exclusion would need explicit justification (none planned).
- Chasing 100% coverage or testing opaque third-party/generated behavior.

## Decisions

1. **Use ExCoveralls overall line coverage as the acceptance metric.**
   - Rationale: It is already configured and matches the requested measurement. `mix coveralls` provides the overall percentage needed for the >= 80% gate.
   - Alternatives: `mix test --cover` (built-in, but not the project's configured reporting tool) or per-module minimums (clearer locally but not what was requested).

2. **Prioritize by coverage deficit and risk, then fill remaining gap.**
   - Rationale: The largest uncovered modules (0%/low% Mix tasks and server/LiveView paths) provide the fastest path from 49.0% to >= 80% while also protecting risky workflows.
   - Approach: use ExCoveralls module/line reports to select targets; start with deterministic public seams and task modules that already have test patterns, then cover server/live components through existing LiveView/unit test harnesses.
   - Alternatives: random/file-order test additions (inefficient, risks low-value tests).

3. **Test shell/tool integrations through seams, not real commands.**
   - Rationale: Matches the existing `unit-test-coverage` spec and AGENTS seam conventions (`opts[:exec]`, injectable command runners, pure builders/parsers).
   - Approach: for Mix tasks and deploy/discovery modules, assert command construction, parsing, error handling, and rendered output via fixtures/captured IO. Add a small pure seam only when a module cannot be exercised without invoking external tools.
   - Alternatives: broad mocking of system modules (brittle) or integration-tagged device tests (does not satisfy default suite constraint).

4. **Preserve behavior; refactor only for testability when necessary.**
   - Rationale: Coverage work should reduce regression risk, not create it.
   - Approach: prefer tests that describe current observable behavior. If extraction is needed, keep API/CLI behavior unchanged and follow existing public-seam naming/placement conventions.
   - Alternatives: behavior-changing rewrites to make tests easier (unnecessary risk).

## Risks / Trade-offs

- [Large surface area to 80%] → Prioritize highest uncovered-line modules first and re-measure with `mix coveralls` after each batch.
- [External-command-heavy modules are awkward to test] → Use existing injectable seams/fixtures; add minimal pure seams only where missing.
- [LiveView/server tests can be brittle] → Reuse existing server test patterns and assert stable rendered/behavioral contracts, not incidental markup.
- [Percentage target encourages low-value tests] → Keep the existing spec constraints: deterministic/high-risk paths, representative success/failure cases, no real-device dependency.

## Migration Plan

No deployment or runtime migration. Implementation (in a follow-up apply) will add/adjust tests and minimal testability seams, then verify with `mix test` and `mix coveralls` showing >= 80% overall line coverage. Rollback is reverting the test/seam changes.

## Open Questions

- None.
