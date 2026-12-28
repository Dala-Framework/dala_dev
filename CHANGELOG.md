# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.5.2] - 2026-12-28

### Fixed

- Fixed OTP runtime downloads failing on Elixir 1.20 with
  `ArgumentError: invalid option :timeout` by running `curl` through
  `DalaDev.Cmd` timeout handling. Download errors now return
  `{:error, reason}` cleanly and remove partial cache directories.

## [0.3.3] - 2026-06-09

### Fixed
- Phoenix doesn't load when run tool.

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
