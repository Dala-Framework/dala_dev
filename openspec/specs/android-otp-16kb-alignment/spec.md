# android-otp-16kb-alignment Specification

## Purpose

Define the Android OTP runtime build/release alignment contract so published OTP artifacts can be packaged into Android apps that support 16 KB page-size environments.

## Requirements

### Requirement: Android OTP runtime artifacts are 16 KB ELF-aligned
The Android OTP cross-compile/release pipeline SHALL produce Android OTP runtime ELF binaries whose `PT_LOAD` segments are aligned to at least 16 KB (16384 bytes) for supported Android targets.

#### Scenario: Built runtime executables meet alignment
- **WHEN** an Android OTP runtime is cross-compiled for a supported Android target
- **THEN** the produced ERTS executables that may be packaged into an Android app (including `erl_child_setup`, `epmd`, and `inet_gethost`) have `PT_LOAD` alignment >= 16384 bytes

#### Scenario: Built runtime shared objects meet alignment
- **WHEN** an Android OTP runtime is cross-compiled for a supported Android target
- **THEN** any produced ELF shared objects in the runtime output have `PT_LOAD` alignment >= 16384 bytes

### Requirement: Alignment verification covers packaged Android runtime binaries
The Android OTP build/release workflow SHALL verify 16 KB ELF alignment for every ELF binary in the produced runtime output that can be shipped in an Android APK/AAB, including executables without a `.so` filename suffix.

#### Scenario: Non-.so executable is checked
- **WHEN** the alignment verification runs on an Android OTP runtime build output containing an ELF executable named `erl_child_setup`
- **THEN** the executable is included in the alignment check result rather than skipped because of its filename

#### Scenario: Misaligned binary fails verification
- **WHEN** any checked Android OTP runtime ELF binary has a `PT_LOAD` segment aligned below 16384 bytes
- **THEN** the verification reports the offending file and fails the build/release step

#### Scenario: Aligned binaries pass verification
- **WHEN** all checked Android OTP runtime ELF binaries have `PT_LOAD` segments aligned to at least 16384 bytes
- **THEN** the verification reports success and allows the build/release step to continue
