# Crash Dump Analysis Specification

## Purpose

Help developers capture and understand BEAM crash dumps from Dala nodes with structured summaries and actionable inspection output.

## Requirements

### Requirement: Crash dumps can be captured from a remote target
The system SHALL allow developers to fetch a crash dump from a selected remote node or device path for analysis.

#### Scenario: Remote crash dump fetch succeeds
- **WHEN** a developer requests a crash dump from a reachable target and valid path
- **THEN** the system retrieves the crash dump content and makes it available for parsing and inspection

#### Scenario: Remote crash dump fetch fails
- **WHEN** a crash dump cannot be fetched because the target is unreachable or the path is invalid
- **THEN** the system returns an actionable error that identifies the target and failure reason

### Requirement: Parsed crash dumps provide a developer-facing summary
The system SHALL present a parsed crash dump summary that highlights the crash reason, failing process context, and memory pressure indicators when available.

#### Scenario: Crash dump contains recognizable failure information
- **WHEN** a developer parses a crash dump containing error and process information
- **THEN** the summary surfaces the crash reason, primary failing process context, and key memory or system indicators

#### Scenario: Crash dump is incomplete
- **WHEN** a crash dump is missing expected sections
- **THEN** the system still returns available parsed information and marks missing sections as unavailable

### Requirement: Crash dump analysis can be exported
The system SHALL allow developers to save parsed crash dump analysis in a human-readable report format.

#### Scenario: Exporting a crash report
- **WHEN** a developer exports a parsed crash dump analysis
- **THEN** the system writes a report that includes the summary and available detailed sections for later review
