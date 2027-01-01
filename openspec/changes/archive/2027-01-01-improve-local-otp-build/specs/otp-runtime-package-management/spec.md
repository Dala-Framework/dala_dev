# Spec Delta

## MODIFIED Requirements

### Requirement: User can build and package an OTP runtime from local source
The system SHALL provide an explicit command-line workflow to build and package a mobile OTP runtime from a user-provided OTP source for a selected supported target (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`). The workflow MUST perform end-to-end build/package steps from source for the selected target, perform prerequisite checks before build execution, and report clear progress and failure details. By default a successful result MUST be stored in the target's normal Dala OTP cache location. When the user explicitly disables cache installation, the workflow MUST skip cache extraction/install and still report the built tarball output.

#### Scenario: Self-build packages a supported target
- **WHEN** a user runs the OTP runtime build workflow for a supported target with a valid OTP source and required build prerequisites
- **THEN** the system builds/packages the runtime for that target, stores it in the normal cache location, and reports success with the target and cache path

#### Scenario: Android and iOS simulator builds are end-to-end from source
- **WHEN** a user runs the OTP runtime build workflow for `android-arm64`, `android-arm32`, or `ios-sim` with a valid OTP source and required build prerequisites
- **THEN** the system performs the target cross-compile/build and packaging steps from source instead of requiring a prebuilt release directory to exist

#### Scenario: Build refreshes target outputs
- **WHEN** a user runs the OTP runtime build workflow for a supported target and previous build outputs exist for that target
- **THEN** the system performs a fresh build/package run for that target and does not report success based only on stale prebuilt outputs

#### Scenario: Cache installation can be disabled
- **WHEN** a user runs the OTP runtime build workflow with cache installation disabled
- **THEN** the system builds/packages the runtime tarball, skips extracting/installing it into the target's normal Dala OTP cache location, and reports the built tarball path

#### Scenario: Missing prerequisites are reported before or during build
- **WHEN** a user runs the OTP runtime build workflow and required source, tools, or target prerequisites are missing
- **THEN** the system fails with an actionable error that names the missing prerequisite and how to provide or fix it

#### Scenario: Build failure is actionable
- **WHEN** the OTP runtime build workflow starts but the build/package step fails
- **THEN** the system reports an actionable error that identifies the target and includes the build failure detail
