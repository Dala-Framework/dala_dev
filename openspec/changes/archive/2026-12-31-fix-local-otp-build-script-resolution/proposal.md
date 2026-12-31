# Proposal

## Why

`mix dala.otp build` fails when `dala_dev` is used as a dependency in another project because local OTP release scripts are resolved only from `Application.app_dir(:dala_dev)/scripts/release` or `cwd/scripts/release`, and the `scripts/release` directory is not distributed in the Hex package. This blocks local OTP runtime builds outside a `dala_dev` source checkout, including the reported iOS device build flow.

## What Changes

- Distribute the OTP release scripts required by local OTP build/package workflows in the published package so they are available when `dala_dev` is installed as a dependency.
- Make local OTP build script resolution discoverable from a `dala_dev` dependency/source installation (not only the current working directory or build-app dir), while preserving explicit `--scripts-dir` and existing fallbacks.
- Add/adjust tests for script resolution and package-file distribution expectations.
- Keep environment-variable and explicit CLI overrides (`--scripts-dir`, `DALA_OTP_*`) behavior intact.

## Capabilities

### New Capabilities

- (none)

### Modified Capabilities

- `otp-runtime-package-management`: The local OTP build workflow must be able to locate distributed release scripts when `dala_dev` is consumed as a dependency (not only from a source checkout cwd), and the package must ship the scripts required for local build.

## Impact

- Affected code: `lib/dala_dev/otp_downloader.ex` (`resolve_scripts_dir/1` / local build plan), `mix.exs` package file manifest, and OTP build task/docs/tests as needed.
- Affected assets: `scripts/release/*` (shell/python release helpers) become package-distributed build assets; `__pycache__`/generated junk must remain excluded.
- APIs/CLI: no new CLI flags; existing `mix dala.otp build --scripts-dir ...` continues to work.
- Systems: Hex package contents and local OTP source-build workflows used by `mix dala.otp build` and automatic local fallback.
