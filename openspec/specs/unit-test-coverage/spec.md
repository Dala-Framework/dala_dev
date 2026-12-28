# Unit Test Coverage Specification

## Purpose

Define the contract for dala_dev's automated tests so public seams and device-independent logic remain regression-tested without requiring real devices.

## Requirements

### Requirement: Documented public seams have direct unit coverage
The project SHALL provide direct automated unit tests for every public API seam documented in `AGENTS.md`, including seams that parse output, build commands, resolve configuration, or render task output.

#### Scenario: Undocumented-gap seam is audited
- **WHEN** a documented public seam has no direct unit test
- **THEN** the change adds a direct unit test that exercises that seam's documented contract

#### Scenario: Seam contract is regression-tested
- **WHEN** a documented public seam is covered by the test suite
- **THEN** the tests assert its observable outputs and error behavior for representative valid and invalid inputs

### Requirement: Device-independent logic is testable without devices
The project SHALL keep tests for parsers, command builders, configuration/path resolvers, and other device-independent logic runnable without connected Android or iOS devices.

#### Scenario: Default unit test run excludes device integration
- **WHEN** the test suite is run with integration tests excluded
- **THEN** the new tests execute without requiring real devices, emulators, or external mobile toolchains

#### Scenario: External command behavior is isolated
- **WHEN** a unit test covers logic that would normally invoke external device tooling
- **THEN** the test uses injectable seams, fixtures, or in-process doubles instead of invoking real device commands

### Requirement: Coverage gaps prioritize deterministic high-risk modules
The project SHALL add unit tests for modules with deterministic logic that currently lack direct coverage, prioritizing public helpers used by build, deploy, discovery, release, and task workflows.

#### Scenario: Untested deterministic module is selected
- **WHEN** a module contains deterministic public or seam-level logic and has no direct test coverage
- **THEN** the change adds unit tests covering its primary success path and at least one failure or edge case

#### Scenario: Existing behavior is preserved
- **WHEN** new tests are added for previously uncovered logic
- **THEN** the tests describe current documented behavior and do not require unrelated production behavior changes

### Requirement: Overall line coverage meets minimum threshold
The project SHALL maintain at least 80% overall line coverage for the whole `lib/` codebase (including `DalaDev.*` and `Mix.Tasks.*`) as measured by ExCoveralls.

#### Scenario: Coverage report meets threshold
- **WHEN** the maintainer runs the ExCoveralls coverage report for the project
- **THEN** the reported overall line coverage is at least 80%

#### Scenario: Coverage measurement remains device-independent
- **WHEN** overall coverage is measured using the default automated test suite
- **THEN** the measurement does not require connected real devices, emulators, or external mobile toolchains
