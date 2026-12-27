# Log Streaming Specification

## Purpose

Provide a predictable way for developers to stream, filter, and export Dala runtime logs across connected nodes and devices.

## Requirements

### Requirement: Log streams can be scoped to selected targets
The system SHALL allow developers to scope live and collected log output to one node/device target or to all connected targets.

#### Scenario: Single target selected
- **WHEN** a developer starts log streaming for a specific node or device target
- **THEN** the system shows only log entries from that target and identifies the selected target in the output context

#### Scenario: All targets selected
- **WHEN** a developer starts log streaming for all connected targets
- **THEN** the system includes log entries from each target and labels each entry with its source target

### Requirement: Log output supports diagnostic filtering
The system SHALL allow developers to filter log output by minimum severity and by a text or pattern match.

#### Scenario: Severity filter applied
- **WHEN** a developer sets a minimum log severity
- **THEN** the system omits log entries below that severity from streamed and collected results

#### Scenario: Pattern filter applied
- **WHEN** a developer provides a text or pattern filter
- **THEN** the system includes only matching log entries and preserves the filter in the active stream or collection request

### Requirement: Log export preserves structured entries
The system SHALL export collected logs in a machine-readable format that preserves timestamp, source target, severity, and message content.

#### Scenario: Exporting collected logs
- **WHEN** a developer exports collected logs to a file
- **THEN** the exported file contains one structured record per log entry with timestamp, source target, severity, and message fields

#### Scenario: No matching logs
- **WHEN** filters produce no matching log entries
- **THEN** the system reports an empty result without crashing and preserves the selected target and filter context
