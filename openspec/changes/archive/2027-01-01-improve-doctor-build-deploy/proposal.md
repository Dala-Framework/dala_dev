# Proposal

## Why

`mix dala.doctor`, native builds, and `mix dala.deploy` have shared diagnostics, but the daily workflow still has gaps: doctor does not validate native-build readiness (Android Rust/NDK targets, iOS signing/build inputs) and deploy preflight is not mode-aware, `mix dala.deploy --native` couples native compilation with device install/OTP runtime push so builds cannot run without a connected device, and there is no standalone native build command with the same structured reporting. These gaps make build failures harder to predict and make CI/local artifact builds unnecessarily device-dependent.

## What Changes

- Add a standalone `mix dala.build` task for native builds that runs the same structured native-build pipeline as deploy, reports per-platform/target results (human/quiet/JSON), and can build artifacts without requiring device install or BEAM deploy.
- Refactor native build orchestration so "build artifact", "install/provision runtime on device", and "deploy BEAMs" are explicit stages; `mix dala.deploy --native` reuses the build result and then performs device install/push/deploy steps with clear stage reporting.
- Make deploy preflight mode-aware: fast deploy validates deploy prerequisites, native deploy validates native-build prerequisites for requested platforms, and build validates build prerequisites; preflight reuses doctor check IDs/remediation.
- Extend doctor/build diagnostics to cover native build readiness (Android Gradle/SDK/JDK, Android Rust static libs + Rust/NDK/cargo/target prerequisites, iOS toolchain/scaffold/signing/profile/runtime-cache inputs) with actionable remediation and stable IDs.
- Improve deploy/build task UX: consistent `--json`/`--quiet`/`--verbose` behavior, clear dry-run plan (including build/install/deploy stages and target selection), structured failure when dependency fetch/build preparation fails, and no misleading success when a requested build or target stage fails.

## Capabilities

### New Capabilities

<!-- None. The change extends existing doctor/build/deploy capabilities. -->

### Modified Capabilities
- `environment-doctor`: cover native-build readiness checks and mode-aware preflight selection for build/deploy/connect workflows.
- `native-build-diagnostics`: support standalone native build execution/reporting and separate build-artifact outcomes from device install/provision stages.
- `hot-deploy-workflow`: make deploy consume standalone build results, report build/install/deploy plan and stage outcomes clearly, and keep dry-run/preflight behavior side-effect free and mode-aware.

## Impact

- Affected code: `lib/mix/tasks/dala.build.ex` (new), `lib/mix/tasks/dala.deploy.ex`, `lib/mix/tasks/dala.doctor.ex`, `lib/dala_dev/doctor.ex`, `lib/dala_dev/doctor/report.ex`, `lib/dala_dev/native_build.ex`, `lib/dala_dev/native_build/*`, `lib/dala_dev/build/*`, `lib/dala_dev/deployer.ex`, `lib/dala_dev/deploy/*`, `lib/dala_dev/cli.ex`, `lib/dala_dev/output.ex`.
- Affected tests: `test/dala_dev/doctor_*`, `test/dala_dev/native_build_*`, `test/dala_dev/deployer_*`, `test/mix/tasks/dala.doctor_*`, `test/mix/tasks/dala.deploy_*`, and new `test/mix/tasks/dala.build_*` coverage.
- User-facing behavior: new `mix dala.build` command; `mix dala.deploy --native` keeps native deploy behavior but gains clearer staging and can rely on build artifacts; doctor gains native-readiness diagnostics and preflight alignment.
- Dependencies/systems: Android SDK/Gradle/JDK/NDK/cargo/rustup targets, Xcode/iOS signing/provisioning, existing OTP/runtime caches.
- No breaking API intended; CLI additions are additive and existing structured diagnostic fields remain stable.
