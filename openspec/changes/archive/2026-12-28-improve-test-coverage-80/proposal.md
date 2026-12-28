# Proposal

## Why

Overall ExCoveralls line coverage is currently 49.0% (`mix coveralls`, whole `lib/`), leaving many modules and Mix task paths unguarded by regression tests. Raising overall coverage to at least 80% establishes a measurable quality baseline for the public seams and device-independent logic this project already treats as test contracts.

## What Changes

- Define an overall line-coverage target of **>= 80%** for the whole codebase (`lib/`, including `DalaDev.*` and `Mix.Tasks.*`) measured by ExCoveralls (`mix coveralls`).
- Add/expand unit tests for currently under-covered deterministic modules, prioritizing documented public seams and high-risk build/deploy/discovery/release/task workflows.
- Add tests for Mix tasks and modules that currently have little or no direct coverage by exercising pure/render/parse/command-building paths through injectable seams and fixtures (no real devices or external mobile toolchains).
- Where needed for testability, extract or expose small pure seams (following existing AGENTS.md seam conventions) without changing user-visible behavior.
- Add or document a coverage verification command/expectation so the >= 80% overall target can be checked consistently (ExCoveralls).

## Capabilities

### New Capabilities

- None.

### Modified Capabilities

- `unit-test-coverage`: Add an explicit overall ExCoveralls line-coverage threshold (>= 80% for the whole `lib/` scope) and the measurement/verification expectation, while preserving the existing seam-coverage and no-device unit-test requirements.

## Impact

- Affected code: `test/` (new/expanded ExUnit tests), selected `lib/dala_dev/**/*.ex` and `lib/mix/tasks/*.ex` modules with low/no coverage, and potentially `mix.exs`/coverage config only if needed to make measurement explicit.
- APIs/behavior: no intended user-facing CLI behavior changes; any refactors are limited to testability seams consistent with existing conventions.
- Dependencies/systems: uses existing ExCoveralls setup; test execution remains device-independent for the default (non-integration) suite.
- Verification: `mix test` and `mix coveralls` (or equivalent ExCoveralls report command) must show >= 80% overall line coverage.
