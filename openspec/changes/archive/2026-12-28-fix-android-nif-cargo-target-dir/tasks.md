# Tasks

## 1. Fix Android CMake template (cross-repo: dala_new)

- [x] 1.1 In `dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex`, add `CARGO_TARGET_DIR=${DALA_DIR}/target` to the `dala_nif` `execute_process` cargo build env (keep `dala_beam` unchanged). Verify by diffing the template shows only the one env line added to the `dala_nif` build and the linked `${DALA_NIF_LIB}` path remains `${DALA_DIR}/target/${RUST_TARGET}/release/libdala_nif.a`.
- [x] 1.2 Add/update a template/generator test or build smoke check in `dala_new` that asserts the generated CMakeLists contains the `CARGO_TARGET_DIR=${DALA_DIR}/target` env for the `dala_nif` build. Verify the relevant test/command passes.

## 2. Patch guidance for existing generated projects

- [x] 2.1 Document the manual patch for projects generated before the fix: add `CARGO_TARGET_DIR=${DALA_DIR}/target` to the `dala_nif` cargo build in `android/app/src/main/jni/CMakeLists.txt`, then clean stale CMake cache (`rm -rf android/app/.cxx`) before `mix dala.deploy --android --native`. Verify the doc/snippet matches the template change and includes the `.cxx` clean step.

## 3. Verification

- [x] 3.1 Reproduce the original failure mode is addressed: in a project using Dala as a Hex dep (no root `deps/dala/Cargo.toml` workspace), confirm `cargo build --manifest-path deps/dala/native/dala_nif/Cargo.toml --target aarch64-linux-android --release --lib` with `CARGO_TARGET_DIR=deps/dala/target` produces `deps/dala/target/aarch64-linux-android/release/libdala_nif.a` (the path CMake links). Verify the file exists at the linked path.
- [x] 3.2 Run a clean Android native build (`rm -rf android/app/.cxx && mix dala.deploy --android --native`) for an arm64 target and confirm CMake config/build finds `libdala_nif.a` (no "missing and no known rule to make it"). Verify Gradle/CMake completes the configure+build step for the target ABI.

## Workflow follow-up

- Archive the change after the cross-repo template fix and patch guidance are reviewed/merged.
- Verify the archived result.
