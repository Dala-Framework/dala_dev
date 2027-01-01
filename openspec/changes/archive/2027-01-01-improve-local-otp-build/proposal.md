# Proposal

## Why

`mix dala.otp build` exists but is not fully end-to-end for local OTP framework builds: Android (`android-arm64`, `android-arm32`) and iOS simulator (`ios-sim`) plans only package an already-prepared release directory, while iOS device can cross-compile from source. Local development needs one reliable, refreshable build flow per target that produces a runtime from OTP source and (by default) installs it into the normal Dala cache.

## What Changes

- Keep the existing `mix dala.otp build --target <id>` command name/entry point.
- Make local OTP build end-to-end from OTP source for all supported targets: `android-arm64`, `android-arm32`, `ios-sim`, `ios-device` (cross-compile/build + package).
- Make local build a refresh build: rerun the target build/xcompile steps instead of treating an existing release directory as sufficient packaging-only input.
- Keep default behavior as auto-add to local cache (`~/.dala/cache/<otp-target>`); add `--no-cache` to build/package the tarball but skip cache extraction/install.
- Add missing local build script support needed for end-to-end iOS simulator builds (and wire Android/iOS sim build plans to xcompile scripts).
- Keep existing OTP source/script override options (`--source`, `--scripts-dir`, `--out-dir`, release-dir overrides) working.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities
- `otp-runtime-package-management`: extend the explicit OTP build workflow to be end-to-end/refreshable for all supported targets and support `--no-cache` (default still caches the built runtime).

## Impact

- Affected code: `lib/mix/tasks/dala.otp.ex`, `lib/dala_dev/otp_downloader.ex` (build plan/preflight/run/cache behavior), and related tests.
- Affected scripts/packaging: `scripts/release/` (add iOS simulator xcompile script; ensure build plans invoke Android/iOS sim xcompile + tarball scripts; keep scripts discoverable in packaged `dala_dev`).
- Affected docs/guidance: `scripts/release/README.md` and/or task docs as needed for the new flag and end-to-end local build flow.
- No API breaking change expected; existing command name remains.
