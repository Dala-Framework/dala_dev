# Tasks

## 1. Doctor preflight modes and native readiness

- [x] 1.1 Update `DalaDev.Doctor.preflight/2` selection so fast deploy uses deploy-scoped checks, native build/deploy uses native-build checks for requested platforms, and connect remains connect-scoped; verify with `test/dala_dev/doctor_preflight_test.exs` covering mode/platform selection.
- [x] 1.2 Add doctor Build/Tools diagnostics for native-build readiness (Android Gradle wrapper/toolchain inputs, Android Rust static libs plus cargo/rustup target/NDK prerequisites when Android native build is selected, iOS scaffold/Xcode and physical signing/profile inputs when relevant) with stable `doctor.*` IDs and remediation; verify with `test/dala_dev/doctor_checks_test.exs`.
- [x] 1.3 Wire doctor section/filtering and JSON/human output to include the new readiness diagnostics without regressing existing sections; verify with `mix test test/dala_dev/doctor_test.exs test/dala_dev/doctor_report_test.exs test/dala_dev/doctor_robustness_test.exs test/mix/tasks/dala.doctor_test.exs`.

## 2. Native build orchestration and build-only stages

- [x] 2.1 Refactor `DalaDev.NativeBuild` (and helpers under `lib/dala_dev/native_build/` / `lib/dala_dev/build/`) to separate artifact-build, device install, and device runtime-provision stages behind explicit options (build-only vs deploy-native install); verify Android debug build-only can produce an APK result without `adb devices`/install when no install is requested via `test/dala_dev/native_build_report_test.exs`.
- [x] 2.2 Keep Android deploy-native behavior by running install/OTP push only when requested and reporting install/provision failures as distinct stage results; verify existing Android install-failure and OTP-push cases in `test/dala_dev/native_build_report_test.exs`.
- [x] 2.3 Add build-only handling for iOS targets (simulator artifact build and physical sign/build without device install when not requested, including generated `build_device.sh` mode/flag as needed) while preserving deploy-native install behavior; verify with `test/dala_dev/native_build_test.exs` and `test/dala_dev/native_build_report_test.exs`.
- [x] 2.4 Ensure native build preflight/reporting surfaces missing native prerequisites (including Android Rust/NDK/cargo readiness) consistently with doctor IDs/remediation; verify with `mix test test/dala_dev/native_build_report_test.exs test/dala_dev/native_build/failure_classifier_test.exs test/dala_dev/native_build/android_rust_test.exs`.

## 3. Standalone native build command

- [x] 3.1 Add `mix dala.build` with platform/target/output flags (`--android`, `--ios`, `--device`, `--all`, release/profile options as supported, `--json`, `--quiet`, `--verbose`) that runs build-scoped preflight and calls build-only `NativeBuild.build_all_report/1`; verify with a new `test/mix/tasks/dala.build_task_test.exs`.
- [x] 3.2 Render human/quiet/JSON build results and exit non-zero on error diagnostics (including preflight/build failures); verify JSON stdout is a single document and quiet mode suppresses non-error output in `test/mix/tasks/dala.build_task_test.exs`.
- [x] 3.3 Update command docs/help (`lib/mix/tasks/dala.build.ex` moduledoc, `README.md`, `guides/dala_commands.md`) to document build-only usage and deploy-native relationship; verify documented command examples/options match task switches.

## 4. Deploy integration and dry-run/preparation failures

- [x] 4.1 Update `mix dala.deploy` to use deploy-scoped preflight for fast deploy and native-build preflight for `--native`, and to reuse the shared native build stage before BEAM deploy; verify with `test/mix/tasks/dala.deploy_dry_run_test.exs` and deploy task tests.
- [x] 4.2 Make dependency-fetch/preparation failures structured (command, exit/error detail, remediation) and stop before compile/build/deploy; verify with a deploy task test that simulates `mix deps.get` failure.
- [x] 4.3 Make `--dry-run` report the staged native plan (build, requested install/provision, BEAM deploy) and selected targets without side effects; verify with `test/mix/tasks/dala.deploy_dry_run_test.exs` including JSON output.
- [x] 4.4 Preserve deploy JSON/report semantics (preflight/build/deploy sections, non-zero on errors) after build/install stage separation; verify with `mix test test/mix/tasks/dala.deploy_dry_run_test.exs test/dala_dev/deployer_report_test.exs test/dala_dev/deployer_deploy_all_test.exs`.

## 5. Integration verification

- [x] 5.1 Run focused regression tests for touched areas: `mix test test/dala_dev/doctor_checks_test.exs test/dala_dev/doctor_preflight_test.exs test/dala_dev/native_build_report_test.exs test/dala_dev/native_build_test.exs test/mix/tasks/dala.doctor_test.exs test/mix/tasks/dala.deploy_dry_run_test.exs` (and new build task tests) and confirm all pass.
- [x] 5.2 Run `mix format` on changed files and `mix compile --warnings-as-errors` to confirm no warnings/regressions in touched modules.

## Workflow follow-up

- Review the change with `openspec status --change "improve-doctor-build-deploy"` and run `openspec instructions apply --change "improve-doctor-build-deploy"` when implementation is explicitly requested.
- Archive the change after implementation and review requirements are satisfied.
