# DalaDev TUI

## Purpose

Terminal dashboard for `dala_dev` (built on ExRatatui) to inspect devices/nodes, run common tasks, and view output without leaving the terminal.

## Quick start

```bash
mix dala_dev.tui
```

The TUI auto-discovers Android/iOS devices and connected Erlang nodes.

## Keybindings

| Key | Action |
| --- | --- |
| `j`/`k` or `↑`/`↓` | Move selection |
| `h`/`l` or `←`/`→` | Focus nav/detail panel |
| `Tab` / `1`-`4` | Switch tabs (Devices/Tasks/Output/Debug) |
| `Enter` | Select item / run task (prompts for args/confirmation when needed) |
| `r` | Refresh devices/remotes (async) |
| `d` | Deploy to selected device (confirmation) |
| `s` | Start/stop device log stream |
| `i` | Inspect selected node (async) |
| `PgUp`/`PgDn` | Scroll output/logs |
| `x` | Clear output view |
| `Esc` | Close prompt/help or stop active stream/cancel action |
| `?` | Help overlay |
| `q` / `Ctrl+C` | Quit |

## Panels / features

- **Devices:** discovered Android/iOS devices with status, node, and dist-port metadata.
- **Tasks:** browse/run `mix dala.*` tasks by category.
- **Output:** shows task run results.
- **Debug:** remote node snapshot via RPC (Dala/OTP/ERTS/app versions, latency, current screen, memory, process count).

## Pointers

- Architecture/modules: `lib/dala_dev/tui/` (`Tui.App`, `State`, `Devices`, `Remote`, `Tasks`, `Views.*`).
- Tests: `mix test test/dala_dev/tui/`
- Related commands: `mix dala.devices`, `mix dala.connect`, `mix dala.observer`. See [dala_commands.md](dala_commands.md).
