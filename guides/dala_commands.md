# Dala Commands Guide

## Purpose

Compact index of `mix dala.*` commands. For full flags/options, run `mix help <task>`.
For a short task-specific guide (summary + example) without running the task, use `-h` or `--help` (for example: `mix dala.deploy -h`).

## Setup / core

| Command | Purpose | Example / notes |
| --- | --- | --- |
| `mix dala.install` | First-run setup (OTP runtime, icons, `dala.exs`). | `mix dala.install` |
| `mix dala.doctor` | Diagnose local toolchain/config issues. | `mix dala.doctor`; `--section Build`; `--json`; `--quiet`; `--verbose` |
| `mix dala.devices` | List connected Android/iOS devices and simulators. | `mix dala.devices` |
| `mix dala.connect` | Tunnel + restart + connect IEx to running Dala nodes. | `mix dala.connect --device <id> --timeout 25 --name dev1@127.0.0.1`; `--no-iex`, `--cookie`, `--json`, `--quiet`, `--verbose` |
| `mix dala.deploy` | Full build/package/install/launch to device. | `mix dala.deploy --device <id>`; `--native`; `--dry-run`; `--skip-preflight` (local recovery/diagnosis only; still reports diagnostics); `--beam-flags/--schedulers` for runtime flags; `--json`, `--quiet`, `--verbose` |
| `mix dala.emulators` | List/launch/stop emulators/simulators. | `mix dala.emulators launch "Pixel_6_API_33"`; `--recipe selinux-off` |

## Develop / iterate

| Command | Purpose | Example / notes |
| --- | --- | --- |
| `mix dala.watch` | Watch files and auto-push changed BEAMs. | `mix dala.watch --device <id>` |
| `mix dala.watch_stop` | Stop a running watch session. | `mix dala.watch_stop` |
| `mix dala.push` | One-off hot push of changed BEAM modules. | `mix dala.push --device <id>` |
| `mix dala.server` | Start dev dashboard (localhost:4040). | `mix dala.server` |
| `mix dala.web` | Start full web UI. | `mix dala.web` |
| `mix dala.logs` | Stream/filter device logs. | `mix dala.logs --device <id> --level error` |
| `mix dala.debug` | Interactive remote debugging. | `mix dala.debug --node <node@host>` |
| `mix dala.observer` | Web observer for a remote node. | `mix dala.observer --node <node@host>` |
| `mix dala.trace` | Distributed tracing. | `mix dala.trace --modules MyApp.Core --duration 60` |

## Device utilities

| Command | Purpose | Example / notes |
| --- | --- | --- |
| `mix dala.screen` | Screenshot/video/live preview/baselines. | `mix dala.screen`; `--baseline name`; `--compare name` |
| `mix dala.reset` | Force-stop app, clear logcat; optional data wipe. | `mix dala.reset --device <id>`; `--data` |
| `mix dala.shell` | Shell into app sandbox or run one command. | `mix dala.shell --device <id>`; `--exec "ls"` |
| `mix dala.port` | Show Dala port map / detect host port squatters. | `mix dala.port` |
| `mix dala.link` | Open URL/deep link on device. | `mix dala.link "myapp://path"` |
| `mix dala.clipboard` | Read/set device clipboard (iOS sim). | `mix dala.clipboard --set "text"` |
| `mix dala.location` | Spoof emulator/simulator location. | `mix dala.location 37.78,-122.41` |
| `mix dala.push_file` | Push file/dir to device. | `mix dala.push_file --device <id> ./local /dest` |
| `mix dala.pull_file` | Pull file/dir from device. | `mix dala.pull_file --device <id> /remote ./local` |
| `mix dala.sync` | Bidirectional dir sync. | `mix dala.sync --device <id> ./local /remote` |
| `mix dala.file_ls` | List remote files. | `mix dala.file_ls --device <id> /path` |

## Build / release

| Command | Purpose | Example / notes |
| --- | --- | --- |
| `mix dala.prebuild` | Prebuild missing native artifacts (canonical step used by build/deploy/install). | `mix dala.prebuild --android`; `--json/--quiet/--verbose` |
| `mix dala.build` | Build native artifacts (no device install/BEAM push). | `mix dala.build --android`; `--ios --device <udid>`; `--release`; `--json/--quiet/--verbose` |
| `mix dala.release` | Build signed iOS `.ipa`. | `mix dala.release` |
| `mix dala.publish` | Upload iOS build to App Store Connect/TestFlight. | `mix dala.publish` |
| `mix dala.release.android` | Build signed Android `.aab`. | `mix dala.release.android` |
| `mix dala.publish.android` | Upload Android build to Google Play. | `mix dala.publish.android --track internal` |
| `mix dala.provision` | Manage iOS provisioning profiles/certs. | `mix dala.provision --distribution` |

Native build failures (`mix dala.deploy --native`, release tasks) report per-platform status (`ok`/`error`/`skipped`), failed stage, exit code, a bounded output excerpt, and a full log under `.dala/logs/`. Common Android SDK/local.properties/Java/Gradle/APK-install and iOS Xcode/signing/provisioning errors include remediation; unknown failures include the rerun command and log path. An explicitly requested platform with a missing toolchain is an error; an implicit platform is reported as skipped.

## Benchmarks / diagnostics

| Command | Purpose | Example / notes |
| --- | --- | --- |
| `mix dala.bench` | Run performance benchmarks on a node. | `mix dala.bench` |
| `mix dala.battery_bench_android` | Android battery benchmark. | see `mix help dala.battery_bench_android` |
| `mix dala.battery_bench_ios` | iOS battery benchmark. | see `mix help dala.battery_bench_ios` |
| `mix dala.env` | Machine-readable dev environment snapshot. | `mix dala.env --json` |
| `mix dala.cache` | Show/clear Dala caches. | `mix dala.cache show` |

## Project / codegen utilities

| Command | Purpose | Example / notes |
| --- | --- | --- |
| `mix dala.enable` | Enable optional Dala features (camera/photos/etc.). | `mix dala.enable camera` |
| `mix dala.icon` | Regenerate app icons from source image. | `mix dala.icon --source icon.png` |
| `mix dala.routes` | Validate navigation destinations. | `mix dala.routes` |
| `mix dala.gen.live_screen` | Generate LiveView + Dala screen pair. | `mix help dala.gen.live_screen` |

## Diagnostics, output modes, and exit codes

`mix dala.doctor`, `mix dala.build`, `mix dala.deploy`, and `mix dala.connect` share one reporting contract:

| Flag | Effect |
| --- | --- |
| `--json` | Writes a single JSON document to stdout; human progress goes to stderr. Failures emit JSON before exiting non-zero. |
| `--quiet` | Errors only: suppresses progress/success/warnings and warning remediation; keeps error diagnostics and their remediation. |
| `--verbose` | Adds command evidence, captured output excerpts, and `.dala/logs/` paths. |

Exit status is `0` when no diagnostic has severity `error` (warnings are non-fatal) and non-zero otherwise. Errors finish through `Mix.raise`; failed JSON documents include `"ok": false` and `"exit_code": 1`.

Diagnostic JSON fields: `id`, `severity` (`"ok" | "warn" | "error"`), `summary`, `detail`, `remediation` (list), `log_path`, and `data`. External command evidence is written under `.dala/logs/` (newest 20 retained) with a bounded output tail in the diagnostic.

### `mix dala.doctor`

Sections: **Tools**, **Project**, **Build**, **OTP Cache**, **Devices**, **Environment**. `--section <name>` (repeatable or comma-separated, case-insensitive) executes only selected sections; unknown names fail listing valid sections.

Check ids use `doctor.<section>.<check>`, including:
`doctor.tools.adb`, `doctor.tools.adb_health`, `doctor.tools.xcodebuild`, `doctor.tools.xcrun`, `doctor.tools.android_java`, `doctor.tools.android_sdk`, `doctor.tools.android_gradle`, `doctor.tools.epmd`, `doctor.project.dala_exs`, `doctor.project.dala_dir`, `doctor.project.elixir_lib`, `doctor.project.bundle_id`, `doctor.project.tool_versions`, `doctor.build.deps`, `doctor.build.compiled`, `doctor.otp_cache.android`, `doctor.otp_cache.android_arm32`, `doctor.otp_cache.ios_sim`, `doctor.otp_cache.ios_device`, `doctor.devices.android`, `doctor.devices.ios_simulator`, `doctor.environment.port_4200`, `doctor.environment.version_alignment`.

`mix dala.doctor --json` emits `ok`, `exit_code`, `summary` (`ok`/`warn`/`error`), `sections` (`name` + `diagnostics`), and a flat `diagnostics` list. Each diagnostic has `id`, `severity`, `summary`, `detail`, `remediation`, `log_path`, and `data` (for command-backed checks this includes `command`, `exit_code`, and `output`). Build/deploy/connect preflight reuse the same ids and remediation.

### `mix dala.connect`

`mix dala.connect` accepts `--device <id>` (filter target before tunnel/restart), `--timeout <seconds>` (per-node wait), `--name node@host` (local distribution name), `--json`, `--quiet`, and `--verbose`. Unknown `--device` fails before mutations with available IDs; unauthorized devices are skipped with remediation.

Failures report phase/device/command details (discovery, tunnel, restart/launch, distribution, wait). `--json` emits one JSON document (`ok/status/exit_code/preflight/connected/failed/skipped/diagnostics`). Exit is `0` when at least one node connects (partial success allowed); non-zero when no node connects (including no devices/skipped-only).

### `mix dala.deploy`

`mix dala.deploy` runs preflight checks before mutations/builds and aborts on preflight errors with remediation (use `mix dala.doctor` for the same checks). `--skip-preflight` is an explicit local recovery/diagnosis override: preflight still runs and diagnostics are still reported, but preflight errors do not block the deploy; JSON includes `preflight_overridden`. It does not make incompatible runtimes compatible. Discovered but unusable targets (unauthorized/offline/missing app) are reported as skipped with reason/remediation; unknown `--device` fails with available ids; no usable targets fails non-zero.

`--dry-run` is side-effect free: it does not fetch deps, compile, save `beam-flags` to `dala.exs`, build native artifacts, or run device commands. It prints the target plan (usable/skipped), native build plan, and beam-flag plan (`would save`).

`--json` emits one JSON document (`ok`, `status`, `exit_code`, `preflight`, `build`, `deploy.deployed/failed/skipped`, `diagnostics`) to stdout; human progress goes to stderr. Any failed target/build/preflight exits non-zero.

## Tips

- Use `--device <id>` from `mix dala.devices` to target a specific device.
- Use `mix dala.connect --name <node@host>` for multiple simultaneous sessions.
- For full option docs and edge cases, prefer `mix help <task>` over copying long examples.
- See also: [development_workflow.md](development_workflow.md), [release_and_packaging.md](release_and_packaging.md), [../README.md](../README.md).
