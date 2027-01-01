# Proposal

## Why

`mix dala.build` can fail before the native build starts when a required Android Dala Rust static library (`libdala_beam.a`) is missing, even though the local prerequisites needed to build it are already present. The preflight/doctor check reports the missing artifact as an error, but there is no explicit prebuild command to produce missing native artifacts, and the fix path is split across doctor messaging and internal build logic.

## What Changes

- Add a new `mix dala.prebuild` command that detects and prebuilds missing native build artifacts required by the selected platform(s), starting with Android Dala Rust static libraries (`libdala_beam.a` for required ABIs).
- Make `mix dala.prebuild` the canonical prebuild entry point for this workflow: `mix dala.build` and `mix dala.deploy --native` invoke the same prebuild step before native build/preflight failure on auto-fixable missing-artifact cases.
- Run native prebuild during `mix dala.install` (after project/path setup and OTP cache setup) so a freshly installed project can prepare required native artifacts when prerequisites are available.
- Keep `mix dala.doctor` read-only (no auto-build), but update its missing-artifact remediation to point to `mix dala.prebuild` (and keep manual/build commands as needed).
- Define prebuild reporting/exit behavior so missing prerequisites or build failures return actionable diagnostics, while already-present artifacts are reported as up-to-date.
- Scope initial implementation to native artifacts required by Dala native builds, with Android Rust libraries as the first supported artifact and an extensible structure for additional missing-native-artifact prebuilds.

## Capabilities

### New Capabilities
- `native-artifact-prebuild`: Explicit detection and prebuild of missing native build artifacts (starting with Android Dala Rust libraries) via `mix dala.prebuild`, with install/build/deploy integration and doctor remediation guidance.

### Modified Capabilities
- `environment-doctor`: Doctor remains read-only for missing prebuildable native artifacts, but remediation points to `mix dala.prebuild` as the canonical prebuild action.

## Impact

- New Mix task: `lib/mix/tasks/dala.prebuild.ex` (name/CLI per final design).
- Prebuild orchestration/API: likely `lib/dala_dev/native_build.ex`, `lib/dala_dev/native_build/android_rust.ex`, and/or a small dedicated `DalaDev` prebuild module for reuse.
- Build/deploy integration: `lib/mix/tasks/dala.build.ex`, `lib/mix/tasks/dala.deploy.ex` (and any shared native-build invocation path they use).
- Install integration: `lib/mix/tasks/dala.install.ex`.
- Doctor remediation messaging (read-only behavior preserved): `lib/dala_dev/doctor.ex` and/or Android Rust readiness issue remediation.
- Tests: Mix task tests for `dala.prebuild`/build/deploy/install integration and doctor remediation/message expectations; native-build/android-rust unit tests as needed.
- User-facing docs/guides/AGENTS command references may need updates for the new command.
