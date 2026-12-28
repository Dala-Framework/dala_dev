# Beginner Guide

## Purpose

Get a first Dala app running on a device or simulator with `dala_dev`.

Dala lets you build mobile apps in Elixir/OTP. The main repos are:
- `dala` — runtime/framework
- `dala_dev` — dev/deploy tooling (this repo)
- `dala_new` — project generator

## Prerequisites

**Everyone**
- Elixir 1.18+ (`elixir --version`)
- Mix (`mix --version`)

**iOS (macOS only)**
- Xcode + command line tools (`xcode-select --install`)
- Apple Developer account (free is enough for device testing)

**Android**
- Android SDK + ADB
- Android device/emulator

Check your environment:

```bash
elixir --version
mix dala.doctor
```

## Setup / First run

### 1. Create a project

```bash
mix archive.install hex dala_new
mix dala.new my_first_app
cd my_first_app
```

This generates a normal Mix project plus `dala.exs` and a starter screen (e.g. `lib/my_first_app/home_screen.ex`).

### 2. Install mobile tooling

```bash
mix dala.install
mix dala.doctor
```

`mix dala.install` downloads/caches OTP runtimes, generates icons, and prepares `dala.exs`. Runtimes are cached under `~/.dala/runtimes/`.

### 3. Connect a device or emulator

```bash
mix dala.devices
mix dala.emulators
```

- **Android physical:** enable Developer Options + USB debugging, then connect USB.
- **Android emulator:** `mix dala.emulators launch "Pixel_6_API_33"` (example).
- **iOS simulator (macOS):** `mix dala.emulators launch "iPhone 14"` (example).
- **iOS physical:** connect USB, trust the computer, confirm it appears in `mix dala.devices`.

### 4. Deploy and iterate

```bash
mix dala.deploy
# or: mix dala.deploy --device <device_id>
```

For fast iteration after the first deploy:

```bash
mix dala.watch            # auto-push changed BEAMs
mix dala.watch_stop       # stop watcher
```

To inspect a running app interactively:

```bash
mix dala.connect --device <device_id>
```

## Next steps

- Daily workflow: [development_workflow.md](development_workflow.md)
- Command reference: [dala_commands.md](dala_commands.md)
- Release builds: [release_and_packaging.md](release_and_packaging.md)
- Enable platform features as needed: `mix dala.enable camera|photo_library|location|notifications`
- Regenerate icons: `mix dala.icon --source path/to/icon.png`

For command details, prefer `mix help <task>` and the project [README](../README.md).
