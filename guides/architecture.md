# Architecture Guide

## Purpose

High-level map of how `dala_dev` discovers devices, tunnels distribution, builds/deploys apps, and exposes dev tooling.

For system-wide rules and operational gotchas, see [../AGENTS.md](../AGENTS.md). For OTP release build details, see [../build_release.md](../build_release.md).

## System map

```text
Developer machine
  dala app source -> dala_dev (Mix tasks + libs) -> platform tools -> device/simulator
                         |                              |
                         |                              + Android: adb, Gradle, Android SDK
                         |                              + iOS: xcrun/xcodebuild/devicectl (+ libimobiledevice)
                         +-> Erlang distribution (EPMD + dist port) via tunnel
```

**Three repos:** `dala` (runtime/framework), `dala_dev` (this repo: tooling), `dala_new` (project generator).

## Key layers / data flows

### 1. Discovery (`DalaDev.Discovery.*`)
- **Android:** parses `adb devices -l` into `%DalaDev.Device{}` (`platform: :android`, serial, type, status).
- **iOS:** parses `xcrun simctl list --json` for simulators and uses devicectl/libimobiledevice paths for physical devices.
- Result is a normalized device struct used by deploy/connect/tunnel.

### 2. Tunnel (`DalaDev.Tunnel`)
- Makes Erlang distribution reachable between host and device.
- **Android:** `adb reverse tcp:4369 tcp:4369` (EPMD) + `adb forward tcp:<dist> tcp:<dist>`.
- **iOS simulator:** shares host network (no tunnel).
- **iOS physical:** uses device-side EPMD/LAN path as available.

### 3. Deploy (`DalaDev.Deployer`, `DalaDev.HotPush`)
- **Full deploy (`mix dala.deploy`):** resolve target device -> narrow platform/build target -> build/package -> install/launch.
- **Hot push (`mix dala.push`/watch):** push changed `.beam` files over distribution and reload modules (no reinstall).
- `DalaDev.NativeBuild.narrow_platforms_for_device/2` is the single source of truth for device->platform narrowing.

### 4. Build / OTP (`DalaDev.NativeBuild`, `DalaDev.OtpDownloader`)
- Builds Android APK / iOS app bundles and manages prebuilt OTP runtimes.
- OTP runtimes are cached under `~/.dala/runtimes/`; schema validation controls cache invalidation.
- Cross-compile/release scripts live in `scripts/release/` (see `build_release.md`).

### 5. Dev UI / observability
- **TUI:** `DalaDev.Tui.*` (interactive terminal UI).
- **Dashboard/server:** `DalaDev.Server.*` (`mix dala.server` / `mix dala.web`).
- **Debug/log/trace:** `DalaDev.Debugger`, `LogCollector`, `Tracing`, `Observer`, `CrashDump`.

## Key modules / seams

- `DalaDev.Device` — normalized device model.
- `DalaDev.Discovery.Android` / `DalaDev.Discovery.IOS` — platform discovery/parsing.
- `DalaDev.Connector` / `DalaDev.Tunnel` — connect + distribution setup.
- `DalaDev.Deployer` / `DalaDev.HotPush` — full deploy vs hot reload.
- `DalaDev.NativeBuild` / `DalaDev.Paths` / `DalaDev.OtpDownloader` — build/runtime paths and artifacts.
- `DalaDev.Config` — `dala.exs` config.
- `DalaDev.Release.*` / `DalaDev.Provision` — release and iOS signing helpers.
- `DalaDev.Emulators`, `ScreenCapture`, `FileTransfer`, `Bench.*` — device utilities.

Public parsing/narrowing functions are intentionally exposed for tests (see AGENTS.md "Public API Seams").

## Gotchas / pointers

- Use `Regex.compile!/2` (runtime) for regexes that may hit OTP 28 compile-time issues.
- Always narrow platform by resolved device ID before build/deploy decisions.
- iOS simulator vs physical device are different build paths.
- Android distribution startup is deferred in the Dala runtime (see AGENTS.md gotcha).
- Bump OTP schema version (not hash) when tarball structure changes.

More: [../AGENTS.md](../AGENTS.md), [../README.md](../README.md), [dala_commands.md](dala_commands.md).
