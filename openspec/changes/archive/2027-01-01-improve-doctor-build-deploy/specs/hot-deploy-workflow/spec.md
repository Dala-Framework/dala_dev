# Hot Deploy Workflow Specification (Delta)

## ADDED Requirements

### Requirement: Native deploy uses the standalone build workflow
When a deploy requests native build work, the system SHALL execute the same native build orchestration as the standalone native build command and then continue with device install, runtime provisioning, and BEAM deploy stages as requested. Build results SHALL be reported distinctly from deploy/install results.

#### Scenario: Native deploy reuses build results
- **WHEN** a user runs `mix dala.deploy --native`
- **THEN** the command reports the native build stage results and then reports device deploy/install outcomes separately, without duplicating build logic in a separate code path

#### Scenario: Build failure stops before BEAM deploy
- **WHEN** the native build stage fails during `mix dala.deploy --native`
- **THEN** the command reports the build failure diagnostics and does not report BEAM deploy success for targets whose required build did not complete

### Requirement: Deploy reports actionable preparation failures
The system SHALL report dependency-fetch or preparation failures as structured command errors with the failing command, exit status or error detail, and remediation, and SHALL not continue to compilation/build/deploy stages after that failure.

#### Scenario: Dependency fetch fails
- **WHEN** a native deploy needs dependency fetching and the dependency fetch command exits non-zero or cannot be executed
- **THEN** deploy reports a structured error identifying the dependency-fetch step and exits non-zero before compile or build stages

## MODIFIED Requirements

### Requirement: Deploy validates prerequisites before mutation
Deploy SHALL run the relevant preflight checks before native builds or device mutations and abort with actionable diagnostics when required tools, configuration, or toolchains are missing. Fast deploy preflight SHALL cover deploy prerequisites, and native deploy preflight SHALL cover native-build prerequisites for the requested platforms.

#### Scenario: Native deploy missing a build toolchain
- **WHEN** a developer starts `mix dala.deploy --native` while a required build prerequisite such as the Android SDK or Xcode is missing
- **THEN** deploy reports the failing preflight diagnostic with remediation and a pointer to `mix dala.doctor`, and does not start the native build or modify devices

#### Scenario: Fast deploy uses deploy-scoped preflight
- **WHEN** a developer starts a fast deploy without `--native`
- **THEN** deploy runs deploy-scoped preflight checks and does not require native-build-only toolchains that are unrelated to the deploy path

#### Scenario: Device deploy missing adb
- **WHEN** a developer starts an Android deploy while `adb` is unavailable
- **THEN** deploy reports the missing tool with installation guidance and exits non-zero before attempting any device operation

### Requirement: Deploy dry-run is side-effect free and complete
The system SHALL make `--dry-run` perform no dependency fetching, compilation, configuration writes, build commands, or device mutations, and SHALL display the resolved targets, skipped devices, native build plan, and beam flag plan.

#### Scenario: Dry run with native build
- **WHEN** a developer runs `mix dala.deploy --native --dry-run`
- **THEN** no dependency fetching, compilation, native build, or device command runs and the output shows which platform builds and targets would be used

#### Scenario: Dry run shows staged plan
- **WHEN** a developer runs a dry run for a native deploy
- **THEN** the output distinguishes build, install/provisioning, and BEAM deploy stages that would run for the selected targets

#### Scenario: Dry run with beam flags
- **WHEN** a developer runs a dry run with `--schedulers` or `--beam-flags`
- **THEN** the output shows the flags that would be saved and `dala.exs` is left unchanged

### Requirement: Deploy emits a structured JSON summary
When `--json` is used, deploy SHALL emit a single valid JSON document containing resolved targets, skipped targets, native build results, and per-device deploy results with status, stage, transport, error, remediation, and log paths, without human progress corrupting standard output.

#### Scenario: JSON summary with partial failure
- **WHEN** a deploy completes with at least one successful and one failed or skipped target under `--json`
- **THEN** standard output parses as a single JSON document containing both outcomes with failure details, and the process exits non-zero

#### Scenario: JSON summary includes build and deploy stages
- **WHEN** a native deploy runs under `--json`
- **THEN** the JSON document includes native build results separately from device deploy results

#### Scenario: JSON summary on success
- **WHEN** all targeted devices deploy successfully under `--json`
- **THEN** standard output parses as a single JSON document listing the deployed targets and the process exits zero
