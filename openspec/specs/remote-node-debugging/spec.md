# Remote Node Debugging Specification

## Purpose

Give developers bounded, inspectable remote debugging workflows for connected Dala nodes without requiring ad hoc shell commands.

## Requirements

### Requirement: Remote debugging targets are explicit
The system SHALL require an explicit target node or device before running remote debugging actions.

#### Scenario: Target is provided
- **WHEN** a developer runs a remote debugging action for a specific target
- **THEN** the system executes the action against that target and includes the target identity in the result

#### Scenario: Target is missing or ambiguous
- **WHEN** a remote debugging action is requested without a resolvable target
- **THEN** the system stops with an actionable error that explains how to select a target

### Requirement: Remote inspection returns structured runtime state
The system SHALL provide structured inspection results for remote process, supervision, and memory diagnostics.

#### Scenario: Inspecting a process
- **WHEN** a developer inspects a remote process
- **THEN** the system returns the process identity and available runtime state including message queue, memory, and link/monitor information

#### Scenario: Inspecting node memory
- **WHEN** a developer requests a remote memory report
- **THEN** the system returns a structured memory breakdown for the target node

### Requirement: Remote evaluation and tracing are bounded
The system SHALL execute remote evaluation and tracing actions with explicit time limits and clear completion or failure status.

#### Scenario: Remote evaluation completes
- **WHEN** a developer evaluates an expression on a reachable target within the configured limit
- **THEN** the system returns the evaluation result or a structured error from the target

#### Scenario: Trace window ends
- **WHEN** a developer starts a message trace for a bounded duration
- **THEN** the system stops tracing automatically when the duration ends and returns the captured trace result
