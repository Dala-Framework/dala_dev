# Design

## Context

See `proposal.md` - Why. `DalaDev.OtpDownloader.ensure*/0,1` (`lib/dala_dev/otp_downloader.ex`) currently validates `~/.dala/cache/<otp-name>` (`DALA_CACHE_DIR` overrides base) and, when missing/invalid, downloads `https://github.com/Dala-Framework/dala/releases/download/otp-<hash>/<tarball>` then extracts it. `DalaDev.NativeBuild.ensure_otp/3` maps download failures to `build.<platform>.otp` diagnostics with network/remediation text. The repo already contains local packaging/build scripts in `scripts/release/` (`xcompile_ios_device.sh`, `tarball_*.sh`, `_lib.sh`) that stage from a local OTP source checkout (`OTP_SRC`, default `~/code/otp`) and produce `otp-*-<hash>.tar.gz` artifacts with the layout expected by the cache. Packaging scripts assume platform install dirs exist (except iOS device has a dedicated xcompile script); full cross-compile prerequisites are documented in `build_release.md`.

## Goals / Non-Goals

**Goals:**
- On prebuilt download failure, attempt local OTP runtime provisioning when fallback is enabled (default enabled).
- Support all prebuilt targets: `android-arm64`, `android-arm32`, `ios-sim`, `ios-device`.
- Reuse the normal cache dir/name so existing NativeBuild/doctor flows work unchanged after success.
- Return actionable diagnostics that include both the original download error and local-build prerequisite/failure details.

**Non-Goals:**
- Reworking OTP hash/version selection or GitHub release publishing.
- Guaranteeing fully unattended cross-compilation on machines missing OTP source/toolchains/install dirs.
- Adding a new UI; control is env/config driven.

## Decisions

- **Fallback control (default enabled).** Add an explicit env control (proposed name: `DALA_OTP_LOCAL_BUILD_FALLBACK`; accepted values `0/false` disabled, `1/true` enabled). Default is enabled when unset, matching "explicitly enabled (default is enabled)". Alternative: disabled by default - rejected because the reported 404 blocks builds by default.

- **Fallback point in OtpDownloader.** Keep download-first behavior. In the ensure/download path, when download/extract fails and fallback is enabled, invoke a local-provisioning step before returning error. Alternative: try local before download - rejected because prebuilt download is the fast/common path.

- **Local provisioning strategy.** Resolve a local tarball/runtime source in order: (1) existing valid cache (already handled), (2) existing local tarball matching the expected name in known locations (`DALA_OTP_LOCAL_TARBALL_DIR`, script `OUT_DIR` default `/tmp`, cache base), extract into cache; (3) run repo release scripts to produce the tarball, then extract into cache. This uses existing script contracts and keeps cache layout unchanged. Alternative: copy script logic into Elixir - rejected as duplication and drift risk.

- **Script mapping per target.**
  - `android-arm64` -> `scripts/release/tarball_android_arm64.sh`
  - `android-arm32` -> `scripts/release/tarball_android_arm32.sh`
  - `ios-sim` -> `scripts/release/tarball_ios_sim.sh`
  - `ios-device` -> `scripts/release/xcompile_ios_device.sh` (when install output missing and source present) then `scripts/release/tarball_ios_device.sh`
  Scripts run with env (`OTP_SRC` default `~/code/otp` or `DALA_OTP_SOURCE`, `OUT_DIR`/`OTP_RELEASE` as needed, `HASH` aligned to `@otp_hash`). Script dir is resolved from `:code.priv_dir`/app source location to work in deps checkouts.

- **Missing prerequisites produce actionable errors.** If scripts/source/install dirs/toolchains are missing, do not silently swallow; return a combined error containing download failure + local fallback reason + concrete remediation (set `DALA_OTP_SOURCE`, run required xcompile/build_release step, or disable fallback). NativeBuild diagnostic remediation should mention local fallback status and next step.

- **Execution/observability.** Run local build commands via `DalaDev.Cmd.exec`/Evidence-friendly capture (bounded output) so failures include command output excerpts/logs where practical; keep existing timeout behavior for downloads.

## Risks / Trade-offs

- [Local build prerequisites missing on most machines] → Actionable diagnostic with download error + exact prerequisite/remediation; fallback can be disabled.
- [iOS/Android cross-compilation can take minutes and requires toolchains] → Only triggered after download failure (or explicit local path); surface command output/progress; do not run when cache/download already succeeds.
- [Script location differs in dev vs hex dep] → Resolve scripts relative to app dir with a clear error when not found.
- [Hash mismatch between local OTP source and expected `@otp_hash`] → Use configured/hash-aligned naming and report mismatch clearly; do not install into a wrong cache name.

## Migration Plan

No migration. Existing cached/downloaded runtimes continue to work. Users who hit download 404 get automatic local fallback by default; users can disable via env if unwanted.

## Open Questions

<!-- None. Remaining target-specific prerequisite details are handled as actionable runtime diagnostics rather than planning ambiguity. -->
