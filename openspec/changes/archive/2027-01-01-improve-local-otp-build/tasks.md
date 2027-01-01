# Tasks

## 1. Release script and build-plan wiring

- [x] 1.1 Add `scripts/release/xcompile_ios_sim.sh` for iOS simulator (aarch64-apple-iossimulator) modeled after `xcompile_ios_device.sh` but without device-only sandbox patches; make it executable and verify the script exists and references the simulator xcomp config/release root.
- [x] 1.2 Update `DalaDev.OtpDownloader` local build planning so `android-arm64`, `android-arm32`, and `ios-sim` run end-to-end xcompile + tarball scripts (and `ios-device` keeps xcompile + tarball), with refresh build as default (no skip-xcompile shortcut for explicit builds); add/adjust unit tests that assert the planned scripts/preflight for all four targets.
- [x] 1.3 Update `scripts/release/README.md` to document the iOS simulator xcompile script and the end-to-end local build flow for Android/iOS simulator targets; verify the documented script names match files under `scripts/release/` and that `mix.exs` package files include required release scripts (`scripts/release/**/*`) so users can build locally without pulling the `dala_dev` repo.

## 2. `mix dala.otp build` cache control

- [x] 2.1 Extend `DalaDev.OtpDownloader.build/2` to accept a cache-install option (default enabled). When disabled (`--no-cache` path), build/package the tarball but skip cache extraction/install and return/report the tarball path; when enabled, preserve existing cache-install behavior. Add/adjust `OtpDownloader` tests covering both modes.
- [x] 2.2 Update `mix dala.otp build` (`Mix.Tasks.Dala.Otp`) to accept `--no-cache`, pass the option through, and print clear success output for cached vs no-cache results; update task moduledoc/usage text. Add/adjust mix task tests for `--no-cache` parsing/behavior.
- [x] 2.3 Run focused tests for OTP runtime build/package workflows (at minimum the touched `test/dala_dev/otp_downloader_*` and `test/mix/tasks/dala_otp_test.exs`) and verify they pass.

## Workflow follow-up

- When implementation is ready for review, use `openspec-apply-change` to implement these tasks in a separate work step.
- After implementation and verification, archive the change with the OpenSpec archive workflow if requested.
