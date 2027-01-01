# Design

## Context

See `proposal.md` (Why) and the delta spec in `specs/otp-runtime-package-management/spec.md` for the behavior contract.

Current state:
- `mix dala.otp build --target <id>` (`lib/mix/tasks/dala.otp.ex`) calls `DalaDev.OtpDownloader.build/2`.
- `OtpDownloader.build/2` resolves a local build plan, runs release scripts, then extracts the produced tarball into the target cache (`~/.dala/cache/<name>`).
- `local_build_steps/5` is only end-to-end for `ios-device` (runs `xcompile_ios_device.sh` then `tarball_ios_device.sh`, or skips xcompile when the release dir/config already looks ready). `android-arm64`, `android-arm32`, and `ios-sim` only run tarball scripts and preflight-require an existing release dir.
- Release scripts exist for Android xcompile and all four tarballs; there is no `xcompile_ios_sim.sh`.
- Script discovery is already packaged (`scripts/release` in `mix.exs` package files) and resolved by `OtpDownloader.resolve_scripts_dir/1`.

Constraints:
- Keep command name `mix dala.otp build`.
- Keep existing options/env overrides working (`--source`, `--scripts-dir`, `--out-dir`, release-dir overrides, `DALA_OTP_*`).
- iOS/Android cross-compiles are expensive and toolchain-dependent; failures must remain actionable.
- Do not weaken automatic fallback/provisioning cache behavior (this change is about the explicit build workflow).

## Goals / Non-Goals

**Goals:**
- End-to-end local OTP build from source for `android-arm64`, `android-arm32`, `ios-sim`, `ios-device`.
- Refresh build behavior by default (do not treat stale prebuilt release dirs as a successful build).
- Add `--no-cache` to `mix dala.otp build` to skip cache extraction/install while still producing/reporting the tarball.
- Preserve default auto-cache behavior and existing option compatibility.

**Non-Goals:**
- New OTP targets (e.g. Android x86_64 emulator) or target renames.
- Changing automatic download/fallback semantics in `DalaDev.OtpDownloader.ensure_*` beyond what is needed to share build-plan logic safely.
- Changing OTP hash/release publishing workflow.
- Making cross-compiles run in CI here.

## Decisions

### 1) End-to-end build plans for all targets
- **Decision:** Extend `local_build_steps/5` so Android and iOS simulator plans include an xcompile step before tarball packaging, mirroring the iOS-device shape.
  - `android-arm64`: `xcompile_android.sh` then `tarball_android_arm64.sh`
  - `android-arm32`: `xcompile_android_arm32.sh` then `tarball_android_arm32.sh`
  - `ios-sim`: `xcompile_ios_sim.sh` then `tarball_ios_sim.sh`
  - `ios-device`: keep `xcompile_ios_device.sh` then `tarball_ios_device.sh`
- **Rationale:** Uses existing script responsibilities (xcompile owns configure/boot/release; tarball owns staging/packaging) and keeps Elixir-side orchestration small.
- **Alternatives considered:**
  - Inline shell logic in Elixir: rejected (duplicates scripts, harder to maintain/debug).
  - Keep packaging-only for Android/iOS sim: rejected (does not satisfy end-to-end requirement).

### 2) Add missing `xcompile_ios_sim.sh`
- **Decision:** Add `scripts/release/xcompile_ios_sim.sh` modeled after `xcompile_ios_device.sh` but for simulator.
  - Uses iOS simulator xcomp config (`xcomp/erl-xcomp-arm64-iossimulator.conf`).
  - Sets `RELEASE_LIBBEAM=yes` and `--without-ssl` consistent with iOS build scripts.
  - Does **not** apply iOS-device sandbox fork/EPMD patches (device-only per existing patch rationale).
  - Verifies expected release output and simulator static libs.
- **Rationale:** Closes the missing end-to-end gap with the same script pattern used by other targets.
- **Alternative considered:** special-case iOS sim in Elixir to run raw `otp_build` commands; rejected for consistency and maintainability.

### 3) Refresh build is the default
- **Decision:** `mix dala.otp build` performs a fresh build run by default. The iOS-device "release already ready => skip xcompile" shortcut is removed from the explicit build workflow (or bypassed for explicit builds) so stale release dirs do not count as success.
- **Rationale:** Matches "refresh build" request and avoids false-positive builds from old outputs.
- **Trade-off:** Slower builds; acceptable because this is an explicit build command.
- **Alternative considered:** add `--refresh/--no-refresh`; not requested. Can be added later without breaking `--no-cache` behavior.

### 4) `--no-cache` skips cache install only
- **Decision:** Add `--no-cache` boolean switch to `mix dala.otp build`.
  - Mix task passes `cache: false` (or equivalent option) to `OtpDownloader.build/2`.
  - `OtpDownloader.build/2` always runs the build plan and produces the tarball in `out_dir`.
  - When cache is disabled, it skips `extract_local_tarball/3` into cache and returns success with `tarball` (and no installed cache path / a clearly nil cache field).
  - When cache is enabled (default), current behavior remains: extract/validate/install to cache and return cache path.
- **Rationale:** Satisfies "build tarball but don't push cache to ~/.dala/cache" while preserving default.
- **Alternatives considered:**
  - `--cache=false` only: less ergonomic; `--no-cache` is explicit and matches request.
  - Delete cache after build: wrong and destructive.

### 5) Prerequisite checks remain script/plan-driven
- **Decision:** Keep preflight checks in plan steps (source dir, release dir where applicable, iOS source config expectations) and rely on scripts for toolchain-specific failures (NDK/Xcode); surface script failures as actionable errors including target and tail output (existing behavior).
- **Rationale:** Minimal change; scripts already own environment validation.

## Risks / Trade-offs

- [xcompile prerequisites vary by host] → Preflight/actionable errors name missing source/tool/script/output; README/task docs mention required toolchains.
- [Refresh builds are slow] → Explicit command only; no change to download/ensure fast path.
- [iOS sim xcompile script may differ from local OTP source expectations] → Model after existing ios-device script and tarball_ios_sim layout; validate with script-level smoke/manual run instructions and unit tests for plan wiring.
- [No-cache may confuse callers expecting cache_dir] → Return shape includes tarball and explicit cache status; Mix task prints clear message for both modes.

## Migration Plan

1. Add/adjust release scripts (`xcompile_ios_sim.sh`, docs).
2. Update `OtpDownloader` build plan + `build/2` options/result handling.
3. Update `mix dala.otp build` switches/docs/output for `--no-cache`.
4. Add/adjust tests (plan wiring, no-cache behavior, task flag parsing/output).
5. Run targeted tests (`test/dala_dev/otp_downloader_*`, `test/mix/tasks/dala_otp_test.exs`).

Rollback: revert the task/downloader/script changes; existing cache layout and tarball formats are unchanged.

## Open Questions

<!-- None. -->
