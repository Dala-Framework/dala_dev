# Hot Deploy Workflow Specification

## Purpose

Make remote deploy and hot-update workflows understandable and safe by showing targets, progress, and actionable outcomes.

## Requirements

### Requirement: Deploy and hot-update targets are visible before execution
The system SHALL show the resolved device or node targets, including skipped or unavailable targets with their reasons, before performing a deploy or hot-update action.

#### Scenario: Multiple targets are available
- **WHEN** a developer starts a deploy or hot-update action and more than one usable target is available
- **THEN** the system shows the resolved target set and requires an explicit target choice or explicit all-target confirmation

#### Scenario: A single target is resolved
- **WHEN** only one target matches the request
- **THEN** the system shows the selected target before execution continues

#### Scenario: Unavailable target is listed as skipped
- **WHEN** a discovered device cannot be targeted, for example because Android USB debugging is unauthorized or the target app is missing
- **THEN** the system lists the device as skipped with the reason and remediation before continuing with usable targets

### Requirement: Deploy failures include recovery guidance
The system SHALL report each failed target's platform, failing stage, underlying error detail, and a concrete recovery action when a deploy or hot-update action fails.

#### Scenario: Target connection is lost during update
- **WHEN** a deploy or hot-update action fails due to an unreachable target or disconnected node
- **THEN** the system reports the failed target and suggests a recovery action such as reconnecting, redeploying, or retrying the update

#### Scenario: Native build or install fails
- **WHEN** a native build fails or an APK/app install fails for a target device
- **THEN** the system reports the affected platform or device, the failing stage, the underlying error excerpt, and remediation, does not continue with a misleading BEAM push for that failed target, and exits non-zero

#### Scenario: Required external tool is missing
- **WHEN** a deploy path requires an executable such as `adb`, `rsync`, `xcrun`, or `devicectl` that is unavailable
- **THEN** the system reports a structured error naming the missing tool and how to install or configure it instead of crashing

### Requirement: Hot-update results report changed modules and failures
The system SHALL report which modules were updated, which targets succeeded, and which targets failed during a hot update.

#### Scenario: Hot update succeeds
- **WHEN** a hot update completes successfully
- **THEN** the system reports the updated module count or module names and the targets that accepted the update

#### Scenario: Hot update partially fails
- **WHEN** a hot update fails for one or more targets
- **THEN** the system reports per-target failure details and preserves the successful target results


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

### Requirement: Deploy reports skipped and unavailable targets
The system SHALL not silently discard discovered but unusable targets; it SHALL list them with a reason and remediation while continuing to deploy to usable targets, and SHALL fail when no usable target remains.

#### Scenario: Unauthorized Android device is not silently dropped
- **WHEN** the only connected Android device is visible to adb but unauthorized
- **THEN** deploy reports the device as skipped with guidance to accept the USB debugging prompt and exits non-zero rather than reporting no devices found

#### Scenario: Missing app on a device is explained
- **WHEN** the target package is not installed on an Android device
- **THEN** the device failure states that the package is missing and recommends a native deploy instead of only a generic failure message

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

### Requirement: Deploy validates prerequisites before mutation
Deploy SHALL run the relevant preflight checks before native builds or device mutations and abort with actionable diagnostics when required tools, configuration, or toolchains are missing. Fast deploy preflight SHALL cover deploy prerequisites, and native deploy preflight SHALL cover native-build prerequisites for the requested platforms. When an explicit deploy preflight override flag is provided, deploy SHALL still run and report preflight diagnostics but SHALL continue past preflight errors; the override SHALL be visible in human and JSON output and SHALL NOT suppress the diagnostics.

#### Scenario: Native deploy missing a build toolchain
- **WHEN** a developer starts `mix dala.deploy --native` while a required build prerequisite such as the Android SDK or Xcode is missing
- **THEN** deploy reports the failing preflight diagnostic with remediation and a pointer to `mix dala.doctor`, and does not start the native build or modify devices

#### Scenario: Fast deploy uses deploy-scoped preflight
- **WHEN** a developer starts a fast deploy without `--native`
- **THEN** deploy runs deploy-scoped preflight checks and does not require native-build-only toolchains that are unrelated to the deploy path

#### Scenario: Device deploy missing adb
- **WHEN** a developer starts an Android deploy while `adb` is unavailable
- **THEN** deploy reports the missing tool with installation guidance and exits non-zero before attempting any device operation

#### Scenario: Explicit preflight override continues with diagnostics
- **WHEN** a developer starts deploy with the explicit preflight override flag and preflight reports one or more errors
- **THEN** deploy prints the preflight diagnostics with remediation, records that preflight was overridden, and continues to the requested build/deploy stages instead of aborting before mutation

#### Scenario: Override does not hide preflight diagnostics in JSON
- **WHEN** a developer runs deploy with `--json` and the explicit preflight override flag while preflight reports errors
- **THEN** the JSON summary includes the preflight diagnostics and an explicit override indicator, and the preflight errors alone do not make the command exit before the requested stages run
