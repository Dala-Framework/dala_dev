# Tasks

## 1. Android Rust library preflight/build helper

- [x] 1.1 Add a helper module for Dala Android Rust libraries that maps Android ABIs (`arm64-v8a`, `armeabi-v7a`) to Rust targets, resolves the expected `libdala_beam.a` path under the configured `dala_dir`, and reports missing/present status. Verify with unit tests covering ABI mapping, path resolution, and missing/present detection.
- [x] 1.2 Implement the auto-build path for missing libraries: resolve required tools (cargo and NDK linker), build only missing targets with `cargo build --release --target <triple>` using 16KB page-size RUSTFLAGS and target linker env, and capture command output as evidence. Verify with tests that inject command execution and assert the expected cargo command, env, cwd, and failure/success handling.

## 2. Native Android build pipeline integration

- [x] 2.1 Wire the Rust library ensure step into `DalaDev.NativeBuild` Android debug and release flows before Gradle, so missing libraries are built when possible. Verify with native build tests (`mix test test/dala_dev/native_build_test.exs` or focused new tests) that a missing library triggers the pre-Gradle build step and a satisfied library does not.
- [x] 2.2 When the Rust library is missing and cannot be auto-built (missing Dala source, cargo, NDK, or build failure), return a structured pre-Gradle error `Result` diagnostic naming the missing library/expected path and giving exact remediation. Verify with tests asserting the diagnostic code/severity/summary/remediation and that Gradle is not invoked.

## 3. Diagnostics and regression coverage

- [x] 3.1 Update `DalaDev.NativeBuild.FailureClassifier` remediation/details as needed so Gradle-surfaced missing `libdala_beam.a` errors also point to the Dala build script/exact prerequisite command. Verify with `mix test test/dala_dev/native_build/failure_classifier_test.exs`.
- [x] 3.2 Run focused regression tests for native build and failure classifier (`mix test test/dala_dev/native_build_test.exs test/dala_dev/native_build/failure_classifier_test.exs`) and confirm they pass.
