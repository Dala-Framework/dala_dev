# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
