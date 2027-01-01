# Proposal

## Why

Android native builds fail mid-Gradle/CMake with a missing `libdala_beam.a` when the Dala Rust Android static library has not been built for the target ABI. The failure is detected late and the remediation is generic, so users are blocked even though `dala_dev` knows the project’s `dala_dir` and can either build the library or give an exact, actionable fix.

## What Changes

- Detect missing Dala Android Rust static libraries (`libdala_beam.a`, and the ABI/target mapping) before the Gradle build stage for Android native builds.
- When the library is missing and build inputs are available, attempt to build the required Rust Android target(s) automatically from the configured Dala source before invoking Gradle.
- When automatic build is not possible or fails, fail fast with a structured, actionable diagnostic that names the missing artifact, expected path, and the exact command/remediation (Rust target, NDK/cargo prerequisites, or the Dala build script to run).
- Keep failure classification/remediation accurate for Rust/NDK/cargo/target errors surfaced by the build.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities
- `native-build-diagnostics`: Add requirement coverage for missing Dala Android Rust native libraries so Android builds detect or auto-build the prerequisite and report actionable remediation instead of failing opaquely in Gradle/CMake.

## Impact

- Affected code: `lib/dala_dev/native_build.ex` (Android build pipeline), possibly a small helper under `lib/dala_dev/build/` or `lib/dala_dev/native_build/` for Rust lib preflight/build, and `lib/dala_dev/native_build/failure_classifier.ex` for remediation details.
- Affected behavior: `mix dala.deploy --native` / Android build paths; structured build diagnostics and logs.
- Dependencies/systems: Rust toolchain (`cargo`, `rustup` targets), Android NDK, Dala source (`dala_dir`) containing `android/jni/rust/build_android.sh`.
- No public API break intended; behavior becomes more proactive and diagnostics more specific.
