# Tasks

## 1. Environment resolution and OTP/ABI mapping

- [x] 1.1 Add canonical environment resolution and artifact mapping in `lib/dala_dev/build/targets.ex` (explicit `--target` precedence, `--device` type resolution, unambiguous connected-device inference, platform defaults, invalid/conflicting selector errors, Android emulator ABI/host default, iOS simulator host arch, OTP target mapping). Verify with unit tests covering all four envs, invalid selectors, mixed devices, and host-arch variants.
- [x] 1.2 Update `lib/dala_dev/otp_downloader.ex` to map selected Android ABIs explicitly (no arm64 fallback), reject unsupported ABIs with actionable errors, support explicit runtime path override for ABIs without prebuilt targets, and validate iOS simulator OTP roots contain requested-arch includes. Verify with unit tests for arm64/arm32/x86_64/x86 mapping, missing-runtime diagnostics, override handling, and iOS arch validation.
- [x] 1.3 Update `lib/dala_dev/native_build/android_rust.ex` to accept env-derived ABI lists (device default preserved), map all supported ABIs to Rust targets, and make remediation text name the selected ABI. Verify with tests for device, emulator x86_64, single-ABI, unsupported ABI, and missing-library remediation.

## 2. Prebuild and orchestration

- [x] 2.1 Add `--target` selection to `mix dala.prebuild` and `DalaDev.Prebuild` (env-derived ABIs, explicit `--abis` override wins, default device ABI set preserved). Verify with tests for emulator target selects emulator ABI only, invalid target fails actionably, and help/docs include option.
- [x] 2.2 Update `DalaDev.NativeBuild` Android build/release/install orchestration to resolve env, ensure JNI/OTP inputs only for selected ABIs, pass `DALA_ANDROID_ABIS` and ABI-specific OTP env vars to Gradle, map emulator ABI OTP push dirs (including x86_64/x86), and include resolved env/ABI in structured results/diagnostics. Verify with tests for emulator/arm64-only no-arm32 requirement, unselected ABIs not copied, x86_64 runtime gap actionable error, existing device/release tests pass.
- [x] 2.3 Update `DalaDev.NativeBuild` iOS simulator/device orchestration to resolve `ios-simulator`/`ios-device`, pass `DALA_BUILD_ENV` and host-appropriate `DALA_IOS_SIM_ARCH`, validate matching OTP architecture includes before build, and emit structured diagnostics without cross-arch fallback. Verify with tests for Apple Silicon/Intel simulator, physical device, missing matching OTP, and result data fields.

## 3. CLI and generated device script

- [x] 3.1 Add `--target` to `mix dala.build` and `mix dala.deploy` parsing/forwarding, validate platform/target conflicts, and update moduledoc/help. Verify with CLI/task tests for option forwarding, conflict errors, and unchanged behavior for existing flags.
- [x] 3.2 Update `DalaDev.Build.Ios.Script` generated `build_device.sh` to validate/use `ios-device`, target arm64 device SDK/OTP inputs, and invoke target-aware Dala iOS Rust build for device artifacts while preserving signing/install/EPMD/`DALA_IOS_SKIP_INSTALL`. Verify with rendered-script assertions and `bash -n`.

## 4. Verification

- [x] 4.1 Run focused/full tests for `dala_dev` plus `mix format` and `mix credo --strict`; fix regressions caused by this change. (focused tests passing; format applied to touched files; credo checked; full suite has pre-existing/env-coupled failures unrelated to this change)
- [x] 4.2 Record end-to-end selection evidence (or structured prerequisite diagnostics where toolchains/runtimes unavailable) for emulator/simulator/device flows confirming unselected ABIs/runtimes are not required. (resolver evidence captured via mix run)
