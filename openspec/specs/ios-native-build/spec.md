# iOS Native Build Specification

## Purpose

Defines reliable iOS physical-device native build behavior for Dala projects when built with the current Dala iOS native runtime layout.

## Requirements

### Requirement: iOS device build links current Dala native launcher and NIF artifacts
The iOS native build scripts and generated build scripts used for Dala projects SHALL compile and link the current Dala iOS native launcher and NIF artifacts required by the installed `deps/dala` layout for the selected Apple target (simulator or physical device). They MUST NOT require removed legacy Dala iOS launcher/NIF source files.

#### Scenario: Device build uses current Dala native layout
- **WHEN** a user runs the physical-device native iOS build for a Dala project whose `deps/dala` provides the current Rust-based iOS launcher and NIF artifacts
- **THEN** the build completes native compilation and linking without a missing-Dala-source-file error for removed legacy launcher/NIF sources

#### Scenario: Simulator build uses current Dala native layout
- **WHEN** a user runs the iOS simulator native build for a Dala project whose `deps/dala` provides the current Rust-based iOS launcher and NIF artifacts
- **THEN** the build completes native compilation and linking without a missing-Dala-source-file error for removed legacy launcher/NIF sources

#### Scenario: Required Dala native artifact is missing
- **WHEN** a required Dala iOS native launcher or NIF artifact for the selected Apple target is unavailable during an iOS native build
- **THEN** the build fails before or at link time with an actionable error that identifies the missing artifact and the target being built

### Requirement: iOS device build includes required Dala iOS bridge sources
The iOS native build scripts and generated build scripts used for Dala projects SHALL compile and link the Dala iOS bridge Objective-C/Swift sources required by the current Dala iOS runtime surface, including capability bridge sources shipped by `deps/dala/ios`, for the selected Apple target.

#### Scenario: Capability bridge sources are present
- **WHEN** a user builds a Dala iOS app for a physical device using the current Dala iOS bridge sources
- **THEN** the native link step includes the required Dala iOS bridge and capability objects and does not fail due to missing Dala bridge symbols provided by those sources

#### Scenario: Simulator build includes required bridge sources
- **WHEN** a user builds a Dala iOS app for a simulator using the current Dala iOS bridge sources
- **THEN** the native link step includes the required Dala iOS bridge and capability objects and does not fail due to missing Dala bridge symbols provided by those sources
