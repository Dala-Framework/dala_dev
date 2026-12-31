# Design

## Context

See `proposal.md` for motivation and the capability specs for required behavior. The current implementation has four independent reporting paths:

- `DalaDev.Output` is the shared printer and tracks `quiet`/`json` flags, but `json` only sets an application env flag. Tasks still print human text with `info/step/success/error`, and only some tasks emit a JSON blob at the end, so stdout is not reliably machine-readable.
- `DalaDev.Doctor` prints private `{level, label, detail, fix}` tuples, reads `dala.exs` with `Config.Reader.read!/1`, and uses process-dictionary seams (`:dala_doctor_sys_cmd`, `:dala_doctor_find_exe`) for tests. It has no structured result, no CLI parsing, and no filtering/JSON/verbose support.
- `DalaDev.NativeBuild.build_all/1` returns a boolean and streams child output through `System.cmd/...+ into: IO.stream()`. Build failures return generic strings, install failures are only warnings, and the release task has a `:build_all` hook that returns a boolean.
- `DalaDev.Deployer.deploy_all/1` returns `{[deployed], [failed]}` device structs with an `error` string. Android deploy sub-steps ignore several return values, unauthorized Android devices are filtered out before reporting, `mix dala.deploy --dry-run` still runs `deps.get`/compile and can write `dala.exs`, and `--json` output is mixed with human text. iOS deploy and discovery paths call `System.cmd` directly, so a missing executable raises instead of producing a diagnostic.
- `DalaDev.Connector.connect_all/1` uses injected option hooks and process-dictionary seams for tests. It hardcodes the local node name `dala_dev@127.0.0.1`, ignores restart/launch return values, reports wait failures as plain timeout strings, and `mix dala.connect` ignores `failed` results and exits zero when nothing connects; `--name` is applied only after `connect_all` has already started distribution.
- Tests are hermetic mostly through those process-dictionary and hook seams plus mock device discovery. New code should keep those seams working and add equivalent seams for command execution, clocks/timeouts, and preflight checks.

## Goals / Non-Goals

**Goals:**

- One shared diagnostic/result vocabulary used by doctor checks, preflight checks, native build results, deploy results, and connect results.
- Consistent output contract: human guidance, quiet errors-only, valid single-document JSON on stdout, and reliable exit codes.
- Preserve evidence for external-command failures (command, exit status, relevant output tail, full log artifact path) and turn known failures into actionable remediation with a generic fallback.
- Structured per-platform build results and per-device deploy/connect results that flow into task summaries and JSON without losing partial success or skipped targets.
- Deterministic unit tests that do not require real devices, network, or timing sleeps.

**Non-Goals:**

- Installing tools, fixing configurations, or running `brew`/`mix install` automatically. The system reports remediation; it does not execute it.
- Redesigning target-selection/confirmation policy or changing the existing `--device`/`--all` semantics; targets are displayed more clearly but no new interactive prompt is introduced.
- Changing Dala runtime/native C, Swift, Rust, or `build_device.sh` build logic, or replacing provisioning profile resolution.
- Adding a persistent log viewer, log rotation daemon, or streaming device logs during connect wait.

## Decisions

### 1. A `DalaDev.Diagnostic` struct is the common failure/success unit

Fields: stable `id` (namespaced string such as `doctor.tools.adb`, `build.android.gradle`, `deploy.target.not_found`), `severity` (`:ok | :warn | :error`), `summary`, optional `detail`, optional `remediation` (list of actionable strings), optional `log_path`, and optional structured `data` map (platform, target, stage, method, command, exit_code). Constructors produce these structs; `to_map/1` produces JSON-ready maps with string keys.

Alternatives considered: reusing raw tuples keeps the code small but cannot carry evidence or stable ids; embedding JSON strings in device structs would couple diagnostics to one command. A struct plus `to_map/1` keeps rendering and serialization in one place while allowing command-specific fields in `data`.

`DalaDev.Diagnostics` (new) provides aggregation helpers: severity counts, `any_error?/1`, `to_map/1`, human rendering, JSON rendering, and a `fail_if_errors!/1`-style exit helper. CLI errors such as invalid flags use the same diagnostic shape where practical.

### 2. Output modes have an explicit stdout contract

Extend `DalaDev.Output` with `verbose` state, `Output.json/1` for final JSON emission, and mode-aware routing:

- Human mode: current behavior.
- Quiet mode: suppress info/step/success; keep warnings, errors, and remediation.
- JSON mode: stdout is reserved for the final JSON document. Human progress/diagnostics and streamed command output go to stderr or are suppressed; final JSON is written once with `Output.json/1` and always contains all diagnostics, including errors. Failed runs still emit JSON before raising.

Tasks configure output from parsed CLI options via `DalaDev.CLI.configure_output/1` (add `verbose`). All four commands accept `--quiet` and `--json`; doctor also accepts `--verbose`. `Mix.raise/1` remains the failure exit mechanism so Mix prints a non-zero exit and existing tests expecting `Mix.Error` keep working; warnings do not raise. Exit code is 0 only when no `:error` diagnostic is present.

### 3. Command evidence is captured through a shared runner with an injectable executor

Add a diagnostic command runner that:

- Removes the executable-missing crash by checking availability or catching `System.cmd` `:enoent` and returning a structured missing-tool error.
- Streams/forwards output for interactive progress while appending it to a per-run log file under `.dala/logs/` (configurable directory) and keeping a bounded tail (last N lines, capped bytes) in memory.
- Records command, args, exit code, log path, and tail in a diagnostic.
- Provides a test/convenience seam (injectable runner function and log directory) so tests can return deterministic output/exit codes without running Gradle/Xcode/adb.
- Preserves the existing `bash gradlew ...` invocation shape for Gradle to avoid the inherited-pipe hang documented in `NativeBuild`.

A simple retention policy prunes old `.dala/logs` entries (for example keep the newest 20 files) so logs do not grow without bound. Existing ad-hoc `System.cmd` seams in `Deploy.Android`, `Deploy.Ios`, `Connector`, and `Doctor` remain honored; new capture paths use the shared runner.

### 4. Doctor is a reusable check suite, not just a printer

Refactor `DalaDev.Doctor` into:

- A check collection phase returning a `DalaDev.Diagnostics.Report`-like structure (`sections`, each a list of diagnostics) with stable ids, grouped as Tools, Project, Build, OTP Cache, Devices, Environment.
- A rendering phase that prints human/quiet/verbose output or JSON and raises on errors.
- A public preflight entry point (for example `Doctor.preflight(sections, opts)`) returning the selected diagnostics without printing, suitable for build/deploy/connect.

Doctor keeps its process-dictionary seams for system commands and executable lookup and adds escape hatches for config loading and discovery so tests stay hermetic. `Config.Reader.read!` and file operations are wrapped so malformed/unreadable files become error diagnostics and remaining sections still run. New checks cover `elixir_lib`, OTP cache validity (including physical iOS cache and the iOS device EPMD-source requirements already encoded in `OtpDownloader`), and `.tool-versions` expectation comparison when present. `--section` filters by section name before executing checks; `--verbose` includes command/output evidence.

Preflight reuse: build, deploy, and connect call `Doctor.preflight` for the checks relevant to the requested platforms/operation before doing long or device-mutating work. Only `:error` diagnostics block; warnings are carried into command output/JSON but do not abort. A task-level injectable preflight hook keeps existing dry-run and hook tests deterministic. The task points users to `mix dala.doctor --section <name>` in remediation text.

### 5. Native build returns structured results; boolean wrapper stays for compatibility

Add a structured build result per platform target (platform, target variant, status `:ok | :error | :skipped`, stage, diagnostic, log path). `NativeBuild.build_all_report/1` (naming to be finalized during implementation) returns the list plus overall status; `build_all/1` remains a boolean wrapper for the release task and existing callers.

- Each build step is wrapped with a stage atom (`:config`, `:otp`, `:prepare`, `:gradle`, `:build_script`, `:signing`, `:install`, `:otp_push`) so errors carry where they happened.
- Gradle, `ios/build.sh`, and `build_device.sh` output goes through the evidence runner. A classifier maps recognizable errors to remediation:
  - Android: missing toolchain(`adb`/SDK/local.properties), JDK version, Gradle task failure, APK install failure.
  - iOS: missing Xcode/xcrun, `xcodebuild` signing/provisioning errors using existing `DalaDev.Provision.diagnose_xcodebuild_failure/1`, missing signing identity/profile (existing messages), missing simulator/physical device, script failures.
  - Fallback: preserve exit code, excerpt, log path, and exact rerun command.
- `adb_install_all` returns per-device install outcomes instead of swallowing failures; any failed install for a targeted device makes the Android result an error with device-specific diagnostics, and OTP push is not attempted for failed installs. Controlled skips (platform not scaffolded/toolchain absent) return `:skipped` with reason; when a platform was explicitly requested (`--android`/`--ios`), missing toolchain produces `:error`. Existing default behavior of skipping an unavailable toolchain without failing remains for implicit platforms, but is visibly reported.
- Tests inject a fake external command runner and discovery/hook functions; pure classifiers are tested directly.

### 6. Deploy returns per-target results with stage, skip, and JSON data

Add a structured deploy result per target (device or skipped target) and `Deployer.deploy_all_report/1` while keeping `deploy_all/1` returning the existing `{deployed, failed}` shape for callers/tests (a thin adapter over the report). The task uses the report for rendering and JSON.

- Discovery/filtering: filter by `--device` first (across all discovered platforms), then classify each discovered device as usable or skipped (`unauthorized`, `offline`, app missing when detected). Do not drop unauthorized devices before matching; include them in the result with reason/remediation. If a requested `--device` matches nothing, emit an error naming available device ids. If no usable target remains (including the all-unauthorized case), emit an error and exit non-zero. `--dry-run` still prints the plan and exits zero.
- Per-device stage reporting: deploy functions return stage-tagged results (`:check_app`, `:otp_check`, `:push`, `:stdlib_sync`, `:beam_flags`, `:priv`, `:restart`, `:hot_push`/`:dist`). Fatal failures (missing package, missing ERTS, push failure, restart failure, dist push failure) fail the device; non-fatal best-effort failures (e.g. priv push warning) remain visible warnings in the diagnostic data rather than being silently discarded. `Deploy.Android.restart_android` and iOS terminate/launch calls inspect their command results; a non-zero exit becomes a restart-stage failure with the output excerpt and bundle/package remediation.
- Missing executables (`adb`, `rsync`, `xcrun`, `devicectl`) are caught and reported as structured errors with install/configure hints instead of crashing. Deploy uses the shared runner where practical and keeps its existing test seams.
- `--dry-run` is handled before `deps.get`, compilation, beam-flag persistence, and any device commands. It resolves platforms/targets/devices from read-only discovery, prints usable and skipped targets, the native build plan (targets/stages that would run), the beam flags that would be used or saved (without writing `dala.exs`), and the beam count from the existing build output if present. Existing tests expecting dry-run to save beam flags change to assert no file write and displayed would-save value.
- `--json` emits one document shaped like `%{ok: boolean, exit_code: 0|1, build: [...], deploy: %{deployed: [...], failed: [...], skipped: [...]}, preflight: [...], diagnostics: [...]}` (exact schema shared with other commands via `Diagnostic.to_map/1`). Human progress is routed off stdout; if compile/deps run in JSON mode their output is captured/redirected to stderr/log so stdout stays parseable. On failure, JSON is emitted before raising.
- Preflight: actual (non-dry-run) native deploys run build/platform preflight before compilation/deps and abort on `:error`; non-native device deploys run the relevant tool/project preflight before device operations. A test hook can stub preflight results.

Target confirmation policy is intentionally unchanged: targets and skips are displayed before execution, but existing `--device`/`--all`/default-all behavior remains to avoid breaking non-interactive workflows.

### 7. Connect gains selection/timeout/name options and structured failures

Task changes: parse `--device`, `--timeout <seconds>` (validated positive), `--json`, `--quiet`, `--verbose` in addition to existing switches; configure output from parsed opts; pass `device`, `timeout_ms`, and `name` through to the connector.

Connector changes:

- Report pipeline: `connect_all_report/1` returns structured connected/skipped/failed device results plus diagnostics; `connect_all/1` remains a compatibility wrapper returning `{connected, failed_devices}` with error strings so existing tests/hooks keep working.
- Ordering and preflight: discover (read-only), apply `--device` filter (including unauthorized matches), validate required tools for the platforms actually present, then start local distribution (with requested name) before tunnel/restart mutations. An empty filter match is an error listing available ids before any mutation.
- Skip unauthorized devices before tunnel setup; record them as skipped with the USB-debugging remediation. Continue with usable devices; all-skipped/all-failed returns no connections and non-zero from the task.
- Local distribution: `ensure_local_dist` accepts the requested node name; if distribution is already alive under another name, keep it, connect nodes, and emit a warning diagnostic about the mismatch. `Node.start` results continue through `handle_dist_start/2` behavior (add an arity/variant for custom name while keeping the public `/2` seam).
- Restart/launch evidence: check return values from Android `restart_app` and iOS `terminate_app`/`launch_app`/`restart_app_physical`; a non-zero result becomes a failed device at phase `:restart`/`:launch` with output excerpt and remediation (install via native deploy, verify booted simulator/bundle id). Failed restart devices skip the wait phase.
- Wait failures: `wait_for_node` returns structured timeout diagnostics with node, configured timeout, phase `:wait`, and platform-specific remediation (Android: app installed/distribution delay/logcat hint; iOS simulator: deploy/booted/bundle; iOS physical: network/WiFi/USB/Tailscale and relaunch requirement). Existing `print_fix_hint` behavior is preserved/expanded.
- Output/exit: task emits human/quiet or one JSON document (`connected`, `failed`, `skipped`, `diagnostics`), skips interactive IEx when `--json` is set (node list still included), and exits non-zero when zero nodes connect (including no devices or only skipped devices) while exiting zero on partial success with failure details. Preserve the existing IEx handoff via hooks/`default_iex_start`.
- Existing hook options (`discover`, `setup_tunnels`, `kill_stale_fn`, `restart_app`, `ensure_dist`, `enable_accessibility`, `wait_for_nodes`) and `connect_task_hooks` remain supported; new options (`device`, `timeout_ms`, `name`, preflight) are additive and can be stubbed in tests.

## Risks / Trade-offs

- [Structured output/exit changes break existing scripts/tests] → Keep legacy wrapper APIs and existing flags; explicitly update tests for dry-run no-write, valid JSON stdout, and non-zero exit when nothing connects; call out behavior changes in task docs.
- [Streaming child output while capturing can hang when build workers inherit pipes] → Preserve the `bash scriptpath` Gradle invocation pattern, read through a dedicated runner with explicit close handling, keep an injectable executor for tests, and fall back to full capture+post-run excerpt if streaming cannot close cleanly.
- [Preflight checks become false blockers on platform-specific or minimal setups] → Select checks by requested/present platforms, make optional/missing-scaffold cases warnings, abort only on `:error`, and cover healthy/no-platform projects in tests.
- [Log files accumulate] → Store under a predictable `.dala/logs` directory with bounded tail in diagnostics and prune older log files to a fixed retention count.
- [Atom creation from user-supplied `--name`] → Validate the `node@host` shape before converting; document that node names must be atoms, matching `Node.start/2` requirements.
- [Doctor refactor breaks existing tuple-based tests] → Keep `Doctor.run/1` behavior and test seams, add detailed tests for new sections/modes, and keep `Mix.Error` on failures.

## Migration Plan

Implement incrementally on the existing modules: (1) diagnostic/output/evidence helpers with unit tests; (2) doctor structured checks and preflight API; (3) native build structured results and classifiers; (4) deploy report, dry-run, preflight, and JSON; (5) connect options, preflight, failure phases, JSON, and exit status; (6) update task docs and existing tests. No data or configuration migration is required. Rollback is a straightforward revert because legacy wrapper functions and CLI flags remain.

## Open Questions

None.
