# Design

## Context

<!-- See proposal.md for motivation. -->

Android native builds for Dala apps are driven by the generated `android/app/src/main/jni/CMakeLists.txt` (template: `dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex`). During CMake configure it runs:

- `cargo build --manifest-path ${DALA_DIR}/native/dala_nif/Cargo.toml --target ${RUST_TARGET} --release --lib` (working dir `${DALA_DIR}`)
- `cargo build --manifest-path ${DALA_DIR}/android/jni/rust/Cargo.toml ...` for `dala_beam`

It then links plain file paths:
- `${DALA_DIR}/target/${RUST_TARGET}/release/libdala_nif.a`
- `${DALA_DIR}/android/jni/rust/target/${RUST_TARGET}/release/libdala_beam.a`

Constraints / facts (observed):
- Source `dala/` repo is a Cargo workspace (`Cargo.toml` members include `native/dala_nif`), so `dala_nif` builds to `${DALA_DIR}/target/...` (matches CMake).
- Hex dep copy `deps/dala/` has no root `Cargo.toml` workspace, so the same command builds to `deps/dala/native/dala_nif/target/...` (mismatch) while `dala_beam` (own manifest under `android/jni/rust`) still builds to `.../android/jni/rust/target/...` (matches).
- The build is configure-time (`execute_process`) and the `.a` is not a CMake/ninja-produced output; a stale `.cxx` cache + missing `.a` yields ninja "missing and no known rule to make it".

This change is cross-repo (primary fix in `dala_new` template); this OpenSpec lives in `dala_dev` as the tracking record.

## Goals / Non-Goals

**Goals:**
- Make the Android NIF staticlib land at the path CMake links, for both source-workspace and Hex-dep layouts.
- Keep the fix minimal and safe for existing generated projects (one-line patch + `.cxx` clean).
- Avoid regressing the `dala_beam` build location.

**Non-Goals:**
- Changing `dala_dev` deploy/install logic (it only invokes Gradle).
- Fixing environment-prereq failures (missing Rust targets/NDK) beyond existing errors.
- Reworking the Rust build into a full CMake custom-target graph (nice-to-have, higher risk).
- Packaging/layout changes in Dala (considered, not chosen).

## Decisions

1. **Pin `CARGO_TARGET_DIR` for the `dala_nif` cargo build to `${DALA_DIR}/target`.**
   - Rationale: deterministic output path independent of whether a Cargo workspace root exists. Matches the already-linked path and the source-repo default.
   - Alternatives:
     - *Include root `Cargo.toml`/workspace in the Hex package*: fixes workspace detection but couples packaging to workspace membership (`native/dala_onnx`, `native/dala_gpu` presence/excludes) and is broader than needed.
     - *Change the linked path to the package-local target*: would break the source-workspace layout.
     - *Detect both paths in CMake*: adds branching/complexity; still needs a canonical output.

2. **Do not set `CARGO_TARGET_DIR` for the `dala_beam` build.**
   - Rationale: `dala_beam` is expected at `${DALA_DIR}/android/jni/rust/target/...` and is already produced there; overriding target dir would move it to the wrong place.

3. **Migration = patch CMakeLists + clean `.cxx`.**
   - Rationale: `execute_process` ran at configure time and ninja has no rule for the `.a`; reconfigure is required to re-run cargo and regenerate build files. Document `rm -rf android/app/.cxx` (or `gradlew clean`) before rebuilding.

4. **No dala_dev code change.**
   - Rationale: `DalaDev.NativeBuild`/deploy only runs Gradle; the failure occurs inside CMake/cargo. (A future improvement could detect the "missing libdala_nif.a / no known rule" pattern and suggest `.cxx` clean + target-dir check, but that is optional and not required for the fix.)

## Risks / Trade-offs

- [Risk] Existing generated projects keep the old CMakeLists until patched → Mitigation: document the one-line change (`CARGO_TARGET_DIR=${DALA_DIR}/target`) and require `.cxx` clean; consider noting in release notes / upgrade guide.
- [Risk] `CARGO_TARGET_DIR` override interacts with a developer-set global target dir → Mitigation: this is a build invoked by CMake for a specific artifact; the explicit env matches the linked path and is scoped to the command. (Low risk.)
- [Risk] Other generated CMake paths assume workspace layout → Mitigation: `dala_beam` already uses an explicit path that matches its manifest location; only `dala_nif` was mismatched.
- [Trade-off] Configure-time `execute_process` still means a deleted `.a` with a warm `.cxx` cache breaks until reconfigure → accepted for this minimal fix; a custom command/target would be a follow-up hardening.

## Migration Plan

1. Land the template change in `dala_new` (`CMakeLists.txt.eex`).
2. For existing projects, patch `android/app/src/main/jni/CMakeLists.txt`: add `"CARGO_TARGET_DIR=${DALA_DIR}/target"` to the `dala_nif` `execute_process` env (immediately before `CARGO_TARGET_<...>_LINKER` or alongside it).
3. Clean stale CMake cache and rebuild: `rm -rf android/app/.cxx && mix dala.deploy --android --native`.
4. Rollback: revert the one-line env addition (restores prior behavior; only affects the broken hex-dep/workspace-missing case).

## Open Questions

<!-- None. The separate armv7 Rust-target-missing failure is an environment prerequisite, not a design unknown for this change. -->
