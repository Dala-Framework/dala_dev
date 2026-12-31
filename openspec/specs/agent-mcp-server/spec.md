# agent-mcp-server Specification

## Purpose

Provide a Model Context Protocol (MCP) server that lets AI agents discover and invoke Dala development, deployment, and runtime-testing capabilities through structured tool calls.

## Requirements

### Requirement: MCP server exposes stdio and HTTP/SSE transports
The system SHALL provide an MCP server accessible over stdio for local agent execution in a Dala project context, and over HTTP/SSE when mounted on the Dala dev server/web surface. Both transports SHALL expose the same tool catalog and tool behavior.

#### Scenario: Agent starts stdio MCP server
- **WHEN** an agent launches the Dala MCP stdio entrypoint in a Dala app project
- **THEN** the server accepts MCP protocol messages over stdio and returns tool discovery and tool results over the same transport

#### Scenario: Agent connects over HTTP/SSE
- **WHEN** an agent connects to the MCP HTTP/SSE endpoint on a running Dala dev server/web instance
- **THEN** the server accepts MCP protocol requests and exposes the same tools as the stdio transport

### Requirement: Tool catalog covers all DalaDev command capabilities
The system SHALL expose one MCP tool per existing DalaDev command/capability, providing 1:1 coverage of the `mix dala.*` command surface. Each tool SHALL declare a machine-readable name, description, and input schema, and SHALL map to the corresponding DalaDev capability.

#### Scenario: Agent discovers available tools
- **WHEN** an agent requests the MCP tool list
- **THEN** the response includes a tool entry for every existing DalaDev command/capability with its input schema and description

#### Scenario: Agent invokes a command capability tool
- **WHEN** an agent calls a mapped command tool with valid arguments
- **THEN** the system executes the corresponding DalaDev capability and returns a structured result including outcome and relevant command data

### Requirement: Runtime node testing and inspection tools are available
The system SHALL expose MCP tools for interacting with a connected Dala app node, including connection/session status, bounded remote procedure call/evaluation, and convenience inspection/interaction operations for Dala runtime testing when available on the node.

#### Scenario: Agent inspects a running app
- **WHEN** an agent calls a runtime inspection tool for a connected node with an explicit target
- **THEN** the system returns structured runtime state from the node or a structured error when the node or runtime capability is unavailable

#### Scenario: Agent performs a runtime interaction
- **WHEN** an agent calls a runtime interaction tool (such as navigation, input, or test message delivery) for a connected node
- **THEN** the system performs the requested interaction through the node runtime interface and returns a structured outcome

### Requirement: Long-running and streaming commands use background jobs
The system SHALL execute bounded commands synchronously and SHALL execute long-running or streaming commands as background jobs. Job-starting tool calls SHALL return a job identifier, and the system SHALL provide tools to query job status, retrieve job output, and cancel a job.

#### Scenario: Bounded command returns synchronously
- **WHEN** an agent calls a bounded command tool such as device listing or environment inspection
- **THEN** the tool call completes with the command result in the same response

#### Scenario: Long-running command returns a job handle
- **WHEN** an agent starts a long-running or streaming command such as deploy, log streaming, benchmark, or watch
- **THEN** the system starts the work in the background and returns a job identifier without waiting for full completion

#### Scenario: Agent manages a background job
- **WHEN** an agent requests status, output, or cancellation for a known job identifier
- **THEN** the system returns the current job state and available output, or confirms cancellation, using a structured response

### Requirement: Destructive actions require explicit confirmation
The system SHALL require an explicit confirmation argument for destructive or high-risk side-effectful MCP actions, including publish/upload operations, data-wiping resets, and cache deletion. The system SHALL reject such actions without confirmation and SHALL preserve dry-run behavior where the underlying capability supports it.

#### Scenario: Destructive action without confirmation is rejected
- **WHEN** an agent calls a destructive tool without the required confirmation argument
- **THEN** the system does not perform the destructive action and returns a structured validation error describing the required confirmation

#### Scenario: Confirmed destructive action proceeds
- **WHEN** an agent calls a destructive tool with explicit confirmation
- **THEN** the system executes the requested action and returns a structured outcome

#### Scenario: Dry-run avoids mutation
- **WHEN** an agent calls a tool that supports dry-run with dry-run enabled
- **THEN** the system reports the planned effect without performing the mutating operation

### Requirement: Tool results and errors are structured
The system SHALL return machine-readable tool results that include success or failure status and relevant result data. Tool errors SHALL include an actionable message and, when available, stable diagnostic identifiers and remediation details from the underlying DalaDev operation.

#### Scenario: Tool failure includes actionable diagnostics
- **WHEN** a tool invocation fails because of invalid input, missing prerequisites, unavailable target, or command execution failure
- **THEN** the response contains a structured error with an actionable message and includes diagnostic/remediation details when provided by the underlying operation

#### Scenario: Successful tool result is machine-readable
- **WHEN** a tool invocation succeeds
- **THEN** the response contains structured data that an agent can parse without scraping human-formatted terminal output
