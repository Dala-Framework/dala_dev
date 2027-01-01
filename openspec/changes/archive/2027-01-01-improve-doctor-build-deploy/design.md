# Design

## Context

The codebase already has structured diagnostics (`DalaDev.Diagnostic`/`Diagnostics`/`Evidence`), `mix dala.doctor` with reusable `Doctor.preflight/2`, `DalaDev.NativeBuild.build_all_report/1`, and `mix dala.deploy` JSON/quiet/verbose reporting (see proposal.md - Why). Current gaps are workflow-level: doctor Build checks only deps/compiled and does not cover native-build readiness; deploy preflight is not mode-aware (`Mix.Tasks.Dala.Deploy.platforms_for_preflight/2` ignores `native`); `NativeBuild` couples Android debug artifact build with APK install and OTP runtime push; physical iOS build scripts install on device; and there is no `mix dala.build` task.

Relevant current modules: `lib/dala_dev/doctor.ex`, `lib/mix/tasks/dala.doctor.ex`, `lib/dala_dev/native_build.ex`, `lib/dala_dev/native_build/*` (including in-flight `android_rust.ex` changes in the working tree), `lib/dala_dev/build/*`, `lib/mix/tasks/dala.deploy.ex`, `lib/dala_dev/deployer.ex`, `lib/dala_dev/deploy/*`.

## Goals / Non-Goals

**Goals:**
- Provide a standalone `mix dala.build` task with the same output/exit/diagnostic contract as existing tasks.
- Make native build orchestration reusable by both build and deploy, with explicit artifact-build vs device-install/provision vs BEAM-deploy stages.
- Make doctor preflight mode-aware and extend native-build readiness diagnostics for selected platforms.
- Keep JSON/quiet/verbose and stable diagnostic IDs consistent.

**Non-Goals:**
- Redesigning the mobile runtime, release signing formats, or OTP download/build internals.
- Adding new remote CI infrastructure or artifact publishing.
- Changing fast `mix dala.deploy` BEAM push behavior beyond preflight/reporting/prepare-failure handling.
- Supporting every possible device-install workflow for iOS simulator scripts owned by target projects; build-only support will be scoped to DalaDev-controlled build paths where practical.

## Decisions

### 1. Add `mix dala.build` as a thin task over `NativeBuild`
`mix dala.build` will parse platform/target options (`--android`, `--ios`, `--device`, `--all`, `--release` where applicable, `--ios-profile-uuid`, output mode flags), run build-scoped preflight, and call `DalaDev.NativeBuild.build_all_report/1` in build-only mode.

Rationale: keeps build logic in `DalaDev.NativeBuild`/`DalaDev.Build.*` and makes deploy reuse it. Alternative considered: implement a separate build pipeline in the task; rejected because it would duplicate diagnostics and drift from deploy.

### 2. Separate build artifact, device install/provision, and BEAM deploy stages
`NativeBuild` will accept explicit options for stage intent (e.g. `install: false` for build-only, defaulting to deploy-native behavior when invoked by deploy). Android debug artifact creation (JNI libs, Rust libs, icons, Gradle assemble, AAB/APK path resolution) will be separated from APK install and OTP runtime push. Android install/OTP push will run only when a target device/install is requested. Release AAB remains artifact-only.

For physical iOS, DalaDev-generated `build_device.sh` will gain an explicit mode/flag to skip `devicectl device install` during build-only runs while still producing/signing the `.app` artifact; deploy-native will keep install enabled. iOS simulator build behavior is delegated to project `ios/build.sh`; build-only mode will pass an explicit env/flag only when supported by convention and otherwise report the stage as executed by the script (no new simulator install logic in DalaDev).

Rationale: satisfies "standalone build can build artifacts without requiring a connected device" while preserving deploy-native. Alternative considered: always require device for debug builds as today; rejected by requested scope.

### 3. Mode-aware preflight selection
`Doctor.preflight/2` will accept/normalize build-vs-deploy modes (existing `:build`/`:deploy`/`:connect` plus explicit native-build selection) and filter checks accordingly. `mix dala.deploy` will pass deploy preflight for fast deploy and native-build preflight for `--native` (including requested platforms). `mix dala.build` will pass native-build preflight.

Native-build readiness checks will live as doctor diagnostics (Build/Tools/Project section as appropriate) with stable `doctor.*` IDs: Android Rust lib presence/toolchain (`cargo`, `rustup` target, NDK discoverability) and iOS signing/profile inputs for physical targets. Checks run only for selected platforms/modes.

Rationale: one source of truth for remediation; avoids deploy-specific ad hoc checks. Alternative considered: only add checks in NativeBuild; rejected because doctor/preflight would remain blind.

### 4. Deploy-native delegates to build report, then deploys
`mix dala.deploy --native` will run preflight, resolve beam flags (persist only on real run), run deps.get (structured failure), compile, run `NativeBuild.build_all_report/1` (or equivalent build stage) with deploy-appropriate install options, then deploy BEAMs through `DalaDev.Deployer` when build/install stages succeed. Dry-run will compute and render the same plan without executing commands/mutations.

Rationale: makes `mix dala.build` and deploy share behavior. Alternative considered: keep deploy's native path separate and duplicate fixes; rejected.

### 5. Diagnostics and JSON shape
Build/deploy reports will keep existing fields and add only additive fields when needed (e.g. stage plan, build/install separation) so existing consumers remain compatible. Missing-tool/command failures continue using `DalaDev.Evidence`/`DalaDev.Cmd` conventions and `diagnostics-reporting` requirements.

## Risks / Trade-offs

- [Risk] Separating Android install/OTP push from build can regress deploy-native device provisioning. → Mitigation: keep deploy-native path calling install/provision stages explicitly and add report tests for both build-only and deploy-native flows.
- [Risk] iOS simulator build scripts are project-owned and may still install/launch. → Mitigation: limit DalaDev guarantee to DalaDev-controlled build/install steps; document/report script-owned behavior; avoid adding device mutations outside script.
- [Risk] More doctor checks can create false positives for partial workflows. → Mitigation: mode/platform gating and clear warning vs error severity.
- [Risk] Uncommitted `build-missing-android-rust-libs` work overlaps this area. → Mitigation: keep changes compatible with the new `AndroidRust` preflight module and existing native-build diagnostic IDs.

## Migration Plan

- Add new task/module options additively; keep `mix dala.deploy --native` working.
- Update guides/README command tables to include `mix dala.build` and clarify deploy-native stages.
- Rollback is standard git revert of the change; no data migration.

## Open Questions

<!-- None. -->
