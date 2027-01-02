# Spec Delta

## MODIFIED Requirements

### Requirement: Download failure can fall back to local build for all prebuilt targets
When a prebuilt mobile OTP runtime download fails for a supported target (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`) and local build fallback is enabled, the system SHALL attempt to provision that runtime via a local build. When a build selects an Android ABI/target with no prebuilt runtime mapping, the system SHALL return an actionable error (or use an explicit runtime path override when provided) instead of silently falling back to a different ABI runtime.

#### Scenario: Download fallback builds missing runtime for selected Android ABI
- **WHEN** a selected Android device build requires `android-arm64` and the prebuilt download fails with local fallback enabled
- **THEN** the system attempts a local build for `android-arm64` and uses the resulting cached runtime if successful

#### Scenario: Unsupported/unavailable ABI runtime is diagnosed
- **WHEN** a selected Android emulator build requires an ABI runtime that has no prebuilt target mapping and no explicit runtime override is provided
- **THEN** the system fails before build/link with an actionable error naming the ABI, required runtime, and override/remediation options
