# Spec Delta

## ADDED Requirements

### Requirement: Local OTP build scripts are distributed and discoverable
The system SHALL distribute the release scripts required by local OTP runtime build/package workflows with `dala_dev`, and the local build workflow MUST be able to locate those scripts when `dala_dev` is used as a dependency in another Mix project. Explicit script-directory overrides MUST continue to take precedence.

#### Scenario: Build workflow resolves packaged scripts from a dependency project
- **WHEN** a user runs the OTP runtime build workflow for a supported target from a Mix project that depends on `dala_dev` and does not provide `--scripts-dir`
- **THEN** the system locates the distributed `dala_dev` release scripts and proceeds with the normal prerequisite checks/build flow instead of failing with a missing-scripts error

#### Scenario: Explicit scripts directory override wins
- **WHEN** a user runs the OTP runtime build workflow with an explicit scripts directory
- **THEN** the system uses the explicitly provided scripts directory before attempting packaged or checkout-location discovery

#### Scenario: Source checkout fallback remains supported
- **WHEN** a user runs the OTP runtime build workflow from a `dala_dev` source checkout without an explicit scripts directory
- **THEN** the system locates the release scripts from the checkout and proceeds with the normal build flow
