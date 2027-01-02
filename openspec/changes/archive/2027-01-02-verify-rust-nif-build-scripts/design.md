# Design

## Context

See `proposal.md` for motivation. The last change fixed the generated iOS physical-device script (`DalaDev.Build.Ios.Script`) to use the current Dala Rust launcher/NIF staticlibs and required iOS bridge sources. Other build surfaces still hand-roll the same logic and may drift.

Confirmed scope (user-confirmed): audit/update build scripts and build orchestration in `dala_dev`, `../dala`, and `../dala_new` for current Rust/NIF/native artifact names, paths, and layout across iOS and Android (launcher/staticlibs, NIF libs, bridge sources, cargo-ndk/Gradle/CMake outputs, and similar renamed/moved native artifacts). OTP cross-compile release scripts under `scripts/release/` are excluded unless a direct Dala Rust/NIF artifact-layout reference is found.

Current relevant surfaces (discovered):
- `dala_dev/lib/dala_dev/build/ios/script.ex` — generates physical-device `ios/build_device.sh` (recently fixed; verify parity).
- `dala_new/lib/dala_new/ios_build_steps.ex` + `dala_new/priv/templates/dala.new/ios/build.sh.eex` — simulator `ios/build.sh` template/build-step source.
- `../dala/examples/verify_app/ios/build.sh` — reference/example simulator build script (shows stale-risk pattern: missing `libdala_beam_ios.a` can be silently skipped before link).
- `dala_dev/lib/dala_dev/native_build.ex` + `dala_dev/lib/dala_dev/native_build/android_rust.ex` — Android native build/prebuild orchestration for Dala Rust libs.
- `../dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex` (+ Gradle templates) — Android template wiring for `libdala_nif.a` / `libdala_beam.a`.
- `../dala/android/*` JNI/Rust packaging sources as reference for current artifact naming.

## Goals / Non-Goals

**Goals:**
- Make iOS and Android native build scripts/orchestration agree on the current Dala Rust/NIF artifact names, paths, and required bridge/source inputs.
- Ensure missing required native artifacts fail with actionable errors (artifact name, expected location/output, target) rather than silent omission or opaque link failures.
- Keep generated/template/example build surfaces in parity for the same artifact-layout rules.
- Lock the `dala_dev`-owned generation/orchestration behavior with tests.

**Non-Goals:**
- Changing OTP cross-compile/release scripts (`scripts/release/`) except for a directly discovered Dala Rust/NIF artifact-layout reference.
- Redesigning the native build architecture or adding new build targets/platforms.
- Changing public Mix task CLI shapes or runtime behavior unrelated to native artifact resolution.

## Decisions

### 1. Audit by artifact contract, then patch surfaces
- **Decision:** Define the expected artifact contract per platform (artifact names, candidate paths, required source dirs/bridge inputs, and required error behavior) from the current Dala layout, then verify each surface against it.
- **Rationale:** The bug class is drift. A contract-first audit catches both stale names and missing failure checks (the example iOS script currently skips missing launcher lib silently).
- **Alternatives:** Patch only known files from the last bug. Rejected because the user requested verification across all relevant build scripts and the broader native-artifact set.

### 2. Treat `dala_dev` script generation as the reference for iOS device behavior; align sim/templates/examples
- **Decision:** Use the fixed device script pattern as the baseline for required iOS Rust launcher/NIF staticlib handling and bridge-source inclusion, then bring simulator build-step/template/example scripts into parity where the target differs only by simulator SDK/target.
- **Rationale:** The device script already encodes the current layout and actionable failure behavior. Simulator scripts should not be looser.
- **Alternatives:** Leave example/template scripts as-is. Rejected because they are user-facing build surfaces and can reintroduce the same failure mode.

### 3. Cover Android orchestration/templates as artifact-layout checks
- **Decision:** Verify Android Rust/NIF references in `AndroidRust.ensure`, Gradle/CMake templates, and related build wiring for current `libdala_nif`/`libdala_beam` names/paths/outputs and actionable missing-artifact diagnostics.
- **Rationale:** "Broader set" explicitly includes Android Rust/NIF outputs/names/paths and cargo-ndk/Gradle wiring.
- **Alternatives:** Limit to iOS shell scripts only. Rejected by confirmed scope.

### 4. Test where logic is owned by code
- **Decision:** Add/update automated tests for `dala_dev` generators/orchestration (script content assertions, error classification/messages, path expectations). For template/example files in `../dala` and `../dala_new`, rely on source inspection plus existing project tests/checks where present; add focused tests only if the owning repo already has an appropriate harness.
- **Rationale:** `dala_dev` has test seams for generated scripts/build logic; shell templates in other repos may not have equivalent unit seams.
- **Alternatives:** No tests. Rejected because the last regression was exactly this class.

## Risks / Trade-offs

- [Cross-repo drift persists outside touched files] → Record audited file set in tasks; keep checks scoped to Rust/NIF/native artifact-layout references.
- [Example/template scripts diverge intentionally per platform/target] → Normalize only artifact-layout/error-handling rules; preserve target-specific SDK/arch settings.
- [A "current" artifact path is ambiguous] → Prefer existing Dala layout conventions (`ios/rust`, `native/dala_nif`, Android `target/<triple>/release/libdala_{nif,beam}.a`) and make failures name checked locations.
- [Over-broad edits break unrelated build behavior] → Limit edits to native artifact resolution/validation and keep OTP/release scripts out of scope.

## Migration Plan

- Update scripts/templates/orchestration in-place.
- Run focused tests in touched repos (at minimum `dala_dev` tests covering changed generation/orchestration; relevant `dala_new` tests if template/build-step code changes).
- No rollback migration needed; changes are build-time script/config behavior.

## Open Questions

- None that block planning. If an audited surface intentionally uses a different Dala artifact layout, record the exception during implementation and keep the error message actionable.
