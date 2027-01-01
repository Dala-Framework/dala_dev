# Native Artifact Prebuild Specification

## Purpose

Provide an explicit, reusable prebuild step that prepares missing native build artifacts before native build workflows fail on them.

## Requirements

### Requirement: Prebuild command prepares missing supported native artifacts
The system SHALL provide a `mix dala.prebuild` command that checks for supported missing native build artifacts required by the selected target(s) and builds them when the required source and tool prerequisites are available.

#### Scenario: Missing Android Rust library is prebuilt
- **WHEN** a user runs `mix dala.prebuild` for an Android target and a required Dala Android Rust static library is missing but the configured Dala source and required Rust/Android build tools are available
- **THEN** the command builds the missing library and reports the artifact as built with a successful exit status

#### Scenario: Supported artifacts are already present
- **WHEN** a user runs `mix dala.prebuild` and all supported native artifacts required for the selected target(s) are already present
- **THEN** the command reports that no prebuild is needed and exits successfully without rebuilding those artifacts

### Requirement: Prebuild command reports actionable unbuildable artifact failures
When a supported native artifact is missing and cannot be prebuilt automatically, the prebuild command SHALL fail with an actionable diagnostic that names the missing artifact, the expected location, and the prerequisite or command needed to produce it.

#### Scenario: Missing prerequisite blocks prebuild
- **WHEN** a user runs `mix dala.prebuild` and a required native artifact is missing but a required tool or configured source path is unavailable
- **THEN** the command exits non-zero and reports the missing prerequisite and remediation without attempting an unsupported build

#### Scenario: Prebuild build step fails
- **WHEN** a user runs `mix dala.prebuild` and an automatic native artifact build command exits with an error
- **THEN** the command exits non-zero and reports the failing artifact build with the relevant error detail and remediation

### Requirement: Build and native deploy use the canonical prebuild step
When a native build or native deploy requires supported native artifacts, the system SHALL run the canonical prebuild step before failing the workflow on an auto-fixable missing-artifact condition.

#### Scenario: Native build prebuilds missing Android Rust library
- **WHEN** a user runs `mix dala.build` for Android and a required Dala Android Rust static library is missing but can be prebuilt
- **THEN** the build workflow prebuilds the missing library before the Android Gradle build and does not fail solely because the library was missing at preflight time

#### Scenario: Native deploy prebuilds missing supported artifact
- **WHEN** a user runs `mix dala.deploy --native` for a target that requires a missing but prebuildable supported native artifact
- **THEN** the deploy workflow runs the same prebuild step before native build and reports the build/deploy outcome using that prebuild result

### Requirement: Install runs native prebuild
The system SHALL run native prebuild during `mix dala.install` after project setup completes enough to evaluate configured native build inputs, and SHALL report the outcome.

#### Scenario: Install prebuilds missing supported artifact
- **WHEN** a user runs `mix dala.install` and a supported native artifact is missing but prebuildable for the configured project
- **THEN** install runs the prebuild step and reports the prepared artifact before completing

#### Scenario: Install warns when prebuild prerequisites are unavailable
- **WHEN** a user runs `mix dala.install` and a supported native artifact is missing but required prebuild prerequisites are unavailable
- **THEN** install reports an actionable warning with remediation and continues without failing the install

#### Scenario: Install fails when a prebuild build fails
- **WHEN** a user runs `mix dala.install` and a supported native artifact prebuild attempt fails after prerequisites were satisfied
- **THEN** install reports the prebuild failure with remediation and exits non-zero
