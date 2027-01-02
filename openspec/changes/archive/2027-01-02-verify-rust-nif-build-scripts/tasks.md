# Tasks

## 1. iOS native build script parity

- [x] 1.1 Audit `dala_dev/lib/dala_dev/build/ios/script.ex` generated physical-device script against the current Dala iOS Rust/NIF layout (`ios/rust` launcher staticlib, `native/dala_nif` staticlib, required bridge/capability sources) and update only any stale artifact/path/error handling; verify with a focused test that the generated script contains the expected artifact paths, missing-artifact errors, and required bridge source/link entries.
- [x] 1.2 Audit `dala_new/lib/dala_new/ios_build_steps.ex` and `dala_new/priv/templates/dala.new/ios/build.sh.eex` for simulator iOS Rust/NIF artifact layout parity (same launcher/NIF artifact contract as device builds, target-appropriate simulator arch/SDK) and update as needed; verify with the relevant `dala_new` tests or a focused script-render/assertion check that expected artifact names/paths and actionable missing-artifact failures are present.
- [x] 1.3 Audit `../dala/examples/verify_app/ios/build.sh` for stale iOS Rust/NIF artifact handling (including the missing `libdala_beam_ios.a` silent-skip case) and update to match the current Dala layout with actionable missing-artifact errors; verify by static inspection that required artifact checks fail with named artifact/expected path and that bridge/NIF link inputs match the current layout.

## 2. Android native build artifact layout

- [x] 2.1 Audit `dala_dev` Android native build orchestration (`lib/dala_dev/native_build.ex`, `lib/dala_dev/native_build/android_rust.ex`, and related helpers) for current Dala Rust/NIF artifact names/paths/outputs and actionable missing-artifact diagnostics; update as needed and verify with focused unit tests covering expected artifact paths/names and failure messages.
- [x] 2.2 Audit `../dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex` and related Android Gradle/template references for current `libdala_nif`/`libdala_beam` artifact names, paths, and outputs; update as needed and verify by static inspection/build-template tests (if present) that expected artifact names/paths and failure messages match the current Dala layout.
- [x] 2.3 Audit `../dala` Android native/Rust artifact wiring referenced by app builds (JNI/CMake/Gradle/build sources that name Dala Rust/NIF outputs) for stale names/paths; update as needed and verify by static inspection that referenced artifact names/paths match the produced Dala Android Rust/NIF outputs.

## 3. Integration verification

- [x] 3.1 Run focused automated tests for touched `dala_dev` build-script/orchestration code and any touched `dala_new` build-step/template code; verify all selected tests pass.
- [x] 3.2 Re-scan touched iOS/Android build scripts/orchestration for stale legacy Dala launcher/NIF source-file references and missing-artifact silent-skip patterns; verify only intended current-layout references remain and each required missing artifact path fails actionably.
