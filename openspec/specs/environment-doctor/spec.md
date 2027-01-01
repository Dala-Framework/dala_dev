# Environment Doctor Specification

## Purpose

Make `mix dala.doctor` a trustworthy, scriptable diagnosis of the development environment, project configuration, build prerequisites, cached runtimes, devices, and runtime conflicts, and reuse its checks as preflight diagnostics for build, deploy, and connect.

## Requirements

### Requirement: Doctor reports complete structured sections
Doctor SHALL evaluate tools, project configuration, build readiness, OTP caches, devices, and environment conflicts, and report each check as a structured result with a stable identifier, severity, summary, detail, and remediation.

#### Scenario: Healthy environment passes
- **WHEN** every checked dependency is present and valid
- **THEN** doctor prints all sections, reports zero failures and warnings, and exits with status zero

#### Scenario: Failures are summarized
- **WHEN** one or more required checks fail
- **THEN** doctor prints each failed check with remediation and ends with a failure count and non-zero exit status

### Requirement: Doctor supports scriptable and focused output
Doctor SHALL support `--json`, `--quiet`, `--verbose`, and section filtering so users can script results, inspect underlying command output, or run a focused subset of checks.

#### Scenario: JSON mode is machine-readable
- **WHEN** a user runs `mix dala.doctor --json`
- **THEN** standard output is a single valid JSON document containing the result summary, sections, and per-check identifiers, severities, details, and remediation, and the exit status reflects the overall result

#### Scenario: Verbose mode shows command evidence
- **WHEN** a user runs `mix dala.doctor --verbose` and a tool command fails or warns
- **THEN** the affected check includes the command that ran and the relevant captured output

#### Scenario: Section filtering narrows the report
- **WHEN** a user runs `mix dala.doctor --section Build`
- **THEN** only the requested section's checks are executed and reported, and an unknown section name produces an error listing valid section names

### Requirement: Doctor handles malformed project inputs without crashing
Doctor SHALL report invalid or unreadable project inputs, including syntax errors in `dala.exs` and unreadable dependency metadata, as error diagnostics with remediation instead of raising.

#### Scenario: Malformed dala.exs is diagnosed
- **WHEN** `dala.exs` exists but cannot be parsed
- **THEN** doctor reports a project configuration error naming the file and parse failure, suggests how to fix or regenerate it, continues remaining independent checks, and exits non-zero

#### Scenario: Unreadable dependency files are reported
- **WHEN** project dependency metadata cannot be read
- **THEN** doctor reports the affected check as an error with the underlying reason instead of a crash or stack trace

### Requirement: Doctor validates all build inputs
Doctor SHALL verify the configuration and cached runtimes required by native builds, including `dala_dir`, `elixir_lib`, bundle ID, platform toolchains, and the structural validity of cached Android and iOS OTP runtimes.

#### Scenario: Missing elixir_lib is reported
- **WHEN** `elixir_lib` is absent, still a placeholder, or points to a missing path
- **THEN** doctor reports a failure identifying the key and value and recommends the configuration fix

#### Scenario: Corrupt or incomplete OTP cache is reported
- **WHEN** a cached OTP directory exists but lacks a valid runtime layout or expected schema version
- **THEN** doctor reports the specific cache and expected structure and gives a command to remove and re-download it

#### Scenario: Physical iOS runtime cache is checked on macOS
- **WHEN** doctor runs on macOS and physical iOS builds are configured
- **THEN** doctor verifies the iOS device OTP cache in addition to the simulator and Android caches

### Requirement: Doctor compares project toolchain expectations
When the project declares Elixir or OTP version expectations, doctor SHALL compare them with the active toolchain and report mismatches with an appropriate remediation.

#### Scenario: Project expects a newer Elixir or OTP
- **WHEN** the active Elixir or OTP version does not satisfy the project's declared toolchain version
- **THEN** doctor reports a warning or failure naming both versions and recommends the command to install or select the expected toolchain

### Requirement: Doctor reports native build readiness
Doctor SHALL check native-build prerequisites required by the selected platforms, including Android Gradle wrapper/SDK/JDK readiness, Android Rust static library and toolchain prerequisites (configured `dala_dir`, Rust Android targets, `cargo`, and Android NDK) when Android native builds are selected, and iOS build inputs (Xcode toolchain, iOS project scaffold/build script, and physical-device signing/profile configuration when a physical iOS build is selected). Each check SHALL be a structured diagnostic with stable identifier and remediation.

#### Scenario: Missing Android Rust build prerequisite is reported
- **WHEN** doctor evaluates Android native-build readiness and a required Dala Android Rust library or Rust/NDK prerequisite is missing
- **THEN** doctor reports an error diagnostic identifying the missing prerequisite and gives remediation that includes `mix dala.prebuild` as the canonical prebuild action (and any prerequisite configuration or manual build command needed)

#### Scenario: Physical iOS signing input is missing
- **WHEN** doctor evaluates a physical iOS native-build target and required signing or provisioning configuration is missing or invalid
- **THEN** doctor reports an error diagnostic naming the missing signing input and recommends the configuration or provisioning command to fix it

#### Scenario: Native readiness checks are scoped to selected platforms
- **WHEN** a user runs doctor or preflight for an Android-only native build
- **THEN** Android native-build readiness checks run and iOS-only native-build readiness checks are not reported as failures for that selection

### Requirement: Doctor checks are reusable as preflight diagnostics
Build, deploy, and connect SHALL run the relevant doctor checks before starting long or device-mutating work and abort with the same structured identifiers and remediation when required checks fail. Build preflight SHALL validate native-build prerequisites for the requested native targets. Fast deploy preflight SHALL validate deploy/device prerequisites without requiring native-build-only toolchains, while native deploy preflight SHALL validate the native-build prerequisites for requested platforms.

#### Scenario: Native build stops before running Gradle or Xcode
- **WHEN** a user starts a native build while a required native-build prerequisite is missing
- **THEN** the command reports the failing preflight diagnostic with remediation, does not start the native build or device mutations, and exits non-zero

#### Scenario: Fast deploy does not require native-build-only toolchains
- **WHEN** a user runs a fast deploy without `--native` and native-build-only toolchains are unavailable
- **THEN** deploy preflight does not fail solely because of those native-build-only prerequisites and continues with deploy prerequisite checks

#### Scenario: Native deploy runs native-build preflight
- **WHEN** a user runs `mix dala.deploy --native` for a selected platform
- **THEN** deploy runs the native-build preflight checks for that platform before fetching dependencies, building, or mutating devices and aborts on error diagnostics

#### Scenario: Connect stops before restarting devices
- **WHEN** a user starts connect while a required prerequisite such as `adb` or `xcrun` is missing
- **THEN** the command reports the preflight failure with remediation before modifying any device state and exits non-zero

### Requirement: Doctor warns about missing launcher icon resources
Doctor SHALL report a non-fatal warning in the Project section when a project's manifest launcher icon references have no backing resource files, identifying the missing resource and how to generate it.

#### Scenario: Manifest launcher icon resource is missing
- **WHEN** doctor runs on a project whose manifest references a launcher icon resource (such as `@mipmap/ic_launcher`) that has no backing resource file in the Android resource directories
- **THEN** the Project section reports a non-fatal warning naming the missing launcher icon resource, with remediation pointing at `mix dala.icon` or `mix dala.install`

#### Scenario: Launcher icons are present
- **WHEN** doctor runs on a project whose manifest launcher icon references have backing resource files
- **THEN** the Project section reports no launcher-icon warning
