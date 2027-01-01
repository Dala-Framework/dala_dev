# Native Build Diagnostics Specification (Delta)

## ADDED Requirements

### Requirement: Native builds can run as a standalone command
The system SHALL provide a standalone native build command that builds requested native targets without deploying BEAMs. The command SHALL support the same platform selection and reporting modes as native deploy (`--android`, `--ios`, device/target selection where applicable, `--json`, `--quiet`, `--verbose`) and SHALL return structured per-target results.

#### Scenario: Standalone build reports per-target results
- **WHEN** a user runs the standalone native build command for one or more platforms
- **THEN** the command reports each requested target outcome with platform, target, status, stage, diagnostics, and log path, and exits non-zero when any target fails

#### Scenario: Standalone build JSON output is machine-readable
- **WHEN** a user runs the standalone native build command with `--json`
- **THEN** standard output is a single JSON document containing build results and diagnostics and no human progress text

### Requirement: Build artifact creation can run without device installation
The system SHALL allow native build artifact creation to complete without requiring a connected device when device installation is not requested. Device installation and device-side runtime provisioning SHALL be reported as separate stages from artifact compilation/signing.

#### Scenario: Android debug artifact builds without a connected device
- **WHEN** a user runs a standalone Android debug build and no Android device is selected for installation
- **THEN** the build completes after producing the debug APK artifact, does not fail solely because no device is connected, and reports the artifact result

#### Scenario: Requested device installation is reported separately
- **WHEN** a native build completes artifact creation and then a requested device install or runtime-provisioning step fails
- **THEN** the result reports artifact build success or completion as appropriate and reports the install/provisioning failure as a distinct failed stage with device and remediation details

## MODIFIED Requirements

### Requirement: Skips and install failures cannot masquerade as success
A native build SHALL not report overall success when an explicitly requested platform cannot be built. When device installation or device-side runtime provisioning is requested for a built artifact, the build SHALL not report overall success if that install/provisioning step fails for a targeted device.

#### Scenario: Explicit platform lacks its toolchain
- **WHEN** a user explicitly requests Android or iOS and that platform's toolchain is unavailable
- **THEN** the build reports an error for that platform with remediation and exits non-zero instead of skipping silently as success

#### Scenario: APK installation fails on a target device
- **WHEN** the APK builds but installation or runtime provisioning fails for one or more targeted Android devices during a build flow that requested device installation
- **THEN** the result reports an error for those devices with the failing stage and reason and does not report a successful build

#### Scenario: Build-only run has no install failure
- **WHEN** a user runs a build-only native build and artifact creation succeeds
- **THEN** the build reports success without attempting device installation or device runtime provisioning
