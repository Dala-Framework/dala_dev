# Tasks

## 1. Shared diagnostics, output contract, and evidence capture

- [x] 1.1 Add `DalaDev.Diagnostic` (fields, constructors, `to_map/1`) and `DalaDev.Diagnostics` aggregation/render/exit helpers with stable ids, severities, remediation, and structured data; verify with new unit tests in `test/dala_dev/diagnostics_test.exs` covering JSON-ready maps, severity counts, `any_error?/1`, and warning-only success.
- [x] 1.2 Extend `DalaDev.Output` and `DalaDev.CLI.configure_output/1` for `--verbose`, errors-only quiet mode, single-document JSON on stdout, stderr routing for human progress in JSON mode, and non-zero `Mix.Error` on errors; verify with new `test/dala_dev/output_modes_test.exs` tests for human, quiet, verbose, JSON parseability, warning-only exit, and failure exit.
- [x] 1.3 Implement the shared command evidence runner with injectable executor, missing-executable diagnostics, bounded output tail, full `.dala/logs/` artifact writing, and retention pruning; verify with unit tests using a fake executor for success, non-zero exit, missing executable, truncated excerpt, log path, and retention count.
- [x] 1.4 Document the output/exit-code contract, diagnostic identifiers, and JSON fields in `README.md` and `guides/dala_commands.md`; verify the documented flags exist in task option parsing and the output-mode tests pass.

## 2. Doctor structured checks and reusable preflight

- [x] 2.1 Refactor `DalaDev.Doctor` into a grouped report of structured diagnostics with stable ids while preserving existing human sections, `Doctor.run/1` failure behavior, and process-dictionary test seams; verify existing doctor tests pass and add report-structure assertions in `test/dala_dev/doctor_test.exs`.
- [x] 2.2 Parse `mix dala.doctor` options for `--json`, `--quiet`, `--verbose`, and `--section <name>`; reject unknown sections with the valid names; verify in `test/mix/tasks/dala.doctor_test.exs` with JSON stdout parsing, focused section execution, verbose command evidence, and non-zero failure exit.
- [x] 2.3 Wrap configuration and project file reads so malformed `dala.exs` and unreadable project metadata become error diagnostics with remediation while remaining independent sections still run; verify with fault-injection tests in `test/dala_dev/doctor_robustness_test.exs` asserting no exception, reported file/reason, and continued output.
- [x] 2.4 Add missing doctor checks for `elixir_lib` validity, Android/iOS build toolchains, Android/iOS simulator/iOS device OTP cache structure and schema (reusing `OtpDownloader` checks), `.tool-versions` toolchain expectations, and tool health; verify each check's pass/warn/fail cases with injected executable/system-command seams in `test/dala_dev/doctor_checks_test.exs`.
- [x] 2.5 Expose `Doctor.preflight/2` returning selected grouped diagnostics without printing, filtered by requested platforms; verify with tests for healthy projects, error selection, warning-only selection, and platform filtering in `test/dala_dev/doctor_preflight_test.exs`.
- [x] 2.6 Update doctor documentation in `README.md` and `guides/dala_commands.md` with the new flags, section names, check ids, and a JSON example; verify the example fields match the doctor JSON test output and the doctor test files pass.

## 3. Native build structured outcomes and failure classification

- [x] 3.1 Add structured native build result types and a report entry point (per-platform platform, target, status, stage, diagnostic, log path) while keeping `build_all/1` as a boolean compatibility wrapper; verify in new `test/dala_dev/native_build_report_test.exs` that ok/error/skipped platforms are distinct and the wrapper still returns booleans.
- [x] 3.2 Route Gradle, `ios/build.sh`, and physical-device build script execution through the evidence runner with stage tagging (`:gradle`, `:build_script`, etc.) and log paths; verify with an injected fake executor that failures report exit code, output excerpt, log path, and stage.
- [x] 3.3 Implement pure failure classifiers for Android toolchain/SDK/`local.properties`/Java/Gradle/APK-install failures and iOS Xcode/signing/provisioning failures (reusing `Provision.diagnose_xcodebuild_failure/1`), with a generic rerun-command fallback; verify with table-driven classifier tests covering each known pattern and an unrecognized failure.
- [x] 3.4 Return per-device APK install outcomes, stop OTP push for failed installs, and make explicitly requested platform toolchain absence an error while implicit platform skips stay visibly skipped; verify with fake runner/discovery tests in `test/dala_dev/native_build_report_test.exs` covering partial install failure and explicit/implicit platform requests.
- [x] 3.5 Make native build reports JSON-serializable (including diagnostics, remediation, and log paths) for consumption by deploy and release callers; verify with `Diagnostic.to_map/1`-based assertions and update `guides/dala_commands.md` build error guidance; confirm native build report tests pass.

## 4. Deploy reporting, dry-run, preflight, and JSON

- [x] 4.1 Add a structured deploy report per usable and skipped target with stage-tagged diagnostics, expose `Deployer.deploy_all_report/1`, and adapt `deploy_all/1` to preserve its existing `{deployed, failed}` return shape; verify with new `test/dala_dev/deployer_report_test.exs` covering success, failure, skipped, and legacy wrapper results.
- [x] 4.2 Handle discovery/filtering explicitly: report unauthorized, offline, and app-missing targets as skipped with remediation, error on unknown `--device` with available ids, and fail when no usable target remains; verify with mocked discovery/filter tests in `test/dala_dev/deployer_discovery_test.exs`.
- [x] 4.3 Make Android and iOS deploy stages check all external command results (app checks, stdlib sync, beam flags, priv push, restart/launch, dist push), classify missing executables, and surface non-fatal failures as diagnostics instead of discarding them; verify with injected command seams in `test/dala_dev/deploy_android_test.exs` and `test/dala_dev/deploy_ios_test.exs`.
- [x] 4.4 Move `--dry-run` handling before `deps.get`, compilation, beam-flag persistence, and device commands, and render targets, skipped devices, native build plan, and would-save beam flags without writing `dala.exs`; verify in `test/mix/tasks/dala.deploy_dry_run_test.exs` with assertions on command hooks not called, `dala.exs` unchanged, and plan content.
- [x] 4.5 Run platform-appropriate `Doctor.preflight/2` checks before native builds/device mutations using an injectable task preflight hook, aborting with remediation on errors and continuing with warnings; verify with tests that a preflight error stops before build/device commands and a warning does not abort.
- [x] 4.6 Emit a single valid JSON deploy document (including preflight diagnostics, skipped targets, build report for `--native`, per-device results, and exit status), keep human progress off stdout in JSON mode, and exit non-zero on any failed target or build error; verify with JSON-parsing tests for success, partial failure, native build failure, and missing-device cases.
- [x] 4.7 Document deploy preflight, skipped-target handling, side-effect-free dry-run, exit codes, and JSON fields in `README.md` and `guides/dala_commands.md`; verify documented examples match task options and the deploy test suite passes.

## 5. Connect selection, detailed failures, output, and exit status

- [x] 5.1 Add and parse `--device <id>`, `--timeout <seconds>`, `--json`, `--quiet`, and `--verbose` on `mix dala.connect`, validating positive timeouts and node-name shape; verify in `test/mix/tasks/dala.connect_test.exs` for valid passes, invalid values, and help/usage text.
- [x] 5.2 Add a structured connect report with connected, failed, and skipped device entries plus diagnostics, expose `Connector.connect_all_report/1`, and keep `connect_all/1` and existing hook options as compatibility wrappers; verify with new `test/dala_dev/connector_report_test.exs` covering each outcome and hook compatibility.
- [x] 5.3 Run connect preflight before tunneling/restarting, filter discovered devices by `--device`, report unauthorized devices as skipped with remediation, error on unknown device filters listing available ids, and fail when no usable device remains; verify with injected discovery/preflight hooks in `test/dala_dev/connector_selection_test.exs`.
- [x] 5.4 Honor `--name` when starting local distribution, warn without failing when distribution is already running under another name, and preserve `handle_dist_start` compatibility; verify with tests for fresh start, existing-node mismatch, and distribution start failure diagnostics.
- [x] 5.5 Capture tunnel setup, app restart/launch, and node-wait outcomes per phase (discovery, tunnel, restart/launch, distribution, wait) with exit codes/output excerpts and platform-specific timeout/config remediation; verify with fake restart/tunnel/wait tests in `test/dala_dev/connector_failures_test.exs`.
- [x] 5.6 Render connect results in human, quiet, and JSON modes, skip IEx on JSON, exit non-zero when zero device nodes connect (including no devices/skipped-only), exit zero on partial success with failure details, and preserve the existing IEx handoff; verify in `test/mix/tasks/dala.connect_test.exs`.
- [x] 5.7 Document connect flags, phase diagnostics, JSON output, and exit behavior in `README.md` and `guides/dala_commands.md`; verify documented examples match task options and the connect tests pass.

## 6. Cross-command integration verification

- [x] 6.1 Run the full unit suite (`mix test --exclude integration`) and verify all tests pass, including the new diagnostics, doctor, build, deploy, and connect tests.
- [x] 6.2 Compile with warnings as errors (`mix compile --warnings-as-errors`) and verify no new compile-time regex literals were introduced in touched files (grep for `~r` in changed modules).
- [x] 6.3 Smoke-test non-mutating JSON flows and verify output parses and honors quiet/dry-run contracts: `mix dala.doctor --json`, `mix dala.deploy --native --dry-run --json`, and `mix dala.connect --device DEFINITELY_NOT_A_DEVICE --json` (expect non-zero connect exit without tunnel/restart commands).

## Workflow follow-up

- Archive the change after review and implementation verification are complete.
- Verify the archived specs and updated capability docs reflect the delivered behavior.
