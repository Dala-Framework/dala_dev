# Design

## Context

Physical iOS device builds resolve signing through `DalaDev.NativeBuild` (`check_device_signing_config/1` + `resolve_profile_uuid/3`). Config is loaded from `dala.exs` (`:dala_dev`) and `mix dala.deploy --native` currently has no way to pass a profile UUID override for a single run. The current resolver already prefers exact bundle-ID matches over wildcard profiles and supports an explicit `ios_profile_uuid` when supplied, but when no UUID is supplied and multiple candidates remain it returns an error.

See proposal.md for motivation. The capability requirements are defined in `specs/ios-physical-build-signing/spec.md`.

## Goals / Non-Goals

**Goals:**
- Make dev physical-device profile resolution succeed deterministically when multiple installed profiles are safely equivalent.
- Preserve a clear failure path for genuinely ambiguous matches.
- Provide an explicit one-run deploy override in addition to existing `dala.exs` config.
- Keep behavior observable via warnings/errors and covered by tests.

**Non-Goals:**
- Changing distribution/release signing behavior (`DalaDev.Release.Signing`) beyond noting parity; this change targets the reported dev deploy path.
- Managing, downloading, or creating provisioning profiles.
- Changing identity-selection heuristics except where required for the profile override flow.
- Adding new persistent config keys beyond the existing `ios_profile_uuid`.

## Decisions

### 1. Define "safely equivalent" narrowly and auto-select deterministically
- **Decision:** After the existing exact-bundle-ID-over-wildcard filtering, auto-select only when remaining candidates share the same application identifier and same team. Select the candidate whose provisioning profile file has the newest modification time (mtime), using UUID as a stable tie-breaker. Emit a warning listing the selected profile and the other candidates, with pin instructions.
- **Rationale:** The reported case is duplicate wildcard profiles for the same app/team. Newest mtime is a pragmatic, deterministic heuristic that usually prefers the freshest profile without requiring new profile metadata parsing. The warning keeps the choice visible and reversible.
- **Alternatives considered:**
  - *Fail always on multiple matches*: current behavior; safe but blocks common duplicate-profile cases.
  - *Pick arbitrary first profile*: nondeterministic and hard to reason about.
  - *Parse expiry/creation dates from profile plist*: better signal but adds parsing complexity and more failure modes; can be a follow-up if mtime proves insufficient.

### 2. Keep explicit override precedence simple
- **Decision:** Treat a CLI-provided profile UUID as the highest-precedence override for the current deploy run, falling back to `dala.exs` `ios_profile_uuid`, then auto-detection. Plumb the override through deploy task options into `DalaDev.NativeBuild.build_all/1` and merge into the loaded config before signing resolution.
- **Rationale:** Matches user expectation for a one-off escape hatch and avoids mutating `dala.exs`. Keeping it in the existing build config shape minimizes blast radius.
- **Alternatives considered:**
  - *Config-only fix*: already exists but requires file edits and does not satisfy the requested CLI escape hatch.
  - *Environment variable only*: invisible and inconsistent with existing task flags.

### 3. Preserve actionable hard errors for ambiguous cases
- **Decision:** When candidates are not safely equivalent (different app IDs/teams) or an explicit UUID cannot be resolved to a usable installed profile, return an error that names the bundle/UUID, lists candidates when relevant, and shows both pin options (`ios_profile_uuid` in `dala.exs` and the CLI flag).
- **Rationale:** Auto-selection must not guess across meaningfully different profiles. Actionable errors reduce recovery time.
- **Alternatives considered:**
  - *Auto-select even across different app IDs/teams*: unsafe; may pick a profile that installs but is wrong for the intended app identity.

### 4. Test at the resolution seam
- **Decision:** Add/adjust tests around profile resolution/signing config selection (the public/native-build seam used by existing tests where available) and deploy option parsing/plumbing as needed. Use temporary profile fixtures/files for deterministic mtime selection.
- **Rationale:** The logic is pure-ish and easy to regress; fixture-based tests avoid requiring real Xcode/keychain state.
- **Alternatives considered:**
  - *Only integration/manual device test*: not reproducible in CI and misses ambiguity regressions.

## Risks / Trade-offs

- [Newest-mtime selects an unexpected but equivalent profile] → Only auto-select when app ID and team match; emit warning and provide explicit pin options.
- [CLI flag plumbed only partly (build path misses override)] → Cover with a test that exercises option pass-through/config merge used by the physical build path.
- [Behavior differs from release signing resolver] → Keep change scoped to dev build; record parity as follow-up if users hit the same issue in release flow.
- [Profile metadata lacks expiry parsing] → Mtime heuristic is documented by warning; explicit pin remains available.

## Migration Plan

- No migration required. Existing configs with `ios_profile_uuid` continue to work.
- Rollback is a standard code revert; users can pin `ios_profile_uuid` manually as an immediate workaround.

## Open Questions

- None that block this change. If duplicate-profile ambiguity appears in release signing, handle it as a follow-up using the same selection rule.
