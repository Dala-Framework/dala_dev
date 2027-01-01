# dala_dev

Development tooling for [Dala](https://hexdocs.pm/dala) — the BEAM-on-device mobile framework for Elixir.

[![Hex.pm](https://img.shields.io/hexpm/v/dala_dev.svg)](https://hex.pm/packages/dala_dev)

Dual licensed under [MIT](LICENSE) (original Mob portions) and [Apache-2.0](LICENSE-APACHE-2.0) (new contributions). See [NOTICE](NOTICE).

## Installation

**Prerequisites**
- **Android:** Android SDK with `adb` in PATH, an emulator/device (API 26+).
- **iOS:** macOS with Xcode 15+, `xcrun` tools. Physical devices also need `brew install libimobiledevice` (iOS 14+, simulators 15+).
- **Both:** Elixir 1.18+ and Erlang/OTP 26+.

Add to `mix.exs` (dev only):

```elixir
def deps do
  [
    {:dala_dev, "~> 0.3", only: :dev}
  ]
end
```

Then:

```bash
mix deps.get
mix dala.install   # downloads OTP runtime, generates icons, writes dala.exs
```

## Commands

| Command | Description |
|---------|-------------|
| `mix dala.install` | First-run setup (OTP runtime, icons, `dala.exs`) |
| `mix dala.doctor` | Diagnose setup and configuration issues |
| `mix dala.devices` | List connected Android and iOS devices |
| `mix dala.emulators` | Manage and launch emulators/simulators |
| `mix dala.prebuild` | Prebuild missing native artifacts (e.g. Android Rust libs) |
| `mix dala.build` | Build native artifacts without device install/BEAM deploy (`--json`/`--quiet`) |
| `mix dala.deploy` | Build and deploy to connected devices (`--native` for full rebuild) |
| `mix dala.push` | Hot-push changed modules (no restart) |
| `mix dala.connect` | Tunnel + restart + open IEx connected to device nodes |
| `mix dala.watch` / `watch_stop` | Auto-push BEAMs on file save / stop watcher |
| `mix dala.server` / `mix dala.web` | Dev dashboard (localhost:4040) / full web UI |
| `mix dala.screen` | Capture screenshots, record video, baselines |
| `mix dala.logs` | Collect and stream logs from devices |
| `mix dala.debug` / `mix dala.observer` | Interactive debugging / web-based Observer |
| `mix dala.trace` / `mix dala.bench` | Distributed tracing / performance benchmarks |
| `mix dala.provision` | iOS provisioning profile management |
| `mix dala.release` / `mix dala.publish` | Build signed iOS `.ipa` / upload to TestFlight |
| `mix dala.release.android` / `mix dala.publish.android` | Build signed Android `.aab` / upload to Play |
| `mix dala.icon` / `mix dala.cache` | Regenerate app icons / show or clear caches |
| `mix dala.routes` | Validate navigation destinations |
| `mix dala.gen.live_screen` | Generate a LiveView + Dala.Screen pair |
| `mix dala.battery_bench_android` / `mix dala.battery_bench_ios` | Battery benchmarking |
| `mix dala.mcp` | MCP server for AI agents (stdio; HTTP/SSE at `/mcp` on `dala.server`) |

Run `mix help dala.<task>` for options. Full reference: [Dala Commands Guide](guides/dala_commands.md).

## Diagnostics and output contract

`mix dala.doctor`, `mix dala.build`, `mix dala.deploy`, and `mix dala.connect` share one reporting and exit contract:

- **Human (default)** — grouped results; multi-line command excerpts stay hidden.
- **`--quiet`** — errors only: progress, successes, warnings, and warning remediation are suppressed; error diagnostics and their remediation remain.
- **`--verbose`** — adds command evidence (`command: ...`), relevant captured output, and full `.dala/logs/` log paths.
- **`--json`** — reserves stdout for exactly one JSON document; human progress goes to stderr. Failed runs still emit the document before exiting non-zero.

Exit status is `0` only when no diagnostic has severity `error` (warnings are non-fatal). Errors finish through `Mix.raise`, producing a non-zero exit; failed JSON documents carry `"ok": false` and `"exit_code": 1`.

Every diagnostic has a stable namespaced `id` (for example `doctor.tools.adb`, `doctor.project.elixir_lib`, `build.android.gradle`, `deploy.target.not_found`, `connect.device.unauthorized`), `severity` (`ok` | `warn` | `error`), `summary`, `detail`, `remediation` (list of strings), `log_path`, and structured `data`. External command evidence is written under `.dala/logs/` (newest 20 kept) with a bounded tail kept in the diagnostic.

### Doctor

`mix dala.doctor` checks six sections: **Tools**, **Project**, **Build**, **OTP Cache**, **Devices**, and **Environment**. Use `--section <name>` (repeatable or comma-separated, case-insensitive) to execute only selected sections; unknown names fail listing valid sections. Check ids are `doctor.<section>.<check>`, e.g. `doctor.tools.adb`, `doctor.tools.adb_health`, `doctor.tools.xcodebuild`, `doctor.tools.android_java`, `doctor.tools.android_gradle`, `doctor.project.elixir_lib`, `doctor.project.tool_versions`, `doctor.otp_cache.android`, `doctor.otp_cache.ios_sim`, `doctor.otp_cache.ios_device`, `doctor.devices.android`, `doctor.environment.port_4200`, `doctor.environment.version_alignment`. Build, deploy, and connect preflight reuse the same ids and remediation.

`mix dala.doctor --json` emits a single document with `ok`, `exit_code`, `summary` (`ok`/`warn`/`error` counts), `sections` (each `name` + `diagnostics`), and a flat `diagnostics` list. Example `mix dala.doctor --json --section Project` with missing `elixir_lib` (abbreviated to the failing check):

```json
{
  "ok": false,
  "exit_code": 1,
  "summary": { "ok": 4, "warn": 0, "error": 1 },
  "sections": [
    {
      "name": "Project",
      "diagnostics": [
        {
          "id": "doctor.project.elixir_lib",
          "severity": "error",
          "summary": "elixir_lib — not set in dala.exs (path to the Elixir stdlib lib directory)",
          "detail": null,
          "remediation": [
            "Run:  mix dala.install",
            "or add to dala.exs: config :dala_dev, elixir_lib: \"/path/to/elixir/lib\""
          ],
          "log_path": null,
          "data": { "key": "elixir_lib" }
        }
      ]
    }
  ],
  "diagnostics": [
    {
      "id": "doctor.project.elixir_lib",
      "severity": "error",
      "summary": "elixir_lib — not set in dala.exs (path to the Elixir stdlib lib directory)",
      "detail": null,
      "remediation": [
        "Run:  mix dala.install",
        "or add to dala.exs: config :dala_dev, elixir_lib: \"/path/to/elixir/lib\""
      ],
      "log_path": null,
      "data": { "key": "elixir_lib" }
    }
  ]
}
```

## Dev dashboard

`mix dala.server` starts a local Phoenix dashboard (default `localhost:4040`) with device cards (status/deploy/update), streaming device + Elixir logs, watch-mode toggle, and a LAN QR code.

```bash
iex -S mix dala.server   # dashboard + IEx in one process
```

Watch mode can also be controlled programmatically:

```elixir
DalaDev.Server.WatchWorker.start_watching()
DalaDev.Server.WatchWorker.status()
#=> %{active: true, nodes: [...], last_push: ~U[...]}
```

## Hot-push

When Erlang distribution is reachable, `mix dala.deploy` hot-pushes changed BEAMs via RPC (no restart, like `nl/1` in IEx). If dist is unreachable, it falls back to `adb push` + restart. Mixed deploys are supported.

Requires `Dala.Connectivity.Dist.ensure_started/1` at app startup and a matching cookie (default `:dala_secret`).

## Navigation validation

`mix dala.routes` validates `push_screen` / `reset_to` / `pop_to` destinations via AST analysis (`Code.ensure_loaded/1` for module targets).

```bash
mix dala.routes           # print warnings
mix dala.routes --strict  # exit non-zero (for CI)
```

Dynamic destinations and registered name atoms are skipped with a note.

## Battery benchmarks

Measure BEAM idle power draw. `--duration` is in **seconds** (default 1800).

| Preset | Flags | mAh/hr (Moto G, screen on, low brightness) |
|--------|-------|---------------------------------------------|
| No BEAM | — | ~200 |
| Nerves (default) | `-S 1:1 -SDcpu 1:1 -SDio 1 -A 1 -sbwt none` | ~202 |
| Untuned | *(none)* | ~250 |

**Android** (requires WiFi ADB — USB charging skews measurements):

```bash
# one-time: adb -s SERIAL tcpip 5555 && adb connect PHONE_IP:5555 (then unplug)
mix dala.deploy --beam-flags "" --android
mix dala.battery_bench_android --no-build --device 192.168.1.42:5555
```

**iOS** (physical device; `brew install libimobiledevice`; same WiFi as Mac):

```bash
mix dala.deploy --beam-flags "" --ios
mix dala.battery_bench_ios --no-build --wifi-ip 10.0.0.120
```

Notes:
- `mix dala.deploy --beam-flags "..."` persists flags in `dala.exs` and pushes a runtime override. To recover from bad flags: `mix dala.deploy --beam-flags "" --ios|--android`.
- iOS `UIDevice.batteryLevel` is clamped to 5% steps; the iOS bench prompts for a USB `ideviceinfo` reading at the end for 1% precision. Android `dumpsys battery` is 1% natively.
- The bench writes CSV logs under `_build/bench/` and prints taint warnings (screen on, app died, unreachable, flapping).

## Working with an agent (Claude Code / LLM)

Because OTP runs on the device, an agent can connect over Erlang distribution and inspect/drive the app programmatically.

```bash
mix dala.connect                         # tunnel + connect IEx
mix dala.connect --no-iex                # print node names only
```

Node names: `my_app_ios@127.0.0.1` (simulator), `my_app_android_<serial-suffix>@127.0.0.1` (Android).

### Dala.Test (preferred)

`Dala.Test` gives exact app state via RPC — prefer it over screenshots.

```elixir
node = :"my_app_ios@127.0.0.1"

Dala.Test.screen(node)                 #=> MyApp.HomeScreen
Dala.Test.assigns(node)                #=> %{count: 3, ...}
Dala.Test.find(node, "Save")           # find UI nodes by visible text
Dala.Test.inspect(node)                # screen + assigns + nav history + tree

Dala.Test.tap(node, :save)             # tap by tag atom
Dala.Test.back(node)                   # system back (fire-and-forget)
Dala.Test.pop(node)                    # synchronous pop
Dala.Test.navigate(node, MyApp.DetailScreen, %{id: 42})
Dala.Test.select(node, :my_list, 0)

# Simulate device API results
Dala.Test.send_message(node, {:permission, :camera, :granted})
Dala.Test.send_message(node, {:camera, :photo, %{path: "/tmp/p.jpg", width: 1920, height: 1080}})
Dala.Test.send_message(node, {:location, %{lat: 43.65, lon: -79.38, accuracy: 10.0, altitude: 80.0}})
```

Navigation helpers (`pop`, `navigate`, `pop_to`, `pop_to_root`, `reset_to`) are synchronous; `back/1` and `send_message/2` are fire-and-forget (flush with `:rpc.call(node, :sys, :get_state, [:dala_screen])` if needed).

### Shared IEx session

```bash
iex -S mix dala.server   # you and the agent share one connected session
```

Or use separate named sessions: `mix dala.connect --name dala_dev_1@127.0.0.1`.

### MCP tools (native UI)

For screenshots/native gestures/accessibility inspection, add MCP servers in `~/.claude.json`:

```json
{
  "mcpServers": {
    "adb": { "command": "npx", "args": ["adb-mcp"] },
    "ios-simulator": { "command": "ios-simulator-mcp" }
  }
}
```

Install with `npm install -g adb-mcp ios-simulator-mcp`.

### Recommended CLAUDE.md for Dala projects

````markdown
# MyApp — Agent Instructions

## Connect
```bash
mix dala.connect          # discover, tunnel, connect IEx
mix dala.connect --no-iex # print node names without IEx
```

## Inspect / drive (prefer Dala.Test over screenshots)
```elixir
node = :"my_app_ios@127.0.0.1"
Dala.Test.screen(node)
Dala.Test.assigns(node)
Dala.Test.find(node, "text")
Dala.Test.inspect(node)
Dala.Test.tap(node, :tag)
Dala.Test.navigate(node, Screen, %{})
Dala.Test.send_message(node, {:permission, :camera, :granted})
```

## Hot-push / deploy
```bash
mix dala.push            # push changed modules
mix dala.deploy          # push + restart
mix dala.deploy --native # full native rebuild
```
````

## Docs

- [Architecture Guide](guides/architecture.md)
- [Dala Commands Guide](guides/dala_commands.md)
- [Development Workflow](guides/development_workflow.md)
- [Release and Packaging](guides/release_and_packaging.md)
- [TUI Guide](guides/tui.md)
- [Beginner Guide](guides/beginner_guide.md)
- [AGENTS.md](AGENTS.md) — contributor/developer guide
- [build_release.md](build_release.md) — OTP cross-compilation release walkthrough
