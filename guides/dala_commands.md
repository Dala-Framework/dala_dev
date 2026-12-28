# Dala Commands Guide

## Purpose

Compact index of `mix dala.*` commands. For full flags/options, run `mix help <task>`.

## Setup / core

| Command | Purpose | Example / notes |
| --- | --- | --- |
| `mix dala.install` | First-run setup (OTP runtime, icons, `dala.exs`). | `mix dala.install` |
| `mix dala.doctor` | Diagnose local toolchain/config issues. | `mix dala.doctor` |
| `mix dala.devices` | List connected Android/iOS devices and simulators. | `mix dala.devices` |
| `mix dala.connect` | Tunnel + restart + connect IEx to running Dala nodes. | `mix dala.connect --name dev1@127.0.0.1`; `--no-iex`, `--cookie` |
| `mix dala.deploy` | Full build/package/install/launch to device. | `mix dala.deploy --device <id>`; `--force`; `--beam-flags/--schedulers` for runtime flags |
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
| `mix dala.release` | Build signed iOS `.ipa`. | `mix dala.release` |
| `mix dala.publish` | Upload iOS build to App Store Connect/TestFlight. | `mix dala.publish` |
| `mix dala.release.android` | Build signed Android `.aab`. | `mix dala.release.android` |
| `mix dala.publish.android` | Upload Android build to Google Play. | `mix dala.publish.android --track internal` |
| `mix dala.provision` | Manage iOS provisioning profiles/certs. | `mix dala.provision --distribution` |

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

## Tips

- Use `--device <id>` from `mix dala.devices` to target a specific device.
- Use `mix dala.connect --name <node@host>` for multiple simultaneous sessions.
- For full option docs and edge cases, prefer `mix help <task>` over copying long examples.
- See also: [development_workflow.md](development_workflow.md), [release_and_packaging.md](release_and_packaging.md), [../README.md](../README.md).
