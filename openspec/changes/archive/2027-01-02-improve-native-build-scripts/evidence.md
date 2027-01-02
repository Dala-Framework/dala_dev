# Evidence

## Focused verification (2027-01-02)

- `mix test test/dala_dev/build/targets_test.exs test/dala_dev/prebuild_test.exs test/dala_dev/otp_downloader_test.exs test/dala_dev/native_build/android_rust_test.exs test/dala_dev/native_build/android_env_test.exs test/dala_dev/build/ios_script_test.exs test/mix/tasks/dala.build_task_test.exs --seed 0` — 79 tests, 0 failures.
- `mix format` applied to touched files.
- `mix credo --strict` reviewed; reported issues are pre-existing codebase-wide items (no new regression fixed-needed in touched logic beyond deploy spec addition).
- `bash -n` validated generated `ios/build_device.sh` via `DalaDev.Build.Ios.ScriptTest`.

## Environment-selection evidence (toolchains/runtimes not executed end-to-end here)

Resolved selections (from `DalaDev.Build.Targets.resolve_native_env/1`):

- `android-emulator` (aarch64 host): `abis=["arm64-v8a"]`, otp=`["android-arm64"]` (no armeabi-v7a/x86 required)
- `android-emulator` (x86_64 host): `abis=["x86_64"]`, otp=`["android-x86_64"]` (no arm64-v7a/arm64 required)
- `android-device` default: `abis=["arm64-v8a","armeabi-v7a"]` (device default preserved)
- `ios-simulator` (aarch64 host): `arch="arm64"`, env `DALA_BUILD_ENV=ios-simulator`, `DALA_IOS_SIM_ARCH=arm64`
- `ios-simulator` (x86_64 host): `arch="x86_64"`, env `DALA_BUILD_ENV=ios-simulator`, `DALA_IOS_SIM_ARCH=x86_64`
- `ios-device`: `arch="arm64"`, env `DALA_BUILD_ENV=ios-device`

This confirms unselected ABIs/runtimes are not selected by the resolver; build/prebuild orchestration now provisions JNI/OTP/rust only for selected ABIs and passes selected env/arch.
