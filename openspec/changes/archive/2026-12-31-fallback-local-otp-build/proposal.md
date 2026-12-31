# Proposal

## Why

`DalaDev.OtpDownloader` only downloads prebuilt mobile OTP runtimes from GitHub releases. When a release asset is missing or unavailable (for example HTTP 404 for `otp-ios-device-<hash>.tar.gz`), native builds fail with "Failed to prepare OTP runtime" even though this repo already contains local OTP cross-compile/tarball scripts under `scripts/release/`. Users need a local-build fallback so development can continue when prebuilt artifacts are unavailable.

## What Changes

- Add a local-build fallback for mobile OTP runtime provisioning when prebuilt download fails, covering all prebuilt targets (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`).
- Make the fallback enabled by default, with an explicit opt-out/opt-in control (environment/config) so users can disable or force the behavior.
- When fallback runs, build/package the runtime from a local OTP source checkout using the repo's release scripts/workflow and place the resulting runtime into the normal `~/.dala/cache/` OTP directory expected by existing build flows.
- If download fails and local fallback is disabled or cannot run (missing OTP source, missing toolchain, script failure, etc.), return an actionable diagnostic that includes the original download error and the local-build prerequisite/remediation.

## Capabilities

### New Capabilities

- `local-otp-runtime-build`: Provision mobile OTP runtimes by building locally from an OTP source checkout when prebuilt download is unavailable, with cache placement and actionable failure diagnostics.

### Modified Capabilities

<!-- None. Existing native-build/doctor diagnostics requirements remain valid; this change adds OTP provisioning behavior and improves failure outcomes without changing their requirement text. -->

## Impact

- Affected code: `lib/dala_dev/otp_downloader.ex` (fallback orchestration), possibly a small helper module for local build invocation, `lib/dala_dev/native_build.ex` / diagnostics plumbing as needed for actionable errors, and tests for downloader/build fallback behavior.
- Affected external inputs: local OTP source checkout (default `~/code/otp`, overridable), local toolchains/Xcode/NDK as required by target, and existing `scripts/release/*` build/tarball scripts.
- No breaking API changes expected; existing download-first behavior remains when download succeeds.
- Assumptions (to confirm during implementation): "explicitly enabled (default is enabled)" means fallback is on by default and can be explicitly disabled; local-build fallback uses the existing release-script workflow and may require platform-specific prerequisites already documented in `build_release.md`.
