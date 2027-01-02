# Native Build Environment Resolution Specification

## Purpose

Defines canonical native build environment selection and environment-to-ABI/architecture/OTP/toolchain mapping for Dala build, prebuild, and deploy orchestration.

## Requirements

### Requirement: DalaDev resolves a canonical native build environment
`DalaDev` build orchestration SHALL resolve exactly one canonical native build environment: `android-emulator`, `android-device`, `ios-simulator`, or `ios-device`. Resolution precedence SHALL be: explicit `--target` selector, then explicit `--device` type, then an unambiguous connected-device type for the selected platform, then the platform default (`android-device` for Android, `ios-simulator` for iOS). Invalid selectors, platform/target conflicts, or ambiguous mixed connected-device environments MUST fail before build/prebuild mutation with an actionable error naming supported selectors or the conflicting devices.

#### Scenario: Explicit target wins over device auto-detection
- **WHEN** a user passes `--target android-emulator` while a physical Android device is connected
- **THEN** the resolved environment is `android-emulator` and only emulator ABI artifacts are selected

#### Scenario: Connected emulator selects emulator environment
- **WHEN** Android build orchestration runs without `--target` and the selected connected Android device is an emulator
- **THEN** the resolved environment is `android-emulator`

#### Scenario: Mixed connected device types require explicit selection
- **WHEN** build orchestration finds both emulator and physical Android devices for the selected platform without an explicit target/device
- **THEN** resolution fails with an actionable error listing the conflicting devices and requesting `--target` or `--device`

#### Scenario: Invalid target is rejected
- **WHEN** a user passes an unknown `--target` value
- **THEN** the command fails before compilation or prebuild with an error naming the rejected value and supported environments

### Requirement: Resolved environment maps to selected ABIs, architecture, and OTP inputs
The resolver SHALL produce structured selection data used by prebuild/build/deploy: Android ABIs (device default `arm64-v8a,armeabi-v7a`; emulator ABI from connected emulator ABI when known, otherwise host default), iOS simulator architecture (`arm64` on Apple Silicon, `x86_64` on Intel unless explicitly overridden; `universal` only when explicitly requested), and required OTP runtime targets/paths for the selection. Only selected artifacts SHALL be required.

#### Scenario: Android emulator defaults to host-compatible ABI
- **WHEN** `android-emulator` is resolved without an explicit ABI and no connected emulator ABI is available on an Apple Silicon host
- **THEN** the selected ABI set contains `arm64-v8a`

#### Scenario: iOS simulator resolves host architecture
- **WHEN** `ios-simulator` is resolved on an Intel host without explicit arch override
- **THEN** the selected simulator architecture is `x86_64` and only x86_64 simulator runtime inputs are required
