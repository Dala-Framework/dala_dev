# Proposal

## Why

`dala_dev` exposes a large set of public API seams (parsers, command builders, config/path resolvers, and task render helpers) that are intended to stay testable without real devices, but coverage is uneven across the codebase. Several documented seams and pure-logic modules currently have no direct unit tests, which makes refactors risky and allows regressions to slip through the default `mix test --exclude integration` workflow.

## What Changes

- Audit the codebase against the public API seams documented in `AGENTS.md` and add missing direct unit tests for seams that currently have no coverage.
- Add unit tests for pure/device-independent logic in modules that currently lack tests (prioritizing parsers, command builders, config/path helpers, release helpers, and deploy helper modules with deterministic behavior).
- Close device-free coverage gaps where behavior is currently exercised only indirectly or only in integration-tagged tests, by adding unit tests that use injectable seams/mocks/fixtures.
- Keep all new tests compatible with the default device-free test run (`mix test --exclude integration`); do not add tests that require connected devices or emulators.
- No production behavior changes are intended; this is a test-hardening change. If a test exposes a real bug, the fix will be scoped and captured as a separate follow-up unless it is required to make the documented seam testable.

## Capabilities

### New Capabilities
- `unit-test-coverage`: Define the expected unit-test coverage contract for dala_dev public seams and device-independent logic, including seam-level regression tests and device-free execution constraints.

### Modified Capabilities
<!-- None. No existing spec-level requirements change. -->

## Impact

- Affected code (tests): `test/dala_dev/**`, `test/mix/tasks/**` (new/expanded unit tests).
- Affected code (only if needed for testability): small, behavior-preserving refactors to expose/inject seams in modules such as `DalaDev.HotPush`, `DalaDev.Config`, `DalaDev.Paths`, `DalaDev.Release.Script`, `DalaDev.Discovery.IOS.Control`, `DalaDev.Deploy.Beams`/`DalaDev.Deploy.Dist`, and Mix task modules with untested render/argument seams.
- APIs: no intended public API changes; existing public seams listed in `AGENTS.md` remain public.
- Dependencies/systems: no new runtime dependencies; tests must run without Android/iOS devices or emulators.
- Risk: low runtime risk (test-focused), moderate maintenance risk if tests overfit implementation details; mitigate by asserting documented seam contracts and observable outputs.
