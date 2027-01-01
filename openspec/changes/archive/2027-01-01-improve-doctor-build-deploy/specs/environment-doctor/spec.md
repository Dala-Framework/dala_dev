# Environment Doctor Specification (Delta)

## ADDED Requirements

### Requirement: Doctor reports native build readiness
Doctor SHALL check native-build prerequisites required by the selected platforms, including Android Gradle wrapper/SDK/JDK readiness, Android Rust static library and toolchain prerequisites (configured `dala_dir`, Rust Android targets, `cargo`, and Android NDK) when Android native builds are selected, and iOS build inputs (Xcode toolchain, iOS project scaffold/build script, and physical-device signing/profile configuration when a physical iOS build is selected). Each check SHALL be a structured diagnostic with stable identifier and remediation.

#### Scenario: Missing Android Rust build prerequisite is reported
- **WHEN** doctor evaluates Android native-build readiness and a required Dala Android Rust library or Rust/NDK prerequisite is missing
- **THEN** doctor reports an error diagnostic identifying the missing prerequisite and gives remediation that includes the command or configuration needed to provide it

#### Scenario: Physical iOS signing input is missing
- **WHEN** doctor evaluates a physical iOS native-build target and required signing or provisioning configuration is missing or invalid
- **THEN** doctor reports an error diagnostic naming the missing signing input and recommends the configuration or provisioning command to fix it

#### Scenario: Native readiness checks are scoped to selected platforms
- **WHEN** a user runs doctor or preflight for an Android-only native build
- **THEN** Android native-build readiness checks run and iOS-only native-build readiness checks are not reported as failures for that selection

## MODIFIED Requirements

### Requirement: Doctor checks are reusable as preflight diagnostics
Build, deploy, and connect SHALL run the relevant doctor checks before starting long or device-mutating work and abort with the same structured identifiers and remediation when required checks fail. Build preflight SHALL validate native-build prerequisites for the requested native targets. Fast deploy preflight SHALL validate deploy/device prerequisites without requiring native-build-only toolchains, while native deploy preflight SHALL validate the native-build prerequisites for requested platforms.

#### Scenario: Native build stops before running Gradle or Xcode
- **WHEN** a user starts a native build while a required native-build prerequisite is missing
- **THEN** the command reports the failing preflight diagnostic with remediation, does not start the native build or device mutations, and exits non-zero

#### Scenario: Fast deploy does not require native-build-only toolchains
- **WHEN** a user runs a fast deploy without `--native` and native-build-only toolchains are unavailable
- **THEN** deploy preflight does not fail solely because of those native-build-only prerequisites and continues with deploy prerequisite checks

#### Scenario: Native deploy runs native-build preflight
- **WHEN** a user runs `mix dala.deploy --native` for a selected platform
- **THEN** deploy runs the native-build preflight checks for that platform before fetching dependencies, building, or mutating devices and aborts on error diagnostics

#### Scenario: Connect stops before restarting devices
- **WHEN** a user starts connect while a required prerequisite such as `adb` or `xcrun` is missing
- **THEN** the command reports the preflight failure with remediation before modifying any device state and exits non-zero
