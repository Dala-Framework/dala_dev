# Design

## Context

See `proposal.md` for motivation. `AGENTS.md` defines a large set of public API seams (parsers, command builders, config/path resolvers, task render helpers) that exist specifically to support unit testing. The codebase already has 133 test files and established patterns for device-free testing: injectable `:exec`/`:devices` options, temp-dir fixtures, and pure-function seam tests. A seam audit against `AGENTS.md` shows most documented seams have direct tests, but a small set does not (for example `DalaDev.HotPush.push_changed_detailed/2`, `DalaDev.Config.load_dala_config_from/1`, `DalaDev.Paths.ios_sim_runtime_dir/1`, `DalaDev.Paths.project_uses_env_var_runtime?/1`, `DalaDev.Release.Script.release_device_sh/0`, `DalaDev.Tui.Devices.display_name/1`, and `DalaDev.Release.build_ipa/1` / `DalaDev.Discovery.IOS.Control` have thin or no direct coverage). Several implementation modules with deterministic logic (e.g. deploy helpers) also lack dedicated tests.

Constraints:
- New tests MUST run under `mix test --exclude integration` (no real devices/emulators).
- Existing public seam names must remain public (per `AGENTS.md`).
- No production behavior changes intended; test-hardening only.

## Goals / Non-Goals

**Goals:**
- Close direct unit-test gaps for documented public seams.
- Add deterministic unit coverage for uncovered pure-logic modules used by build/deploy/discovery/release flows.
- Use existing injectable-seam patterns so tests do not depend on external mobile tooling.
- Make gaps visible by tying work back to the `AGENTS.md` seam list.

**Non-Goals:**
- Raising a numeric coverage percentage or adding coverage tooling.
- Adding integration/device tests that require real hardware or emulators.
- Broad refactors of production modules unrelated to testability.
- Changing public API behavior or making documented seams private.

## Decisions

### 1. Audit against the AGENTS seam list first
Use `AGENTS.md` "Public API Seams" as the source of truth for required seam coverage, then inspect modules with no obvious test file for deterministic logic.
- **Why**: The seam list is an explicit project contract; it prevents guessing and catches regressions the maintainers already care about.
- **Alternative considered**: chase global coverage percentage. Rejected because no coverage tool/target is configured and percentage can incentivize low-value tests.

### 2. Prefer existing injectable seams over global mocking
Tests will use existing patterns (`opts[:exec]`, `opts[:devices]`, temp dirs, explicit path/config inputs like `__load_config_in__/1` / `load_dala_config_from/1`) and add only minimal seam injection where a module has no safe interception point.
- **Why**: Matches codebase conventions and keeps tests deterministic and local.
- **Alternative considered**: mocking `System.cmd`/`:os.cmd` globally. Rejected as brittle and risky in async tests.

### 3. Add command-construction tests for wrapper modules
For shell-wrapper modules (`DalaDev.Discovery.IOS.Control`, release build orchestration entry points), tests will focus on pure command/argument construction or injectable execution boundaries; where no seam exists, add a narrow test seam only if needed.
- **Why**: These modules are mostly side effects; the observable contract we can safely unit-test is command selection/inputs.
- **Alternative considered**: end-to-end release/build tests. Rejected (requires toolchains/devices and violates constraint).

### 4. Keep fixes out of scope unless required for testability
If a new test reveals a bug, record it; only include a production fix when the seam cannot be tested as documented without it, and keep the fix minimal/behavior-preserving.
- **Why**: The request is coverage hardening; mixing feature/bug changes increases risk.
- **Alternative considered**: fix all discovered bugs in this change. Rejected for scope control.

## Risks / Trade-offs

- [Risk] Tests overfit implementation details of command wrappers → Mitigation: assert documented command shape/critical args and observable outputs, not incidental formatting.
- [Risk] "Whole codebase" scope is large and can sprawl → Mitigation: prioritize documented AGENTS seams first, then deterministic modules with no tests; track by module group in tasks.
- [Risk] Some modules appear untested but are covered indirectly by differently named tests → Mitigation: verify gaps with function-level grep/read before adding duplicate tests.
- [Risk] Adding a seam for testability can accidentally change behavior → Mitigation: only add optional arguments/default-preserving seams and cover existing behavior in tests.

## Migration Plan

- No deployment or data migration. Changes are test-only (plus optional minimal testability seams).
- Rollback is a normal git revert of the test/seam commits.
- Verification: run `mix test --exclude integration` (and optionally targeted test files during development).

## Open Questions

<!-- None. Scope and constraints were clarified with the user (whole codebase, public seams + device-free integration gaps, no device/emulator tests, general hardening). -->
