# Design

## Context

See `proposal.md` for motivation and `specs/otp-runtime-package-management/spec.md` for required behavior.

Current state (observed):
- `DalaDev.OtpDownloader` downloads prebuilt OTP runtime tarballs for four targets (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`) into the Dala cache (`~/.dala/cache` by default, `DALA_CACHE_DIR` override), validates extracted runtimes, and on download failure can use a local tarball or run local build scripts.
- Local fallback/build is controlled implicitly by environment variables (`DALA_OTP_LOCAL_TARBALL_DIR`, `DALA_OTP_LOCAL_OUT_DIR`, `DALA_OTP_SOURCE`, `DALA_OTP_LOCAL_BUILD_FALLBACK`) and script/release-dir conventions; failures are reported but there is no explicit management command.
- `mix dala.install` provisions OTP runtimes by calling the downloader directly. `mix dala.cache` reports/clears Dala's cache and unrelated transitive caches, but does not expose OTP-target status/import/build/clear workflows.
- `scripts/release/*` contains the existing platform packaging/build scripts; iOS device requires extra source/build prerequisites.

Constraints:
- Preserve backward compatibility for existing env vars and automatic download/fallback behavior.
- Support all four existing OTP targets with the same cache/validation rules.
- Keep planning scoped to user-facing workflow and existing build/package mechanisms (no new cross-compile system).

## Goals / Non-Goals

**Goals:**
- Provide a discoverable, explicit CLI workflow for OTP runtime package status, import, build, and cache clearing.
- Make local tarball use and self-build a first-class path during provisioning, not only an implicit fallback.
- Reuse existing cache layout, runtime validation, and release scripts to avoid duplicate provisioning logic.
- Keep errors actionable and point users to the explicit workflow.

**Non-Goals:**
- Replacing the prebuilt GitHub release distribution mechanism.
- Redesigning OTP tarball contents or changing the OTP hash/schema versioning scheme.
- Building OTP cross-compilation toolchains from scratch or automating every platform prerequisite install.
- Changing unrelated `mix dala.cache` behavior for non-OTP caches beyond OTP visibility/clear integration.

## Decisions

### 1. Primary surface: `mix dala.otp` with target-aware subcommands
**Decision:** Add a dedicated OTP package management task (primary UX) with explicit actions for status, import, build, and clear, all accepting target selection (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`, or all where safe).

**Why:** OTP package management has different arguments/lifecycle than general cache cleanup. A dedicated task is discoverable and matches the confirmed 1A direction.

**Alternatives considered:**
- Extend only `mix dala.cache`: simple but awkward for import/build arguments and provisioning-oriented UX.
- New `mix dala.install` flags only: improves install path but does not provide status/import/clear/build management.

### 2. `mix dala.cache` remains a cache entry point but becomes OTP-aware
**Decision:** Keep `mix dala.cache` for general cache operations and make it report OTP runtime cache entries/targets; OTP-specific import/build actions live in `mix dala.otp`. Clear operations must be consistent (no accidental deletion of unrelated caches).

**Why:** Users already look in `dala.cache` (3C), while build/import need richer options (1A/2B).

**Alternative considered:**
- Duplicate full OTP management in both tasks: higher drift risk.

### 3. Centralize OTP package operations behind OtpDownloader/package API
**Decision:** Extend the existing OTP runtime management module (currently `DalaDev.OtpDownloader`) with explicit operations used by both tasks and provisioning paths: target metadata, status inspection, import-from-tarball, explicit build, and target-scoped clear.

**Why:** Current download/fallback logic already owns cache paths, validation, and script orchestration. Reuse avoids divergent validation rules.

**Alternatives considered:**
- Implement logic inside Mix tasks: poor reuse and harder testing.
- Create a parallel new module and leave downloader unchanged: duplicates path/validation logic.

### 4. Explicit local source selection is a first-class input, env vars remain fallback
**Decision:** Provisioning/import/build commands accept explicit local source inputs (tarball path or tarball directory / OTP source path as applicable). The resolver order is explicit argument, then existing env vars, then existing default locations.

**Why:** Satisfies 3A/3B while preserving compatibility.

**Alternative considered:**
- Env vars only: keeps status quo and poor discoverability.

### 5. Self-build is a unified wrapper over existing release scripts
**Decision:** The explicit build command uses Dala-managed preflight checks and invokes existing `scripts/release/*` script flows internally (including iOS-device staged steps). It stores/validates output in the normal target cache location.

**Why:** Matches confirmed 2B default and existing repo reality; lowest-risk path to a better UX.

**Alternatives considered:**
- Reimplement cross-compilation logic in Elixir: high risk and duplicates scripts.
- Document scripts only (2C): does not satisfy requested first-class workflow.

### 6. Provisioning UX passes through explicit options
**Decision:** Install/deploy/native-build entry points accept/pass explicit OTP local-source options to OTP provisioning calls; automatic download behavior remains default when no explicit source is provided.

**Why:** Makes local package use easy where users actually provision runtimes.

**Alternative considered:**
- Only support explicit source in `mix dala.otp`: still forces env vars for install/deploy flows.

## Risks / Trade-offs

- [Build prerequisites differ by target/platform] → Preflight checks must name missing source/tools/dirs and point to build/import alternatives.
- [Source-checkout script resolution may differ from packaged installs] → Reuse existing script-dir resolution and provide actionable errors when scripts are unavailable; import remains available.
- [Cache clear could delete too much] → Target-scoped OTP clear only touches OTP runtime entries; all-target OTP clear is limited to supported OTP runtime entries.
- [More CLI surface area] → Keep one primary task (`mix dala.otp`) and consistent option names; document in task help and errors.
- [iOS device build is multi-step and brittle] → Preserve existing staged script sequence and report the failing step/script.

## Migration Plan

1. Add target metadata/status/import/build/clear APIs with tests around existing downloader behavior.
2. Add `mix dala.otp` task and wire options; integrate OTP visibility into `mix dala.cache`.
3. Thread explicit local-source options through install/deploy/native-build provisioning calls.
4. Update error messages/docs/task help to advertise explicit workflow.
5. Rollback: revert task/option wiring; existing env-var and download/fallback paths remain the baseline behavior.

## Open Questions

- None blocking: the command name/flag details can follow existing Dala CLI conventions during implementation as long as the required behaviors and compatibility constraints are met.
