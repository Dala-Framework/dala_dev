# Development Workflow Guide

## Purpose

Day-to-day workflow for running, updating, and debugging Dala apps with `dala_dev`.

## Prerequisites

- Elixir/Mix and a Dala project
- `dala_dev` available in the project
- iOS: Xcode + command line tools (macOS)
- Android: Android SDK + ADB
- A connected device or running emulator/simulator

New to Dala? Start with [beginner_guide.md](beginner_guide.md).

## Common workflows

### Run / deploy

```bash
mix dala.devices
mix dala.deploy                 # first available device
mix dala.deploy --device <id>   # specific device
```

Use full deploy for first install, native/runtime changes, or a clean reinstall (`--force`).

### Fast iteration

```bash
mix dala.watch --device <id>    # auto-push changed BEAMs on save
mix dala.push --device <id>     # one-off hot push
mix dala.watch_stop
```

Use hot push/watch for Elixir code changes. Use full `mix dala.deploy` when native code, config, or runtime packaging changes.

### Connect and inspect

```bash
mix dala.connect --device <id>  # IEx session on running app
mix dala.logs --device <id>     # stream device logs
mix dala.debug                  # interactive debugging
mix dala.observer               # web observer for a remote node
```

Useful combos:

```bash
# Quick fix loop
mix dala.connect --device <id>
# reproduce/fix locally
mix dala.push --device <id>

# Watch loop
mix dala.watch --device <id>
# edit code, test on device
mix dala.watch_stop
```

### UI, files, and device utilities

```bash
mix dala.screen                 # screenshot/video/preview
mix dala.shell --device <id>    # app sandbox shell
mix dala.push_file --device <id> ./local/path /dest
mix dala.pull_file --device <id> /remote/path ./local
mix dala.reset --device <id>    # force-stop/clear logs
```

See [dala_commands.md](dala_commands.md) for full command options.

### Dashboard / web tools

```bash
mix dala.server                 # dev dashboard (localhost:4040)
mix dala.web                    # full web UI
```

If optional server deps are missing, follow the install hint from the task.

## Troubleshooting pointers

- **Setup issues:** `mix dala.doctor`
- **No device found:** `mix dala.devices`, check USB debugging/trust, or start an emulator with `mix dala.emulators`
- **Changes not applied:** use `mix dala.push` for BEAM-only changes; use `mix dala.deploy` after native/config changes
- **Stale/broken app state:** `mix dala.reset --device <id>` (add `--data` only when you want a wipe)
- **Port conflicts/connectivity:** `mix dala.port` and `mix dala.connect`
- **Android native build fails with `libdala_nif.a` missing / "no known rule to make it":** stale CMake cache or a generated `android/app/src/main/jni/CMakeLists.txt` missing `CARGO_TARGET_DIR` for the `dala_nif` build (Hex-dep layout puts the lib under `native/dala_nif/target/...` instead of `${DALA_DIR}/target/...`). Patch the `dala_nif` `execute_process` env to include `"CARGO_TARGET_DIR=${DALA_DIR}/target"`, then clean and rebuild: `rm -rf android/app/.cxx && mix dala.deploy --android --native`.
- **More detail:** [dala_commands.md](dala_commands.md), [architecture.md](architecture.md), [../README.md](../README.md)
