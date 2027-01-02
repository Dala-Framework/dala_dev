# local-otp-runtime-build Specification

## Purpose

Provide mobile OTP runtimes when prebuilt release downloads are unavailable by building them locally and placing them in the normal runtime cache.

## Requirements

### Requirement: Local OTP build fallback is configurable
The system SHALL support an explicit control to enable or disable local OTP runtime build fallback. Local build fallback MUST be enabled by default.

#### Scenario: Fallback enabled by default
- **WHEN** a mobile OTP runtime is requested and the user has not configured the local-build fallback control
- **THEN** the system treats local build fallback as enabled

#### Scenario: Fallback explicitly disabled
- **WHEN** a mobile OTP runtime is requested and the user has disabled local-build fallback
- **THEN** the system does not attempt a local OTP build after a download failure

### Requirement: Download failure can fall back to local build for all prebuilt targets
When a prebuilt mobile OTP runtime download fails for a supported target (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`) and local build fallback is enabled, the system SHALL attempt to provision that runtime via a local build. When a build selects an Android ABI/target with no prebuilt runtime mapping, the system SHALL return an actionable error (or use an explicit runtime path override when provided) instead of silently falling back to a different ABI runtime.

#### Scenario: Download fallback builds missing runtime for selected Android ABI
- **WHEN** a selected Android device build requires `android-arm64` and the prebuilt download fails with local fallback enabled
- **THEN** the system attempts a local build for `android-arm64` and uses the resulting cached runtime if successful

#### Scenario: Unsupported/unavailable ABI runtime is diagnosed
- **WHEN** a selected Android emulator build requires an ABI runtime that has no prebuilt target mapping and no explicit runtime override is provided
- **THEN** the system fails before build/link with an actionable error naming the ABI, required runtime, and override/remediation options

### Requirement: Locally built runtime is cached for normal build flow
A successful local OTP runtime build SHALL place the runtime in the normal Dala OTP cache location for that target so existing build flows can use it without manual relocation.

#### Scenario: Local build result is reused
- **WHEN** a local OTP runtime build completes successfully for a requested target
- **THEN** the runtime is available at the target's normal cache location and the requesting build flow continues using that cached runtime

### Requirement: Fallback failures are actionable
If prebuilt download fails and local build fallback is disabled, missing prerequisites, or fails, the system SHALL report an actionable error diagnostic. The diagnostic MUST include the original download failure and the local-build prerequisite or failure remediation.

#### Scenario: Local build prerequisites missing
- **WHEN** prebuilt download fails and local build fallback cannot start because required local source or tools are missing
- **THEN** the system fails with an actionable diagnostic that names the download failure and the missing local-build prerequisites

#### Scenario: Local build fails
- **WHEN** prebuilt download fails and the local build attempt exits with an error
- **THEN** the system fails with an actionable diagnostic that includes the download failure, the local-build failure detail, and remediation

### Requirement: Successful download preserves existing behavior
The system SHALL NOT attempt a local OTP build when the prebuilt runtime is already valid in cache or the prebuilt download succeeds.

#### Scenario: Download succeeds
- **WHEN** the prebuilt OTP runtime download and extraction succeeds
- **THEN** the system uses the downloaded runtime and does not invoke local build fallback

#### Scenario: Valid cache exists
- **WHEN** a valid cached OTP runtime already exists for the requested target
- **THEN** the system uses the cached runtime without downloading or building locally
