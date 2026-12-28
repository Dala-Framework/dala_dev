# Proposal

## Why

`mix dala.deploy --android --native` fails for Android projects that consume Dala as a Hex dependency. The generated Android `CMakeLists.txt` builds `dala_nif` at CMake configure time via `cargo build --manifest-path ${DALA_DIR}/native/dala_nif/Cargo.toml ...` but does not pin `CARGO_TARGET_DIR`. In the source Dala repo a root Cargo workspace makes the target dir `${DALA_DIR}/target/...`, which matches the path CMake links (`${DALA_DIR}/target/${RUST_TARGET}/release/libdala_nif.a`). In a Hex dep copy (`deps/dala`) there is no root workspace `Cargo.toml`, so Cargo emits the staticlib under `deps/dala/native/dala_nif/target/...` instead. CMake then configures, but ninja fails with `missing .../libdala_nif.a` / `no known rule to make it`. Because the cargo build runs in `execute_process` (configure-time) and the `.a` is linked as a plain file input (no build rule), a stale `.cxx` cache also reproduces the failure after the target dir is cleaned/missing.

This blocks the native install path users are sent to after a fast deploy reports the app is not installed (`mix dala.deploy --android` without `--native` correctly errors when `pm list packages` does not find the package).

## What Changes

- Update the Dala new-project Android CMake template (`dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex`) to build `dala_nif` with a deterministic target dir (`CARGO_TARGET_DIR=${DALA_DIR}/target`) so the produced `libdala_nif.a` location matches the linked path regardless of workspace layout (source repo vs Hex dep).
- Apply the same fix to the generated project CMakeLists (existing projects) and document the patch for already-generated apps: set `CARGO_TARGET_DIR=${DALA_DIR}/target` for the `dala_nif` cargo build, then clean `android/app/.cxx` and rerun `mix dala.deploy --android --native`.
- Keep `dala_beam` build unchanged (it already builds/links under `android/jni/rust/target/...` and is not affected by the workspace-root mismatch).
- Out of scope: the separate environment prerequisite failure (`armv7-linux-androideabi` Rust target not installed when building armeabi-v7a); and the unrelated fast-deploy message wording ("skipping" while returning an error).

## Capabilities

### New Capabilities
<!-- None. -->

### Modified Capabilities
<!-- None (no dala_dev spec-level requirement change; fix is in cross-repo Android build template). -->

## Impact

- **Cross-repo (primary):** `dala_new` template `priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex` (generated Android native build).
- **Existing projects:** `android/app/src/main/jni/CMakeLists.txt` in apps generated before the fix (manual patch + `.cxx` clean). Example observed in `/Volumes/Manh500G1/Dala/test_proj/hello`.
- **Dala package layout (context):** source `dala/` has a root Cargo workspace (`Cargo.toml` members include `native/dala_nif`); the Hex dep copy lacks that root `Cargo.toml`, which exposes the assumption. Packaging the workspace root is a possible alternative, but forcing `CARGO_TARGET_DIR` is the minimal, layout-independent fix.
- **dala_dev:** no code change required; `mix dala.deploy --native` / `mix dala.install`-driven native build only invokes Gradle, which invokes CMake. This proposal is recorded here to track the issue and the cross-repo fix.
- **Assumption (recorded):** "deploy/install script" in the request refers to the Android native build invoked by the deploy/install flow; the concrete script/artifact is the generated CMake/Gradle-driven CMakeLists, not `lib/dala_dev/deployer.ex` or a dala_dev install script.
