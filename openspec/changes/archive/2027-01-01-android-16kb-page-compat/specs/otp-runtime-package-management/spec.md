# Spec Delta

## MODIFIED Requirements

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
