# Proposal

## Why

`dala_dev` native build/prebuild/deploy orchestration currently assumes Android device ABIs (`arm64-v8a`/`armeabi-v7a`) and does not expose a canonical build-environment selector, so emulator/simulator/device builds can compile or require the wrong ABI/architecture, provision unselected OTP runtimes, or fail without an actionable environment-specific diagnostic. This blocks the cross-repo native build target-selection work (matching the `dala` raw-script and `dala_new` template changes).

## What Changes

- Add canonical native build environment resolution in `DalaDev.Build.Targets` for `android-emulator`, `android-device`, `ios-simulator`, and `ios-device`, with precedence: explicit `--target` > explicit `--device` type > unambiguous connected device type > platform default.
- Resolve environment-to-artifact mapping (Android ABIs including emulator `x86_64`/`x86`, iOS simulator host arch or explicit `arm64`/`x86_64`/`universal`, OTP target/runtime inputs) and return structured selection data for build/prebuild/deploy.
- Add `--target <environment>` to `mix dala.build`, `mix dala.deploy`, and `mix dala.prebuild`; validate platform/target conflicts; keep existing flags and defaults behavior when no selector is given.
- Update `DalaDev.Prebuild` and `DalaDev.NativeBuild.AndroidRust` to prebuild/check only selected Android ABIs (device ABI default preserved), map all supported ABIs to Rust targets, and report missing-artifact/prerequisite diagnostics that name the selected ABI.
- Update `DalaDev.OtpDownloader` to map selected Android ABIs explicitly (no silent arm64 fallback), support explicit runtime path overrides for ABIs without prebuilt targets, and validate iOS simulator OTP roots contain requested-architecture includes.
- Update `DalaDev.NativeBuild` Android orchestration to provision/copy only selected ABI JNI/OTP inputs, pass `DALA_ANDROID_ABIS` and ABI-specific OTP env vars to Gradle, map emulator ABI OTP push dirs (including `x86_64`/`x86`), and include resolved environment/ABI in structured results/diagnostics.
- Update `DalaDev.NativeBuild` iOS simulator/device orchestration to pass `DALA_BUILD_ENV`/`DALA_IOS_SIM_ARCH`, validate matching OTP architecture includes before build, and fail with structured diagnostics (no cross-arch fallback).
- Update `DalaDev.Build.Ios.Script` generated `build_device.sh` to validate/use `ios-device`, build device Rust libs via the target-aware Dala iOS Rust script invocation, and keep signing/install/EPMD/`DALA_IOS_SKIP_INSTALL` behavior.
- Add/extend tests for resolver, OTP mapping, AndroidRust ABI selection, prebuild/build/deploy CLI selection, and native build orchestration diagnostics.

## Capabilities

### New Capabilities
- `native-build-environment-resolution`: Canonical environment selection and environment-to-ABI/arch/OTP/toolchain mapping for Dala native build, prebuild, and deploy orchestration.

### Modified Capabilities
- `android-native-build-artifacts`: Android native build/prebuild orchestration must support selected ABI sets (including emulator `x86_64`/`x86`) and require only selected ABI artifacts/runtimes.
- `ios-native-build`: iOS simulator/device orchestration must resolve canonical environment + simulator arch and validate matching OTP/runtime inputs before invoking builds.
- `local-otp-runtime-build`: OTP runtime selection/provisioning must map supported ABIs/targets explicitly and fail actionably (or use explicit override) instead of silently falling back to an unrelated ABI.

## Impact

- `lib/dala_dev/build/targets.ex`: canonical env resolver + mapping.
- `lib/dala_dev/otp_downloader.ex`: explicit ABI/target mapping, override/validation diagnostics.
- `lib/dala_dev/native_build.ex`: env-aware Android/iOS orchestration, selected-only OTP/JNI provisioning, structured diagnostics.
- `lib/dala_dev/native_build/android_rust.ex`: env-derived ABI selection and ABI-named remediation.
- `lib/dala_dev/prebuild.ex`: `--target`-derived ABI selection.
- `lib/dala_dev/build/ios/script.ex`: target-aware iOS device script generation.
- `lib/mix/tasks/dala/*.ex` (build/deploy/prebuild): `--target` parsing/help/conflict validation.
- Tests under `test/` covering resolver, OTP downloader, AndroidRust, prebuild, native build, and task CLI behavior.
- No OTP tarball publishing changes; missing selected ABI runtime surfaces an actionable error or explicit override path.
