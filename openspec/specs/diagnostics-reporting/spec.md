# Diagnostics Reporting Specification

## Purpose

Provide a shared diagnostic result model and consistent human, quiet, and JSON reporting so every build, deploy, connect, and doctor outcome is actionable for both people and automation.

## Requirements

### Requirement: Diagnostics are structured and self-describing
Every check result and operational error SHALL carry a stable identifier, a severity, a concise summary, an optional detail, and optional remediation guidance.

#### Scenario: Failure includes remediation
- **WHEN** a command produces an error-severity diagnostic
- **THEN** the diagnostic includes a concise summary, the underlying detail when available, and a concrete remediation such as a command to run

#### Scenario: Success has no remediation noise
- **WHEN** a check succeeds
- **THEN** its diagnostic records success severity with its summary and no remediation text

### Requirement: Long command output is conserved and bounded
When an external command fails or emits the cause of a failure, the system SHALL conserve the full output in a log artifact and include a bounded excerpt plus the artifact path in the diagnostic.

#### Scenario: Build failure reports a log artifact
- **WHEN** a native build command exits non-zero
- **THEN** the diagnostic reports the artifact path, the exit code, and the most relevant trailing output lines without flooding the terminal

#### Scenario: Large output is truncated safely
- **WHEN** the captured command output exceeds the excerpt limit
- **THEN** the diagnostic excerpt is bounded and the full output remains available at the reported artifact path

### Requirement: Human and quiet output preserve actionable detail
Human-readable output SHALL show summaries and remediation guidance, and quiet mode SHALL suppress informational output while still printing error diagnostics and their remediation.

#### Scenario: Quiet mode reports errors only
- **WHEN** a command runs with `--quiet` and fails
- **THEN** informational progress is suppressed but the error summary and remediation are still printed

#### Scenario: Human output shows fixes inline
- **WHEN** a check reports warning or error severity in normal mode
- **THEN** its remediation is printed next to the affected check

### Requirement: JSON output is valid and complete
When a command supports `--json`, it SHALL write exactly one valid JSON document to standard output containing the overall outcome, diagnostics, and command-specific results, with human progress kept off standard output.

#### Scenario: Warnings do not corrupt JSON
- **WHEN** a command runs with `--json` and produces warnings or progress messages
- **THEN** parsing standard output succeeds as a single JSON document and the warnings appear in its diagnostics

#### Scenario: Failures are represented in JSON
- **WHEN** a command runs with `--json` and fails
- **THEN** the JSON document includes the failure diagnostics and the process exits non-zero

### Requirement: Exit status reflects reported severity
Commands SHALL exit with status zero only when no error-severity diagnostic is reported; warnings alone SHALL exit zero and any error SHALL exit non-zero.

#### Scenario: Warning-only run succeeds
- **WHEN** a command completes with warnings but no errors
- **THEN** it exits with status zero

#### Scenario: Failed run exits non-zero
- **WHEN** a doctor check, native build, deploy target, or connect target produces an error
- **THEN** the command exits with a non-zero status

### Requirement: Missing or crashing external tools become diagnostics
Failure to find or execute a required external tool SHALL be reported as a structured diagnostic with the tool name and remediation instead of raising an unhandled process or match error.

#### Scenario: Missing executable is reported cleanly
- **WHEN** a required executable such as `adb`, `rsync`, `xcrun`, or `devicectl` is unavailable
- **THEN** the command reports a structured error naming the missing tool and how to install or configure it
