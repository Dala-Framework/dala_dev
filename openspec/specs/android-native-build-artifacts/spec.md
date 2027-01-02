# Android Native Build Artifacts Specification

## Purpose

Defines reliable Android native build behavior for Dala projects when build orchestration and templates reference Dala Rust/NIF native artifacts.

## Requirements

### Requirement: Android native build uses current Dala Rust/NIF artifact layout
Android native build orchestration and templates for Dala projects SHALL reference the current Dala Rust/NIF artifact names, paths, and outputs required by the installed Dala native layout for the selected Android target.

#### Scenario: Android build references current Rust/NIF artifacts
- **WHEN** a user runs an Android native build for a Dala project whose Dala native artifacts are present in the current expected layout
- **THEN** the build resolves and packages the required Dala Rust/NIF artifacts without failing due to stale artifact names or paths

### Requirement: Missing required Android Rust/NIF artifact fails actionably
When a required Dala Android Rust/NIF artifact is missing or not produced at the expected location, the Android native build SHALL fail with an actionable error that identifies the missing artifact, the expected location or build output, and the selected Android target.

#### Scenario: Required Android native artifact is missing
- **WHEN** a required Dala Android Rust/NIF artifact is unavailable for the selected Android target during native build
- **THEN** the build exits with an error that names the missing artifact and expected location or output and does not report success
