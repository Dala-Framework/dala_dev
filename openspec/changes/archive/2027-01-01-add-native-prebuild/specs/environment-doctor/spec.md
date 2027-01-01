# Spec Delta

## MODIFIED Requirements

### Requirement: Doctor reports native build readiness
Doctor SHALL check native-build prerequisites required by the selected platforms, including Android Gradle wrapper/SDK/JDK readiness, Android Rust static library and toolchain prerequisites (configured `dala_dir`, Rust Android targets, `cargo`, and Android NDK) when Android native builds are selected, and iOS build inputs (Xcode toolchain, iOS project scaffold/build script, and physical-device signing/profile configuration when a physical iOS build is selected). Each check SHALL be a structured diagnostic with stable identifier and remediation.

#### Scenario: Missing Android Rust build prerequisite is reported
- **WHEN** doctor evaluates Android native-build readiness and a required Dala Android Rust library or Rust/NDK prerequisite is missing
- **THEN** doctor reports an error diagnostic identifying the missing prerequisite and gives remediation that includes `mix dala.prebuild` as the canonical prebuild action (and any prerequisite configuration or manual build command needed)

#### Scenario: Physical iOS signing input is missing
- **WHEN** doctor evaluates a physical iOS native-build target and required signing or provisioning configuration is missing or invalid
- **THEN** doctor reports an error diagnostic naming the missing signing input and recommends the configuration or provisioning command to fix it

#### Scenario: Native readiness checks are scoped to selected platforms
- **WHEN** a user runs doctor or preflight for an Android-only native build
- **THEN** Android native-build readiness checks run and iOS-only native-build readiness checks are not reported as failures for that selection
