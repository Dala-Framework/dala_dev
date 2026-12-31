# Tasks

## 1. MCP core, registry, and result normalization

- [x] 1.1 Add MCP core modules under `lib/dala_dev/mcp/` (protocol message handling, tool registry/catalog, tool result/error normalization) and verify unit tests cover initialize/tools-list/tools-call request/response shapes.
- [x] 1.2 Implement structured error mapping from DalaDev diagnostics/validation failures into MCP tool errors and verify tests cover invalid input, missing prerequisite, and command failure cases.

## 2. Job manager and execution model

- [x] 2.1 Implement an in-memory supervised job manager for background tool execution (start/status/output/cancel, bounded output retention) and verify unit tests cover job lifecycle transitions and cancellation.
- [x] 2.2 Integrate hybrid execution in the registry/dispatcher (sync vs job mode) and verify tests show bounded tools return synchronously while long-running/streaming tools return a job id.

## 3. DalaDev command tool catalog (1:1 coverage)

- [x] 3.1 Define the MCP tool catalog with one tool per existing `mix dala.*` command/capability, including names, descriptions, input schemas, execution mode, and safety metadata; verify a test asserts every current `mix dala.*` task has a mapped MCP tool entry.
- [x] 3.2 Implement command adapters that call existing `DalaDev.*` APIs (or safe fallbacks where no seam exists) for device/deploy/build/debug/log/file/env command capabilities and verify unit tests cover representative adapter success and failure paths.
- [x] 3.3 Enforce destructive-action `confirm: true` gating and dry-run passthrough where supported, and verify tests confirm publish/reset-data/cache-clear actions are rejected without confirmation and accepted when confirmed.

## 4. Runtime node testing and inspection tools

- [x] 4.1 Implement runtime node session/status and bounded RPC/eval tools with explicit target and timeout handling, and verify tests cover target validation, timeout/error mapping, and successful RPC responses.
- [x] 4.2 Implement `Dala.Test` convenience wrapper tools (inspection/interaction) over RPC with structured unavailable-capability errors, and verify tests cover at least screen/assigns/navigation/input wrapper calls and missing-runtime behavior.

## 5. Transports and documentation

- [x] 5.1 Add `mix dala.mcp` stdio entrypoint wired to the shared registry/dispatcher and verify a test or scripted stdio exchange can list tools and invoke a bounded tool.
- [x] 5.2 Add HTTP/SSE MCP endpoint integration to `dala.server`/`dala.web` (gated on optional server deps, local-dev-safe defaults) and verify tests cover endpoint/tool invocation availability when server deps are present.
- [x] 5.3 Document MCP setup and usage (stdio config example, HTTP/SSE endpoint, tool groups, job model, confirmation rules) in the appropriate guide/README and verify documented commands/paths match implemented entrypoints.

## 6. End-to-end integration checks

- [x] 6.1 Run focused MCP test suites (`mix test` paths covering `DalaDev.MCP`/task/server integration) and verify they pass.
- [x] 6.2 Run `openspec status --change "mcp-agent-tools" --json` and verify all requested planning artifacts are `done`.

## Workflow follow-up

- Begin implementation from these tasks only after leaving Explore mode and confirming scope.
- Archive the change after implementation and review requirements are satisfied.
