# Proposal

## Why

`mix dala.deploy` (including `--native`), `mix dala.connect`, and `mix dala.doctor` are the daily feedback loop, but today they lose the information needed to recover from failures. Native builds report generic text such as "Gradle failed — scroll up for errors" or "build.sh failed — check output above"; deploy silently drops unauthorized Android devices, can report success after an APK install or app launch failed, and `--dry-run` still runs dependency fetching and compilation; connect ignores `--name` when starting local distribution, has no device filter or configurable timeout, and reports every wait failure as a bare timeout; doctor cannot emit JSON, crashes on malformed `dala.exs`, and misses checks for configuration/runtime files that native builds require. The same underlying problem appears in all four commands: errors are not collected into a structured, actionable result, and output/exit-code conventions are inconsistent across them.

## What Changes

- Introduce a shared structured diagnostic model (stable check id, severity, summary, detail, remediation, optional log artifact path) and consistent renderers for human, `--quiet`, and `--json` output with stable exit codes.
- Make `mix dala.doctor` report structured, machine-readable checks; support `--json`, `--quiet`, `--verbose`, and section/check filtering; handle malformed `dala.exs` and unreadable project files as reported failures instead of crashes; add missing checks (for example `elixir_lib`, physical iOS device OTP cache and schema validity, project toolchain expectations, adb/xcrun/emulator tool health) and include underlying command output when verbose.
- Reuse doctor checks as preflight checks in build/deploy/connect so missing tools, invalid config, missing runtimes, and missing device prerequisites fail early with the same remediation text.
- Improve native build reporting: capture bounded output tails and write full build logs to a stable artifact path, classify common Gradle/Android SDK/Java/Xcode/signing failures with actionable hints, return structured per-platform results instead of a single boolean, and report skipped or partially failed platforms (including APK install failures) as such instead of success.
- Improve deploy: show resolved targets and skipped devices (unauthorized, offline, missing app) with reasons and fixes; report per-device stage/method/error and remediation; return non-zero when any targeted device fails; make `--dry-run` side-effect free and include the native build and beam-flags plan; make `--json` output contain only valid JSON (`build` and `deploy` sections); handle missing executables as structured errors.
- Improve connect: honor `--name` for the local distribution node, add `--device <id>` and `--timeout <seconds>`, skip unauthorized devices with an explicit reason, capture app restart/launch exit codes and distribution failures per device/phase, classify common Android/iOS causes with remediation, support `--json`/`--quiet`, and exit non-zero when devices were found but none connected. Preserve the existing IEx handoff behavior.
- Keep task help text and existing CLI flags compatible where possible; new flags are additive.

## Capabilities

### New Capabilities
- `diagnostics-reporting`: shared structured diagnostic/check result model, human/quiet/JSON rendering, log artifact references, and exit-code conventions used by build, deploy, connect, and doctor.
- `environment-doctor`: `mix dala.doctor` check coverage, robustness to malformed inputs, filtering/verbosity options, machine-readable output, and reuse of its checks as preflight diagnostics.
- `native-build-diagnostics`: capture, classification, and structured reporting of native build failures and per-platform/skip/install outcomes.

### Modified Capabilities
- `hot-deploy-workflow`: target visibility now includes skipped/unavailable targets and reasons; deploy failures report per-device stage and recovery; dry-run is side-effect free and shows the full plan; JSON summaries include build and deploy results.
- `device-connect-session`: connect gains device selection, timeout, local node naming, detailed per-device failure diagnostics, machine-readable output, and failure exit status while preserving the existing IEx handoff requirement.

## Impact

- Affected code: `lib/dala_dev/doctor.ex`, `lib/mix/tasks/dala.doctor.ex`, `lib/mix/tasks/dala.deploy.ex`, `lib/mix/tasks/dala.connect.ex`, `lib/dala_dev/native_build.ex`, `lib/dala_dev/deployer.ex`, `lib/dala_dev/connector.ex`, `lib/dala_dev/deploy/android.ex`, `lib/dala_dev/deploy/ios.ex`, `lib/dala_dev/discovery/*`, `lib/dala_dev/output.ex`, `lib/dala_dev/cli.ex`, and new diagnostic/output helper modules under `lib/dala_dev/`.
- Test impact: new tests under `test/dala_dev/` and `test/mix/tasks/` for structured diagnostics, output modes, build failure classification, deploy result reporting, dry-run side-effect freedom, connect options/failure handling, and doctor robustness/JSON output.
- User-facing behavior: all four commands gain consistent diagnostics and exit codes; connect and doctor gain new additive flags; deploy `--json` becomes valid JSON; build/deploy failures include much more actionable detail.
- No dependency changes or breaking API changes expected. Existing public test seams should remain available and new seams should be added where needed for deterministic tests.
