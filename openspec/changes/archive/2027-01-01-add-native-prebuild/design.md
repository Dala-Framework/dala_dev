# Design

## Context

`mix dala.build` runs doctor preflight before the native build and fails when Android Rust static libraries are missing (see proposal.md - Why). `DalaDev.NativeBuild.AndroidRust.readiness/2` is intentionally report-only, while `AndroidRust.ensure/2` can already build missing libraries when prerequisites are present. The missing-artifact fix is therefore available in code but not exposed as a canonical prebuild step, and build preflight can fail before the auto-build path runs.

Constraints:
- Keep `mix dala.doctor` read-only (no side effects).
- Preserve existing structured diagnostics/remediation style (`DalaDev.Diagnostic`/`DalaDev.Evidence` patterns).
- Avoid duplicating Android Rust build logic across tasks.
- Prebuild must be safe to rerun (idempotent when artifacts exist).

## Goals / Non-Goals

**Goals:**
- Provide one canonical prebuild entry point (`mix dala.prebuild`) for missing supported native artifacts.
- Make build/deploy/install reuse the same prebuild orchestration.
- Ensure `mix dala.build` can prebuild auto-fixable missing Android Rust libs instead of failing on the preflight missing-artifact check.
- Keep doctor/preflight diagnostics actionable by pointing to `mix dala.prebuild`.

**Non-Goals:**
- Making doctor/preflight auto-build artifacts.
- Building OTP runtimes or downloading toolchains (covered by existing install/OTP flows).
- Adding new cross-compilation support beyond existing Android Rust prebuild capability.

## Decisions

### 1. Canonical API + thin Mix task
**Decision:** Add a reusable prebuild orchestration API (e.g. `DalaDev.Prebuild` or `DalaDev.NativeBuild.prebuild/2`) that returns structured per-artifact results, and implement `mix dala.prebuild` as a thin CLI wrapper.

**Rationale:** Build, deploy, install, and future commands need the same behavior. A shared API avoids drift and makes tests focus on orchestration.

**Alternatives considered:**
- Call `AndroidRust.ensure/2` directly from every task: simple now, but duplicates selection/reporting and blocks extensibility.
- Make doctor auto-fix: conflicts with read-only doctor requirement.

### 2. Artifact-provider shape, Android Rust first
**Decision:** Model prebuild as a small set of supported artifact providers. The first provider covers Android Dala Rust static libraries for required ABIs (`arm64-v8a`, `armeabi-v7a` as currently required) by delegating to `DalaDev.NativeBuild.AndroidRust.ensure/2`.

**Rationale:** Fixes the reported issue with minimal risk while satisfying "other missing-native-artifact prebuilds" through an extensible structure.

**Alternatives considered:**
- Hardcode only Android Rust in the task: fixes issue but makes next artifact a refactor.
- Build a generic plugin system now: over-designed for current scope.

### 3. Run prebuild before native preflight in build/deploy
**Decision:** In native build/deploy flows, run prebuild for the selected native target(s) before doctor preflight (or before the preflight result is evaluated for auto-fixable missing artifacts) so missing-but-prebuildable artifacts are prepared first. If prebuild fails, stop with the prebuild diagnostic.

**Rationale:** `mix dala.build` currently fails in preflight on the reported case; running prebuild first removes the avoidable failure while keeping preflight checks for real missing prerequisites.

**Alternatives considered:**
- Keep current order and only add command: does not fix the reported `mix dala.build` failure.
- Change doctor readiness to warning: conflicts with "doctor stays read-only but points to mix dala.prebuild" and weakens preflight.

### 4. Install behavior is safe by default
**Decision:** `mix dala.install` runs native prebuild after configuration/OTP setup. Missing prerequisites produce an actionable warning and install continues; an actual prebuild build failure (prerequisites present, build failed) fails install.

**Rationale:** Install runs on machines that may not have Rust/NDK yet. Warning preserves setup usability while still surfacing actionable next steps.

**Alternatives considered:**
- Fail install on any prebuild failure: blocks fresh setup on common machines.
- Silent skip: hides the missing artifact.

### 5. Doctor remediation points to prebuild
**Decision:** Keep `AndroidRust.readiness/2`/doctor read-only, but update remediation to name `mix dala.prebuild` as the canonical action (and retain prerequisite/manual commands where useful).

**Rationale:** Aligns CLI UX with the new command without changing doctor side effects.

## Risks / Trade-offs

- [Prebuild adds time to build/deploy/install] → Only run for selected targets and skip when artifacts already exist; report "up-to-date".
- [Running prebuild before preflight may mask a "missing artifact" symptom] → This is intended for auto-fixable artifacts; preflight still reports unresolved prerequisites and doctor still reports missing artifacts when prebuild was not run.
- [Install warning may be missed] → Use the same actionable warning/remediation format as other install steps and include `mix dala.prebuild`.
- [Extensible structure may be underused] → Keep provider abstraction minimal (one interface/function list, no dynamic plugin loading).

## Migration Plan

1. Add prebuild orchestration API and `mix dala.prebuild` task with tests.
2. Wire build/deploy/install to the canonical prebuild step.
3. Update doctor/readiness remediation text to point to `mix dala.prebuild`.
4. Update docs/command references (`AGENTS.md`/guides) to mention prebuild.
5. Rollback: revert task/integration wiring; existing `AndroidRust.ensure/2` remains available inside build.

## Open Questions

- Should `mix dala.prebuild` default to all detected platforms with native prebuild support, or to Android-only until more providers exist? (Default can be chosen in implementation as long as `--android`/explicit selection works and docs/tests match.)
