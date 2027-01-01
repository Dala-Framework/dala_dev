# android-16kb-page-compatibility Specification

## Purpose

Define the Android 16 KB page-size compatibility contract for native ELF libraries that Dala produces or packages into Android apps.

## Requirements

### Requirement: Dala-packaged Android OTP helper binaries are 16 KB-aligned
When packaging Android OTP runtime helper executables into an app's native library directory, the system SHALL only package ERTS helper binaries (`erl_child_setup`, `epmd`, `inet_gethost`) that satisfy 16 KB ELF load-segment alignment.

#### Scenario: Aligned OTP helper binary is packaged
- **WHEN** the Android build packages OTP helper executables from an Android OTP runtime whose ERTS helper binaries are 16 KB-aligned
- **THEN** the packaged helper libraries are present in the app's Android native library output for the target ABI

#### Scenario: Misaligned OTP helper binary is detected
- **WHEN** the Android build evaluates an Android OTP runtime whose ERTS helper executable is not 16 KB-aligned
- **THEN** the system reports an actionable 16 KB compatibility failure that names the misaligned file and directs the user to re-provision the OTP runtime with a 16 KB-compatible Android build

### Requirement: Dala-built Android Rust artifacts use 16 KB ELF alignment
The system SHALL build Dala-owned Android Rust native artifacts with 16 KB ELF page alignment for supported Android ABIs.

#### Scenario: Android Rust build configures 16 KB alignment
- **WHEN** the system builds a Dala-owned Android Rust native artifact for a supported Android ABI
- **THEN** the build configuration applies 16 KB max/common page-size alignment for the produced ELF artifact

### Requirement: Android 16 KB compatibility diagnostics are actionable
When an Android 16 KB compatibility check detects a non-compliant native library, the system SHALL report a diagnostic that identifies the library path, the observed ELF alignment, and remediation based on the library source.

#### Scenario: OTP runtime helper is non-compliant
- **WHEN** the non-compliant library is an OTP runtime helper executable packaged by dala_dev
- **THEN** the diagnostic identifies it as an OTP runtime artifact and recommends rebuilding or re-importing a 16 KB-compatible Android OTP runtime package

#### Scenario: Third-party or app-owned library is non-compliant
- **WHEN** the non-compliant library is not produced by the selected OTP runtime packaging step
- **THEN** the diagnostic identifies the library path and recommends rebuilding the owning app/native dependency with 16 KB linker flags or upgrading the third-party dependency that ships the library
