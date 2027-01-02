# Spec Delta

## Purpose

Defines reliable iOS physical-device native build behavior for Dala projects when built with the current Dala iOS native runtime layout.

## ADDED Requirements

### Requirement: iOS device build links current Dala native launcher and NIF artifacts
The generated iOS physical-device native build for a Dala project SHALL compile and link the current Dala iOS native launcher and NIF artifacts required by the installed `deps/dala` layout for the selected Apple device target. It MUST NOT require removed legacy Dala iOS launcher/NIF source files.

#### Scenario: Device build uses current Dala native layout
- **WHEN** a user runs the physical-device native iOS build for a Dala project whose `deps/dala` provides the current Rust-based iOS launcher and NIF artifacts
- **THEN** the build completes native compilation and linking without a missing-Dala-source-file error for removed legacy launcher/NIF sources

#### Scenario: Required Dala native artifact is missing
- **WHEN** a required Dala iOS native launcher or NIF artifact for the selected device target is unavailable during the physical-device build
- **THEN** the build fails before linking with an actionable error that identifies the missing artifact and the target being built

### Requirement: iOS device build includes required Dala iOS bridge sources
The generated iOS physical-device native build for a Dala project SHALL compile and link the Dala iOS bridge Objective-C/Swift sources required by the current Dala iOS runtime surface, including capability bridge sources shipped by `deps/dala/ios`, so device builds cover the same supported Dala iOS bridge surface as the supported simulator build.

#### Scenario: Capability bridge sources are present
- **WHEN** a user builds a Dala iOS app for a physical device using the current Dala iOS bridge sources
- **THEN** the native link step includes the required Dala iOS bridge and capability objects and does not fail due to missing Dala bridge symbols provided by those sources
