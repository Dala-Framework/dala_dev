# Spec Delta

## MODIFIED Requirements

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
