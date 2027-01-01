# Design

## Context

Android native builds (`mix dala.deploy --native`, Android debug/release) run Gradle/CMake after ensuring OTP runtimes and JNI libs. The Dala Android JNI build links a prebuilt Rust static library (`libdala_beam.a`) produced by the Dala source at `android/jni/rust/` (see `build_android.sh`). When that artifact is missing for a required ABI, Gradle/CMake fails late with a ninja/CMake "missing and no known rule to make it" error. `DalaDev.NativeBuild.FailureClassifier` already classifies this pattern, but only after Gradle fails and with generic remediation.

See proposal.md for motivation. The relevant spec delta is `specs/native-build-diagnostics/spec.md`.

Current constraints:
- Android build currently packages ABI JNI libs for `arm64-v8a` and `armeabi-v7a` (`NativeBuild.build_android/1` / `build_android_release/1`).
- Dala source location comes from config (`:dala_dir`), often `deps/dala` in consumer projects.
- The Rust build requires `cargo`/`rustup`, installed Rust targets, and an Android NDK clang linker; the canonical Dala script sets 16KB page-size `RUSTFLAGS`.

## Goals / Non-Goals

**Goals:**
- Prevent the missing-`libdala_beam.a` case from surfacing as a late Gradle/CMake failure.
- Auto-build missing required Dala Rust Android libraries when source and toolchain are available.
- Produce a structured, actionable pre-Gradle diagnostic when auto-build cannot run or fails.
- Keep behavior scoped to the Android build pipeline and existing diagnostics/result model.

**Non-Goals:**
- Building iOS Rust artifacts (iOS path is different).
- Downloading/caching prebuilt Dala Rust libs.
- Changing the Dala repo's `build_android.sh` interface.
- Reworking unrelated Android failure classification.

## Decisions

### 1. Add a pre-Gradle Android Rust library ensure step
Add a dedicated step in the Android build pipeline (before `gradle_assemble`/`gradle_bundle_release`) that checks required ABI artifacts and builds missing ones.

Rationale: this matches the existing "validate before Gradle runs" pattern (launcher icon check) and gives a precise stage/diagnostic. It also allows auto-build, which the classifier alone cannot do.

Alternative considered: rely only on improved failure classification. Rejected because it still fails late and does not fix the issue.

### 2. Build only required targets with direct cargo invocation
For missing libraries, invoke `cargo build --release --target <triple>` in `<dala_dir>/android/jni/rust` for only the required Rust targets (map `arm64-v8a -> aarch64-linux-android`, `armeabi-v7a -> armv7-linux-androideabi`). Set `CARGO_TARGET_<TRIPLE>_LINKER` and the 16KB page-size `RUSTFLAGS` consistent with `build_android.sh`.

Rationale: builds the minimum needed work, avoids the script's "build all 4 targets" behavior, and keeps control over output/logging in dala_dev. The script remains the canonical manual path in Dala source.

Alternatives considered:
- Call `build_android.sh`: simple but builds unnecessary targets and may fail on unrelated target setup.
- Add a new mode to `build_android.sh`: requires Dala repo change; out of scope for this fix.

### 3. Resolve toolchain inputs explicitly and fail with actionable diagnostics
Before auto-build, resolve `dala_dir`, rust source dir, `cargo`, NDK path/linker, and required Rust target presence. If missing, return an error `Result` (preflight/rust-build stage) with remediation naming the missing artifact path and exact next command (install target, install NDK/cargo, or run the Dala build script).

Rationale: preserves the structured evidence/log-path model and gives users a direct fix path.

Alternative considered: attempt build and let cargo fail. Rejected as noisier and less actionable for common missing-prereq cases.

### 4. Treat existing built libs as satisfied
If the required `libdala_beam.a` already exists for a requested ABI/target, do not rebuild it.

Rationale: avoids unnecessary slow Rust rebuilds and matches the spec scenario.

## Risks / Trade-offs

- [NDK discovery differs from script assumptions] → Reuse env vars (`ANDROID_NDK_HOME`, `ANDROID_HOME`/`ANDROID_SDK_ROOT`) and common NDK layout; include resolved/missing path in diagnostic.
- [Auto-build increases build time on first run] → Build only missing required targets and emit clear progress output.
- [Cargo/Rust target env mismatch] → Surface full command output as evidence log and keep classifier/remediation for Rust/NDK errors.
- [Dala source layout changes] → Check expected paths and fail with a diagnostic pointing at the configured `dala_dir`.

## Migration Plan

No migration. Existing projects with prebuilt libraries behave the same. Projects missing libraries get an automatic build attempt or an earlier actionable error.

## Open Questions

<!-- None. -->
