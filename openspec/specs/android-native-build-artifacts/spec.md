# Android Native Build Artifacts Specification

## Purpose

Defines reliable Android native build behavior for Dala projects when build orchestration and templates reference Dala Rust/NIF native artifacts.

## Requirements

### Requirement: Android native build uses current Dala Rust/NIF artifact layout
Android native build orchestration and templates for Dala projects SHALL reference the current Dala Rust/NIF artifact names, paths, and outputs required by the installed Dala native layout for each selected Android ABI (`arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86`). Orchestration SHALL build, prebuild, provision, and package only the selected ABIs for the resolved build environment.

#### Scenario: Android build references current Rust/NIF artifacts
- **WHEN** a user runs an Android native build for a Dala project whose Dala native artifacts are present in the current expected layout
- **THEN** the build resolves and packages the required Dala Rust/NIF artifacts without failing due to stale artifact names or paths

#### Scenario: Emulator x86_64 build uses only x86_64 ABI artifacts
- **WHEN** an Android build is resolved for `android-emulator` with ABI `x86_64`
- **THEN** prebuild/build/provision steps use only x86_64 Rust targets and OTP/runtime inputs and do not require arm64-v8a or armeabi-v7a artifacts

### Requirement: Missing required Android Rust/NIF artifact fails actionably
When a required Dala Android Rust/NIF artifact or ABI prerequisite is missing or not produced at the expected location for a selected ABI, the Android native build SHALL fail with an actionable error that identifies the missing artifact/prerequisite, the expected location or build output, and the selected Android ABI/environment.

#### Scenario: Required Android native artifact is missing
- **WHEN** a required Dala Android Rust/NIF artifact is unavailable for the selected Android target during native build
- **THEN** the build exits with an error that names the missing artifact and expected location or output and does not report success

#### Scenario: Unselected ABI runtime is not required
- **WHEN** an Android build selects only `arm64-v8a`
- **THEN** missing `armeabi-v7a`, `x86_64`, or `x86` OTP runtimes or JNI artifacts do not fail the build
