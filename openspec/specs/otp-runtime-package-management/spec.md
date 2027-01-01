# otp-runtime-package-management Specification

## Purpose

Provide an explicit, user-facing workflow for managing prebuilt, imported, and locally built mobile OTP runtime packages and their cache entries across supported Dala targets.

## Requirements

### Requirement: OTP runtime package status is inspectable per target
The system SHALL provide a command-line workflow that reports OTP runtime package status for supported mobile targets (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`). The status MUST identify each target's cache location and whether a usable runtime package is present, missing, or invalid. For Android targets, usable means required ERTS helpers (`erl_child_setup`, `epmd`, `inet_gethost`) also satisfy 16 KB ELF load-segment alignment.

#### Scenario: User inspects all OTP runtime targets
- **WHEN** a user runs the OTP runtime package status workflow without selecting a target
- **THEN** the system shows each supported target with its cache location and a usable/missing/invalid status

#### Scenario: User inspects a specific target
- **WHEN** a user runs the OTP runtime package status workflow for a supported target
- **THEN** the system shows that target's cache location and whether its cached runtime package is usable, missing, or invalid

#### Scenario: Android runtime with misaligned ERTS helpers is reported invalid
- **WHEN** a cached Android OTP runtime contains required ERTS helper executables that do not satisfy 16 KB ELF load-segment alignment
- **THEN** the status workflow reports that target as invalid and identifies the 16 KB alignment failure as the reason

### Requirement: User can import a local OTP runtime tarball into cache
The system SHALL provide a command-line workflow to import a user-supplied local OTP runtime tarball for a selected supported target into that target's normal Dala OTP cache location. The import MUST validate that the tarball produces a usable runtime for the selected target before accepting it. For Android targets, import validation MUST also reject runtimes whose required ERTS helpers are not 16 KB ELF load-segment aligned.

#### Scenario: Valid local tarball is imported
- **WHEN** a user imports a local tarball for a supported target and the tarball contains a usable runtime for that target
- **THEN** the system stores the runtime in the target's normal cache location and reports the imported target and cache path

#### Scenario: Invalid local tarball is rejected
- **WHEN** a user imports a local tarball that is missing, unreadable, or does not produce a usable runtime for the selected target
- **THEN** the system rejects the import, leaves no broken runtime cache entry in place, and reports an actionable error describing the validation failure

#### Scenario: Android tarball with misaligned ERTS helpers is rejected
- **WHEN** a user imports an Android OTP runtime tarball whose required ERTS helper executables are not 16 KB ELF load-segment aligned
- **THEN** the system rejects the import, leaves no broken runtime cache entry in place, and reports an actionable 16 KB alignment validation failure

### Requirement: User can provision with an explicit local tarball source
The system SHALL allow users to provide a local OTP runtime tarball or tarball directory explicitly during OTP provisioning workflows (including install/deploy paths that provision OTP runtimes), without requiring environment variables. Existing environment-variable local-source controls MUST continue to work.

#### Scenario: Explicit local source is used during provisioning
- **WHEN** a user provisions an OTP runtime for a supported target and specifies an explicit local tarball or local tarball directory
- **THEN** the system uses that local source before attempting remote download for that provisioning run

#### Scenario: Existing environment-variable source remains supported
- **WHEN** a user provisions an OTP runtime with a local tarball source configured via existing supported environment variables and no explicit local source argument
- **THEN** the system uses the configured environment-variable source as it does today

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

### Requirement: User can clear OTP runtime cache entries by target
The system SHALL provide a command-line workflow to clear cached OTP runtime package entries for a selected supported target or for all supported OTP runtime targets. Clearing MUST NOT remove unrelated non-OTP Dala cache entries unless the user explicitly requests those entries through their existing controls.

#### Scenario: Selected OTP target cache is cleared
- **WHEN** a user requests clearing the OTP runtime cache for a supported target
- **THEN** the system removes only that target's cached OTP runtime entry and reports the cleared target

#### Scenario: All OTP runtime caches are cleared
- **WHEN** a user requests clearing OTP runtime caches for all supported targets
- **THEN** the system removes cached OTP runtime entries for every supported target and leaves unrelated caches untouched

### Requirement: OTP provisioning errors guide users to the explicit workflow
When automatic OTP runtime provisioning fails, the system SHALL include actionable guidance that points to the explicit OTP runtime package/cache workflow (status, import, or build) in addition to existing supported environment-variable controls.

#### Scenario: Download and fallback failure suggests explicit workflow
- **WHEN** OTP runtime provisioning fails after download and any automatic local fallback attempts
- **THEN** the reported error includes next steps for using the explicit OTP runtime package workflow and preserves the original failure context

### Requirement: Local OTP build scripts are distributed and discoverable
The system SHALL distribute the release scripts required by local OTP runtime build/package workflows with `dala_dev`, and the local build workflow MUST be able to locate those scripts when `dala_dev` is used as a dependency in another Mix project. Explicit script-directory overrides MUST continue to take precedence.

#### Scenario: Build workflow resolves packaged scripts from a dependency project
- **WHEN** a user runs the OTP runtime build workflow for a supported target from a Mix project that depends on `dala_dev` and does not provide `--scripts-dir`
- **THEN** the system locates the distributed `dala_dev` release scripts and proceeds with the normal prerequisite checks/build flow instead of failing with a missing-scripts error

#### Scenario: Explicit scripts directory override wins
- **WHEN** a user runs the OTP runtime build workflow with an explicit scripts directory
- **THEN** the system uses the explicitly provided scripts directory before attempting packaged or checkout-location discovery

#### Scenario: Source checkout fallback remains supported
- **WHEN** a user runs the OTP runtime build workflow from a `dala_dev` source checkout without an explicit scripts directory
- **THEN** the system locates the release scripts from the checkout and proceeds with the normal build flow
