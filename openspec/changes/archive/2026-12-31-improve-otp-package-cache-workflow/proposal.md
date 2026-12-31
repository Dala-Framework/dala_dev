# Proposal

## Why

Prebuilt mobile OTP runtime delivery is functional but awkward when users need to work offline, use a local tarball, or build runtimes themselves: the current flow relies on implicit download-fallback behavior and environment variables (`DALA_OTP_LOCAL_TARBALL_DIR`, `DALA_OTP_SOURCE`, `DALA_OTP_LOCAL_BUILD_FALLBACK`, etc.), and `mix dala.cache` does not manage OTP runtime packages. A first-class, explicit package/cache workflow will make self-build and local-cache use discoverable and reliable for all supported OTP targets.

## What Changes

- Add a first-class Mix task surface for OTP runtime package/cache management (targeted at Android arm64, Android arm32, iOS simulator, iOS device) with explicit commands for status/list, import, build, and clear.
- Add an explicit self-build workflow that builds/packages an OTP runtime tarball from a user-provided OTP source into the Dala OTP cache, with target selection, preflight checks, and clear progress/error reporting; it may orchestrate existing `scripts/release/*` scripts internally while exposing a unified user-facing flow.
- Add local tarball import and local tarball selection flows (CLI flags/options and/or task arguments) so users can use an existing tarball without relying only on env vars.
- Add OTP-runtime cache visibility/management (show cached/valid/missing state per target; clear selected target caches) through the new task surface.
- Keep existing environment-variable controls and download fallback behavior working for backward compatibility.
- Improve user-facing guidance/errors so install/deploy/build paths point to the new explicit workflow when OTP provisioning fails.

## Capabilities

### New Capabilities
- `otp-runtime-package-management`: User-facing management of prebuilt/local/built OTP runtime packages and cache entries across supported mobile targets, including status inspection, local tarball import/selection, explicit self-build packaging, and target-scoped cache clearing.

### Modified Capabilities
- None.

## Impact

- Affected code: `lib/dala_dev/otp_downloader.ex`, `lib/mix/tasks/dala.install.ex`, `lib/mix/tasks/dala.cache.ex` (or a new OTP-focused Mix task module/namespace), `lib/dala_dev/native_build.ex`, and related CLI/config/path helpers.
- Affected UX/API surface: new Mix task command(s)/flags for OTP package management; existing env vars remain supported (`DALA_OTP_LOCAL_TARBALL_DIR`, `DALA_OTP_LOCAL_OUT_DIR`, `DALA_OTP_SOURCE`, `DALA_OTP_LOCAL_BUILD_FALLBACK`, `DALA_CACHE_DIR`, `DALA_OTP_ARCHIVE_EXT`).
- Affected systems: local filesystem cache under Dala cache dir, local OTP source/build prerequisites, existing release scripts in `scripts/release/`, and install/deploy diagnostics that reference OTP provisioning.
- Compatibility: no breaking change intended; existing automatic download and fallback flows continue to work.
