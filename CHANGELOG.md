# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.15.2] - 2027-01-02

### Fixed

- Fixed Android emulator native-env resolution when `host_arch` is explicitly passed as `nil` (e.g. from native build): `DalaDev.Build.Targets.resolve_native_env/1` now falls back to host-arch detection instead of selecting an incorrect default ABI.

## [0.15.1] - 2027-01-02

### Added

- Added `--skip-preflight` to `mix dala.deploy` to explicitly continue past preflight errors for local recovery/diagnosis (preflight still runs and diagnostics are still reported; JSON/report include `preflight_overridden`; does not make incompatible runtimes compatible).

## [0.15.0] - 2027-01-02

### Added

- Added canonical native build environment selection for build/prebuild/deploy orchestration (`android-emulator`, `android-device`, `ios-simulator`, `ios-device`) with precedence: explicit `--target` > explicit `--device` type > unambiguous connected device type > platform default.
- Added `--target <env>` to `mix dala.build`, `mix dala.deploy --native`, and `mix dala.prebuild` (with platform/target conflict validation and target-aware ABI/arch resolution).

### Changed

- Android native prebuild/build/deploy now provision/copy OTP and JNI inputs only for selected ABIs, pass `DALA_BUILD_ENV`/`DALA_ANDROID_ABIS` and per-ABI OTP env vars to Gradle, and map OTP push directories for selected ABIs (including `x86_64`/`x86`).
- iOS simulator/device native builds now resolve canonical env/arch, pass `DALA_BUILD_ENV` (and `DALA_IOS_SIM_ARCH` for simulator), and validate simulator OTP architecture includes before invoking the build (no cross-arch fallback).
- OTP runtime ABI mapping is explicit (no silent arm64 fallback): unsupported/unavailable Android ABI runtimes fail actionably unless an explicit runtime override is provided.
- Generated iOS physical-device build script (`ios/build_device.sh`) now validates `ios-device` target and prefers the target-aware Dala iOS Rust build script when available.

## [0.14.2] - 2027-01-02

### Fixed

- Fixed iOS physical-device native build script generation (`mix dala.deploy --native --device <udid>`) for the current Dala Rust-based native layout: generated `ios/build_device.sh` now builds/links `libdala_beam_ios.a` (from `ios/rust`, `aarch64-apple-ios`, `--features dala_bundle_otp`) and force-loads `libdala_nif.a` (from `native/dala_nif`), compiles required Dala ObjC bridge/capability sources when present (DalaCompat + Bluetooth/CoreML/Motion/NFC manager and C interfaces), links required Apple frameworks, and fails with actionable errors when required Rust staticlibs are missing; removed stale `dala_nif.m`/`dala_beam.m`/`driver_tab_ios.c` compile/link references.
- Fixed iOS release build script generation (`DalaDev.Release.Script`) to use the same Rust staticlib/bridge layout for device release packaging while preserving release-only behavior (`--features dala_bundle_otp,dala_release`, no EPMD linking).
- Fixed Android Rust prebuild/build orchestration for the Dala BEAM staticlib to build from the Dala root with `CARGO_TARGET_DIR=target` (`cargo build --manifest-path android/jni/rust/Cargo.toml --target <triple> --release`), and aligned expected artifact paths and manual/remediation commands (including `libdala_nif.a`) with that target-dir layout.

## [0.14.1] - 2027-01-01

### Added

- Added MCP tools `dala_build` and `dala_prebuild` to the MCP catalog, exposing native build and prebuild workflows to MCP clients.

### Fixed

- Fixed Android native prebuild missing `libdala_nif.a`: prebuild/doctor now handle both required Android Rust artifacts (`libdala_beam.a` from `android/jni/rust` and `libdala_nif.a` from `native/dala_nif`) and build the missing NIF library for the target ABI, so `mix dala.deploy --native --android` / `mix dala.prebuild --android` can auto-fix the Gradle/CMake "libdala_nif.a missing" failure.
- Fixed Android Rust failure remediation for missing `libdala_nif.a` to point to the NIF build/prebuild commands (instead of the beam-only `build_android.sh` hint).
- Fixed `mix dala.otp build` / OTP runtime import extraction for `.tar.lz` archives: extraction no longer passes unsupported `--strip-components` to the `tarlz` archiver (lzip/tarlz CLI) and now strips the single top-level archive directory with actionable layout errors.
- Fixed Android OTP cross-compile scripts (`scripts/release/xcompile_android.sh`, `scripts/release/xcompile_android_arm32.sh`) to export the NDK LLVM toolchain bin on `PATH` and default `NDK_ABI_PLAT` only when unset (`android21` / `androideabi21`), preventing broken compiler names like `aarch64-linux--clang` during `otp_build configure`.

## [0.14.0] - 2027-01-01

### Added

- Added `-h`/`--help` short help to all `mix` tasks in this repo (`lib/mix/tasks/*.ex`): prints a task-specific short guide (summary + usage example) and exits without running task work; centralized via `DalaDev.MixTaskHelp`.

## [0.13.3] - 2027-01-01

### Fixed

- Fixed Android 16 KB page-size incompatibility for packaged OTP runtime helpers: Android OTP cache/import/download validation now rejects runtimes whose required ERTS executables (`erl_child_setup`, `epmd`, `inet_gethost`) are not 16 KB ELF-aligned, Android packaging guards against copying misaligned helpers into `jniLibs`, and `mix dala.otp status`/doctor report actionable 16 KB remediation (re-provision OTP runtime, rebuild app-owned NIFs with 16 KB linker flags, or upgrade third-party AARs such as CameraX/ML Kit).

## [0.13.1] - 2027-01-01

### Fixed

- Fixed `mix dala.prebuild` ignoring `--abis`: the selected Android ABIs are now forwarded to the prebuild runner so custom ABI builds actually run.
- Fixed `DalaDev.Prebuild` not reading `dala_dir` from `dala.exs` (it expected a `{:ok, cfg}` tuple while config loading returns a keyword list), which could prevent prebuild from locating the configured Dala source directory.
- Fixed Android Rust prebuild for 32-bit ARM (`armeabi-v7a`) by resolving the NDK clang linker with the correct `armv7a-linux-androideabi` binary prefix (distinct from the Rust target triple).
- Fixed Android Rust prebuild ABI support to include `x86_64` and `x86` (Rust target mapping) so emulator/x86 ABIs can be prebuilt via `--abis`, while keeping default required ABIs to `arm64-v8a`/`armeabi-v7a`.

## [0.12.0] - 2027-01-01

### Added

- Added `mix dala.build` for standalone native builds (Android/iOS, `--json`/`--quiet`/`--verbose`) that run build-scoped preflight and produce structured per-target build reports without device install or BEAM deploy.
- Added doctor native-build readiness checks (`doctor.build.android_rust`, `doctor.build.ios_scaffold`, `doctor.build.ios_signing`) for Android Rust library/toolchain prerequisites and iOS physical signing/scaffold inputs.
- Added `mix dala.prebuild` to prebuild missing native build artifacts (Android Dala Rust static libraries for required ABIs) with actionable diagnostics; `mix dala.install` now runs prebuild (warns when prerequisites are unavailable, fails on actual prebuild build failures).

### Changed

- `mix dala.deploy` preflight is now mode-aware: fast deploy uses deploy-scoped checks, while `--native` deploy uses native-build preflight for requested platforms.
- Native Android debug builds support build-only artifact mode (`install: false`) so APK artifacts can be built without requiring `adb` device install/OTP runtime push; deploy-native keeps install/provision behavior.
- Physical iOS build script supports `DALA_IOS_SKIP_INSTALL=1` for build-only signed artifact builds; deploy-native installs as before.
- `mix dala.deploy --dry-run` JSON/human output now includes staged plan entries (build/install-provision/deploy) for native deploys.
- `mix dala.deploy --native` now reports `mix deps.get` failures as structured diagnostics (command/exit/detail/remediation) and stops before compile/build.
- Updated README and command guide to document `mix dala.build` and shared diagnostics output contract.
- `mix dala.build` and `mix dala.deploy --native` now run the canonical native prebuild step before preflight so missing-but-buildable Android Rust libraries are prepared automatically.
- Doctor/readiness remediation for missing Android Rust libraries now points to `mix dala.prebuild` while keeping doctor read-only.

### Fixed

- Fixed `mix dala.build` failing preflight on missing Android Dala Rust libraries (`libdala_beam.a`) when build prerequisites were already available, by running the canonical prebuild step before preflight.

## [0.11.1] - 2027-01-01

### Fixed

- Fixed Android native build diagnostics misclassifying non-Java Gradle failures as Java/JDK problems when the standard Gradle no-daemon banner mentioned JVM settings.
- Android Gradle failures now classify missing linked Android resources (including launcher icons) with actionable remediation (`mix dala.icon` / `mix dala.install`).
- Android native builds now fail fast with a clear diagnostic when launcher icon resources referenced by the manifest are missing, before invoking Gradle.
- `mix dala.doctor` now warns when manifest launcher icon resources are missing.

### Changed

- Refreshed `AGENTS.md` to match the current codebase (tasks/modules/key files, including `mix dala.otp` and `mix dala.mcp`).

## [0.11.0] - 2026-12-31

### Added

- Added `mix dala.mcp` stdio MCP server for AI agents, exposing DalaDev capabilities over JSON-RPC MCP (`initialize`, `tools/list`, `tools/call`).
- Added `DalaDev.MCP.*` core (tool registry/catalog, dispatcher, protocol, in-memory job manager, result/error normalization) with 1:1 MCP tool coverage for existing `mix dala.*` command capabilities plus runtime node/test tools (`dala_node_*`, `dala_test_*`) and job management tools (`dala_job_*`).
- Added HTTP/SSE MCP endpoint (`/mcp`, `/mcp/sse`) mounted on the optional Dala dev server/web endpoint for local agent integrations.
- Added MCP guide and README/docs entry for agent setup, tool groups, job model, and confirmation rules.

### Changed

- Destructive MCP actions now require explicit `confirm: true` (publish uploads, reset data wipe, cache/OTP clear, provisioning side effects), while dry-run capable commands pass through dry-run.

## [0.10.1] - 2026-12-31

### Fixed

- Fixed `mix dala.otp build` local script resolution when `dala_dev` is used as a dependency: packaged `scripts/release` assets are now shipped with the Hex package and script lookup also searches dependency/source checkout locations (while keeping explicit `--scripts-dir` precedence).
- Improved missing local OTP build script errors to list searched locations and actionable remediation (`--scripts-dir`, `DALA_OTP_LOCAL_TARBALL_DIR`, source/dependency checkout).

## [0.10.0] - 2026-12-31

### Added

- Added `scripts/release/check_android_16kb.py` to verify Android ELF binaries (by ELF magic, including extensionless ERTS executables such as `erl_child_setup`, `epmd`, and `inet_gethost`) meet Android 16 KB PT_LOAD alignment requirements.
- Added Android OTP cross-compile scripts `scripts/release/xcompile_android.sh` (arm64) and `scripts/release/xcompile_android_arm32.sh` (arm32) that export 16 KB ELF linker flags and run the alignment check against built ERTS binaries.
- Added Android native-build failure classification for Rust cross-compilation issues (missing `libdala_beam.a`/`libdala_nif.a`, missing Rust Android target, missing `cargo`, or missing NDK linker) with actionable remediation.

### Changed

- Updated `build_release.md` with Android 16 KB ELF alignment requirements and verification commands for OTP runtime release builds.
- Refined Android native-build Java/JDK remediation to recommend OpenJDK 17/21 LTS.

## [0.9.0] - 2026-12-31

### Added

- Added `mix dala.otp` for OTP runtime package management across supported targets (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`): `status`, `import --target --tarball`, `build --target --source`, and `clear --target [--yes]`.
- Added OTP runtime package APIs in `DalaDev.OtpDownloader` for target metadata/status, local tarball import/validation, explicit build-from-source packaging, and target-scoped cache clearing.
- Added explicit local OTP source options to provisioning flows (`mix dala.install --otp-tarball/--otp-tarball-dir/--otp-source` and native build OTP option passthrough).

### Changed

- `mix dala.cache` now shows per-target OTP runtime package status and points to `mix dala.otp` for OTP package management.
- OTP provisioning failure guidance in install/native-build flows now points to `mix dala.otp status/import/build` while preserving existing environment-variable fallback controls.

## [0.8.2] - 2026-12-31

### Added

- Added local OTP runtime build fallback when prebuilt GitHub runtime download fails (enabled by default, disable with `DALA_OTP_LOCAL_BUILD_FALLBACK=0`). Supports all prebuilt targets (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`), can reuse local tarballs or run repo `scripts/release/*` provisioning, caches results in the normal `~/.dala/cache/` location, and reports actionable diagnostics combining download and local-build failures.

## [0.8.1] - 2026-12-31

### Fixed

- Fixed `DalaDev.Evidence.run/3` crashing when `:log_dir` was explicitly `nil` (e.g. native build default context), which caused `Path.join(nil, "*.log")` / `IO.chardata_to_string/1` failures during log pruning and broke native build evidence capture; `nil` now falls back to the default log directory and `Evidence.prune_logs/2` is nil-safe.

## [0.8.0] - 2026-12-31

### Added

- Shared diagnostics/reporting contract (`DalaDev.Diagnostic`/`Diagnostics`) with stable IDs, severities, remediation, log paths, JSON mapping, and warning-vs-error exit semantics.
- Shared external command evidence runner (`DalaDev.Evidence`) that captures full logs under `.dala/logs/`, bounded output excerpts, missing-executable results, and retention.
- `mix dala.doctor` structured report with `--json`, `--quiet`, `--verbose`, `--section`, reusable `Doctor.preflight/2`, and expanded checks (project/config validation, toolchain/OTP cache/tool-version checks).
- Native build structured reports (`NativeBuild.build_all_report/1`) with per-platform/target results, stage-tagged evidence, classified Android/iOS failure remediation, per-device APK install outcomes, and JSON-ready diagnostics.
- `mix dala.deploy` structured deploy report (`Deployer.deploy_all_report/1`), side-effect-free `--dry-run` plan, preflight checks, skipped-target reporting, and single-document JSON output.
- `mix dala.connect` structured connect report (`Connector.connect_all_report/1`), `--device`/`--timeout`/`--json`/`--quiet`/`--verbose` options, preflight checks, phase-tagged failures, and explicit exit-status behavior.

### Changed

- `--json` mode now reserves stdout for a single JSON document while routing human progress to stderr; `--quiet` is errors-only; non-zero exit on error-severity diagnostics.
- `mix dala.deploy --dry-run` no longer fetches deps, compiles, persists beam flags, builds, or mutates devices; it reports the planned targets/build/beam-flag actions.
- Native/deploy/connect flows now surface skipped/unavailable targets and missing-tool/preflight failures with actionable remediation instead of silent skips or crashes.

## [0.7.1]

### Fixed

- Fixed `DalaDev.Benchmark.resolve_node(:all_nodes)` to resolve to the local node instead of returning the `:all_nodes` atom.
- Fixed Android/iOS battery benchmark polling to pass tick options as a map matching `DalaDev.Bench.Session.tick/6`, avoiding option-shape/type mismatches.
- Fixed `mix dala.screen --capture` output to report the saved file path when `--save-as` is used and the captured byte count when no output path is requested.
- Removed redundant clauses/guards and unused aliases across debugger, remote, benchmark, battery-summary, emulator, and TUI code paths to eliminate compiler/type warnings.
- Suppressed undefined-module compile warnings for optional runtime dependencies (`Phoenix.PubSub`, `DalaDev.Server.Endpoint`, `IEx`) in server and task modules while preserving runtime behavior.

## [0.7.0] - 2026-12-30

### Added

- Interactive TUI workflows for running tasks, deploying to selected devices, inspecting remote nodes, and starting/stopping device log streams with managed background jobs and explicit status/cancellation states.
- TUI task argument/confirmation prompts, a scrollable bounded output buffer, mouse click/scroll support, and improved keyboard/modal navigation.
- New TUI modules for input mapping, layout/hit-testing, output buffering, and async job execution (`DalaDev.Tui.Input`, `DalaDev.Tui.Layout`, `DalaDev.Tui.OutputBuffer`, `DalaDev.Tui.Runner`).

### Changed

- TUI refresh, inspection, and device actions now run asynchronously to keep the interface responsive during slow operations.
- Updated TUI help/footer text, module docs, and `guides/tui.md` to reflect the new interaction model.

## [0.6.1] - 2026-12-28

### Added

- Troubleshooting guidance for Android native builds failing with missing `libdala_nif.a` / `no known rule to make it`, including the `CARGO_TARGET_DIR` CMakeLists patch and `.cxx` clean/rebuild steps.

## [0.6.0]

### Changed

- Condensed and standardized the six guides in `guides/`, with small related updates to `README.md`, `build_release.md`, and `scripts/release/README.md` for consistency.
- Added small internal testability seams (injectable command/RPC runners and option hooks) across connector, deploy, discovery, file transfer, logging, screen capture, tunnel, and bench modules to support deterministic unit tests.

### Added

- Expanded unit test coverage for core modules and Mix tasks, including new seam-focused tests for app/deploy flows, device discovery/control, file transfer, server components, and CLI task paths.

## [0.5.2] - 2026-12-28

### Fixed

- Fixed OTP runtime downloads failing on Elixir 1.20 with
  `ArgumentError: invalid option :timeout` by running `curl` through
  `DalaDev.Cmd` timeout handling. Download errors now return
  `{:error, reason}` cleanly and remove partial cache directories.

## [0.5.0]

### Added

- Interactive TUI dashboard via `mix dala_dev.tui` for browsing devices, tasks, and deployment state (`ex_ratatui`-based).
- Shared command/CLI helpers (`DalaDev.Cmd`, `DalaDev.CLI`) and `DalaDev.Utils.normalize_cli_args/1` for consistent argument handling (including underscored long flags).
- `DalaDev.Config.load_dala_config_from/1` test seam for reading `dala.exs` from an explicit project directory.

### Changed

- Refactored the codebase for modularity: split native build, deploy, and iOS discovery logic into focused modules (`DalaDev.Build.*`, `DalaDev.Deploy.*`, `DalaDev.Discovery.IOS.*`) with shared helpers.
- Improved stability across device control, file transfer, emulator, and deployment flows.
- Hardened ADB command execution with timeout handling and centralized command execution.

### Internal

- Added CI workflow.

## [0.3.3] - 2026-06-09

### Changed

- Updated skills and project documentation.

## [0.3.2] - 2026-06-03

### Changed

- Removed obsolete code and documentation.

## [0.3.1] - 2026-06-03

### Changed

- Documentation updates.

## [0.3.0] - 2026-05-26

### Added

- File transfer support (`mix dala.push_file`, `mix dala.pull_file`, `mix dala.sync`, `mix dala.file_ls`).

## [0.2.1] - 2026-05-19

### Changed

- Updated project logo/assets.

## [0.2.0] - 2026-05-18

### Changed

- Feature and documentation updates.

### Fixed

- Bug fixes.

## [0.1.0] - 2026-05-13

### Changed

- Documentation and licensing updates.
