# Proposal

## Why

`dala_dev` exposes a rich CLI/tooling surface for building, deploying, debugging, and testing Dala apps, but AI agents must shell out to ad hoc `mix` commands and parse human-oriented output. An MCP (Model Context Protocol) server gives agents a structured, discoverable, machine-callable interface to the same capabilities, enabling end-to-end develop/deploy/test workflows.

## What Changes

- Add an MCP server surface for `dala_dev` with **both** transports: stdio (`mix dala.mcp` for local agent/project context) and HTTP/SSE mounted on the existing `dala.server`/`dala.web` dashboard.
- Expose **1:1 MCP tool coverage** for every existing `dala_dev` command/capability (all current `mix dala.*` commands), backed by `DalaDev.*` programmatic APIs where seams exist, with structured inputs/outputs/errors aligned with existing diagnostic conventions.
- Add a **runtime node tool group** for connected Dala app nodes: connection/session status, bounded RPC/eval, and convenience wrappers that call `Dala.Test` (and related runtime inspection/interaction) when available on the target node.
- Use a **hybrid execution model**: synchronous results for bounded commands; background job handles (`job_id` + status/output/cancel) for long-running or streaming commands (native deploy/build, release/publish, bench/battery bench, logs/watch/server/web/trace, emulator boot, etc.).
- Apply a **safety gate** for destructive/side-effectful actions: require explicit `confirm: true` for publish uploads, data-wiping reset (`--data`), and cache clear/delete; treat provisioning as side-effectful and explicit. Preserve `dry_run` where supported.
- Add MCP-specific documentation and agent configuration examples (stdio command, HTTP endpoint).

## Capabilities

### New Capabilities
- `agent-mcp-server`: MCP server that exposes dala_dev command capabilities and runtime node testing/inspection tools to AI agents over stdio and HTTP/SSE, with 1:1 command coverage, hybrid job execution, and destructive-action confirmation.

### Modified Capabilities
<!-- None. Existing command/runtime requirements are unchanged; this adds an MCP access surface. -->

## Impact

- New code: `lib/dala_dev/mcp/` (protocol/server, tool registry, command adapters, job manager, runtime-node RPC client), `lib/mix/tasks/dala.mcp.ex` (stdio entrypoint), and server/router integration under `lib/dala_dev/server/` for HTTP/SSE.
- Dependencies: may add an MCP protocol dependency or implement a minimal in-repo MCP JSON-RPC layer (decision in design); must not force optional Phoenix dashboard deps on stdio-only users.
- Existing APIs reused: `DalaDev.Deployer`, `Connector`, `HotPush`, `Discovery.*`, `ScreenCapture`, `LogCollector`, `FileTransfer`, `AppReset`, `DeviceShell`, `Ports`, `DeepLink`, `DeviceClipboard`, `LocationSpoof`, `EnvSnapshot`, `ScreenBaseline`, `Emulators`, `Benchmark`, `Tracing`, `Debugger`, `Observer`, `Provision`, `Release`, `Config`, `Doctor`/diagnostics, etc.
- Security/ops: HTTP endpoint defaults to local dev use (localhost bind) with explicit auth/visibility decision in design; destructive tool calls require confirmation.
- Tests: unit tests for tool registry/schema mapping, argument validation, job lifecycle, safety gating, and RPC wrappers; integration tests for stdio/HTTP MCP protocol flows where feasible.
