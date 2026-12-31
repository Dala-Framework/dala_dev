# Tasks

## 1. OTP target metadata and cache inspection

- [x] 1.1 Add a canonical OTP target registry (android-arm64, android-arm32, ios-sim, ios-device) with cache path/name/validation metadata and a status API that reports usable/missing/invalid state per target; verify with unit tests covering each target and invalid/missing cache cases.
- [x] 1.2 Add target-scoped OTP cache clear operations (single target and all OTP targets) that remove only OTP runtime cache entries; verify with unit tests that OTP entries are removed while unrelated cache paths are untouched.

## 2. Local tarball import and explicit source selection

- [x] 2.1 Implement local tarball import into a selected target's normal cache location with the same runtime validation as provisioning; verify with unit tests for successful import, missing/unreadable tarball, and invalid tarball leaving no broken cache entry.
- [x] 2.2 Extend OTP provisioning source resolution to accept explicit local tarball/tarball-directory inputs (argument/option path) ahead of remote download while preserving existing env-var and default lookup behavior; verify with unit tests for explicit-source precedence and env-var fallback compatibility.

## 3. Explicit self-build workflow

- [x] 3.1 Implement an explicit build/package API for a selected target that runs prerequisite checks, invokes the existing release-script build flow, and stores a validated runtime in the normal cache location; verify with unit tests using command/script seams for success, missing prerequisite, and build failure paths.
- [x] 3.2 Ensure build/status/import errors return actionable target-specific context (target, cache/path/source, missing prerequisite or failure detail); verify with unit tests asserting error messages include remediation and preserve original failure context where applicable.

## 4. CLI command surface and cache integration

- [x] 4.1 Add `mix dala.otp` (or equivalent Dala OTP task namespace) with status/import/build/clear actions, target selection, and explicit local-source/build options; verify with Mix task tests for argument parsing and command dispatch across all supported targets.
- [x] 4.2 Integrate OTP runtime cache visibility into `mix dala.cache` (and keep clear behavior consistent with OTP-target scoping rules); verify with Mix task tests that OTP entries are listed and OTP-only clears do not affect unrelated caches.
- [x] 4.3 Update task docs/help text for the new OTP workflow and cache behavior; verify by running the relevant task help/output tests or `mix help`-level documentation checks used by the project.

## 5. Provisioning integration and user guidance

- [x] 5.1 Thread explicit local OTP source options through install/deploy/native-build provisioning paths and keep default automatic download/fallback behavior unchanged; verify with tests covering option passthrough and backward-compatible default calls.
- [x] 5.2 Update OTP provisioning failure guidance in build/install flows to point to the explicit OTP package workflow (status/import/build) alongside existing env vars; verify with tests asserting actionable next-step guidance in failure diagnostics/output.
- [x] 5.3 Run focused regression tests for OTP downloader, affected Mix tasks, and native-build/install integration; verify all selected tests pass.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
