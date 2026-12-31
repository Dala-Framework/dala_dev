# Device Connect Session Specification

## Purpose

Provide a reliable interactive shell handoff for `mix dala.connect` after device nodes are connected, including when the command is run from an existing IEx session.

## Requirements

### Requirement: Connect handoff preserves an active interactive shell
The system SHALL preserve an already-active IEx session when `mix dala.connect` completes device connection without `--no-iex`.

#### Scenario: Running connect from an active IEx session
- **WHEN** a developer runs `mix dala.connect` from an active IEx session and at least one device node connects
- **THEN** the system completes device connection setup without starting a second IEx session and leaves the existing IEx session usable

#### Scenario: Running connect without an active interactive shell
- **WHEN** a developer runs `mix dala.connect` without `--no-iex`, at least one device node connects, and no interactive IEx session is already active
- **THEN** the system either starts an interactive IEx shell or exits with actionable guidance to rerun with `iex -S mix dala.connect` and MUST NOT crash with an undefined-function error

### Requirement: Connect supports target selection, timeout, and local identity
`mix dala.connect` SHALL accept `--device <id>` to limit discovery, tunneling, restart, and connection wait to the matching device, `--timeout <seconds>` to configure the per-node wait deadline, and `--name <node@host>` to set the local distribution node name.

#### Scenario: Device filter restricts operations
- **WHEN** a developer runs `mix dala.connect --device <id>` with a matching device discovered
- **THEN** only that device is tunneled, restarted, and awaited, and other devices are not modified

#### Scenario: Unknown device filter fails before mutations
- **WHEN** a developer runs `mix dala.connect --device <id>` and no discovered device matches
- **THEN** the command reports the unknown identifier, lists available device identifiers, performs no device restart or tunnel changes, and exits non-zero

#### Scenario: Custom local node name is used
- **WHEN** a developer runs `mix dala.connect --name dala_dev_2@127.0.0.1` and local distribution is not yet running
- **THEN** local distribution starts using the requested node name

#### Scenario: Existing local node name conflict is reported
- **WHEN** local distribution is already running under a different node name than requested
- **THEN** the command keeps the existing node connected, reports the name mismatch with guidance, and does not fail the connection

#### Scenario: Custom timeout bounds the wait
- **WHEN** a developer passes `--timeout 10` and a device node does not become reachable
- **THEN** the wait for that node stops after the configured duration and the failure names the timeout value

### Requirement: Connect skips unauthorized devices explicitly
`mix dala.connect` SHALL exclude discovered unauthorized devices from tunneling and restart work and SHALL report them as skipped with remediation instead of attempting operations that produce cryptic errors.

#### Scenario: Unauthorized Android device is reported as skipped
- **WHEN** an Android device is visible to adb in the unauthorized state
- **THEN** connect does not attempt tunnels or restarts for that device and reports it as skipped with guidance to accept the USB debugging prompt

#### Scenario: Only skipped devices remain
- **WHEN** all discovered devices are skipped or fail
- **THEN** connect reports the per-device reasons and exits non-zero

### Requirement: Connect failures include phase and underlying command details
Every connect failure SHALL identify the device, the phase that failed (discovery, tunnel, restart or launch, distribution setup, or node wait), and the underlying command detail such as exit code and output excerpt when available, plus remediation for common causes.

#### Scenario: Simulator app launch exits non-zero
- **WHEN** restarting the app on an iOS simulator returns a non-zero launch result
- **THEN** the failure reports the exit status and output excerpt, names the bundle identifier, and recommends installing or rebuilding the app

#### Scenario: Node wait times out
- **WHEN** a device node does not connect within the configured timeout
- **THEN** the failure names the node and timeout and gives platform-appropriate guidance such as checking app installation, restarting the app, or checking network reachability

#### Scenario: Tunnel setup fails
- **WHEN** setting up adb tunnels for an Android device fails
- **THEN** the failure identifies the failed tunnel operation and includes the underlying adb error detail

#### Scenario: Local distribution cannot start
- **WHEN** starting the local Erlang distribution fails
- **THEN** the error includes the distribution failure reason, EPMD guidance, and a pointer to `mix dala.doctor`

### Requirement: Connect reports results in human, quiet, and JSON modes
`mix dala.connect` SHALL support `--json` and `--quiet`, reporting connected, failed, and skipped devices in a structured result.

#### Scenario: JSON output is valid and complete
- **WHEN** a developer runs `mix dala.connect --json`
- **THEN** standard output is a single valid JSON document containing connected, failed, and skipped device lists with node, platform, phase, error, and remediation fields as applicable

#### Scenario: Quiet mode suppresses progress but keeps errors
- **WHEN** a developer runs `mix dala.connect --quiet` and connection fails
- **THEN** progress messages are suppressed while failure diagnostics and remediation are still printed

### Requirement: Connect exit status reflects connection outcome
`mix dala.connect` SHALL exit with status zero when at least one device node is connected and non-zero when no devices are found or no device node connects.

#### Scenario: At least one device connects
- **WHEN** one or more devices connect successfully, including when another device fails
- **THEN** the command reports the partial failure details and exits with status zero

#### Scenario: No device connects
- **WHEN** devices are found but none connect, or no devices are found
- **THEN** the command reports the reasons and exits with a non-zero status

### Requirement: Connect validates prerequisites before device mutations
`mix dala.connect` SHALL validate required tools and distribution prerequisites before tunneling or restarting apps and SHALL abort with structured remediation when a required prerequisite is missing.

#### Scenario: Required platform tool is missing
- **WHEN** a developer runs connect and a required tool for the target devices such as `adb` or `xcrun` is unavailable
- **THEN** connect reports the missing tool with installation guidance, performs no tunnels or restarts, and exits non-zero
