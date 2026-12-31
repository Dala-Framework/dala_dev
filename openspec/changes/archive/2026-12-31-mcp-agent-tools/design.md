# Design

## Context

`dala_dev` already implements device, build/deploy, debug, observability, and release capabilities as Mix tasks plus `DalaDev.*` library modules (see proposal.md). The dev dashboard (`DalaDev.Server.*`) is optional and Phoenix-based. There is no MCP surface today. The change adds an agent-facing MCP access layer without changing existing command behavior.

Constraints:
- Stdio transport must work in a normal Dala app project that depends on `dala_dev` (no Phoenix requirement).
- HTTP/SSE transport must reuse the existing optional dev server/web stack.
- Existing diagnostics contract (`DalaDev.Diagnostic`/structured reports) should remain the source of actionable failure detail.
- Some command capabilities are long-running/streaming or interactive in CLI form; MCP needs machine-safe contracts.

## Goals / Non-Goals

**Goals:**
- Expose all existing `dala_dev` command capabilities as MCP tools with 1:1 coverage.
- Add runtime node testing/inspection tools for connected Dala app nodes.
- Support both stdio and HTTP/SSE transports with the same tool catalog.
- Provide hybrid sync/job execution and destructive-action confirmation.
- Return structured, parseable results/errors.

**Non-Goals:**
- Reimplement Dala runtime `Dala.Test` inside `dala_dev` (only RPC/wrappers to a running node).
- Change existing Mix task CLI semantics or diagnostics requirements.
- Provide remote/public multi-user auth beyond local-dev-safe defaults.
- Replace the existing TUI/web dashboard.

## Decisions

### 1. Shared tool registry with transport adapters
**Decision:** Define a central MCP tool registry/catalog (name, description, JSON input schema, handler, execution mode, safety metadata). Stdio and HTTP/SSE transports call the same registry.
**Rationale:** Guarantees 1:1 parity across transports and keeps command mapping auditable.
**Alternative considered:** Separate tool definitions per transport. Rejected due to drift risk.

### 2. Command adapters over `DalaDev.*` APIs
**Decision:** Implement tool handlers as adapters that call existing `DalaDev.*` modules (Deployer, Connector, HotPush, Discovery, ScreenCapture, LogCollector, FileTransfer, etc.) and normalize results to structured maps. Use Mix-task invocation only where no stable API seam exists.
**Rationale:** Structured data, testability, and less shell-output coupling.
**Alternative considered:** Shell out to `mix dala.*` for everything. Rejected because output is human-oriented and harder to structure safely.

### 3. 1:1 command coverage with stable agent-facing names
**Decision:** Register one tool per existing command/capability (e.g. `dala_devices`, `dala_deploy`, `dala_push`, `dala_watch`, `dala_publish_android`, `dala_gen_live_screen`), plus runtime-node tools (`dala_node_connect`, `dala_node_status`, `dala_node_rpc`, `dala_node_eval`, `dala_test_*` convenience wrappers).
**Rationale:** Satisfies "expose all command/tools" and makes coverage auditable.
**Alternative considered:** Curated merged tools only. Rejected because it obscures command-specific options and risks missing capabilities.

### 4. Hybrid execution with in-memory jobs
**Decision:** Bounded handlers return synchronously. Long-running/streaming handlers start a supervised in-memory job and return `job_id`; companion tools provide `job_status`, `job_output`, `job_cancel` (and optional list). Job output is bounded/retained for the server session.
**Rationale:** Prevents client timeouts and supports logs/watch/server/long builds.
**Alternative considered:** Always-blocking calls. Rejected for streaming/long operations.

### 5. Destructive-action confirmation gate
**Decision:** Tools marked destructive require `confirm: true` (publish uploads, reset with data wipe, cache clear/delete, and other explicitly marked side-effectful mutations). Handlers validate before execution. `dry_run` is exposed where underlying capability supports it.
**Rationale:** Reduces accidental irreversible agent actions while keeping normal dev flows usable.
**Alternative considered:** Rely only on MCP client permissions. Rejected as insufficient server-side protection.

### 6. Minimal MCP protocol layer in-repo (initial)
**Decision:** Implement a small MCP JSON-RPC protocol/transport layer in `dala_dev` for required features (initialize, tools/list, tools/call, ping; stdio and HTTP/SSE). Keep it isolated so a future library adapter can replace it.
**Rationale:** Avoids adding a required dependency and keeps stdio usable without Phoenix; limits scope to needed behavior.
**Alternative considered:** Adopt an external MCP Elixir library now. Deferred as follow-up if/when it cleanly supports both transports and optional-dep constraints.

### 7. Runtime node tools use explicit targets and bounded RPC
**Decision:** Runtime tools require explicit node/device target (or a previously connected managed session id) and bounded timeouts. `rpc_call` invokes allowlisted/explicit MFA-style calls; convenience `dala_test_*` tools wrap known `Dala.Test` functions via RPC and return structured not-available errors when missing.
**Rationale:** Aligns with remote-node-debugging safety (explicit target, bounded execution) and avoids interactive IEx coupling.
**Alternative considered:** Free-form eval only. Kept as bounded eval option but not the only path.

## Risks / Trade-offs

- [Protocol drift / MCP spec changes] → Isolate protocol layer and keep supported method set minimal; add conformance tests.
- [1:1 coverage creates a large tool surface] → Generate/centralize catalog metadata and add tests that assert every `mix dala.*` command has a mapping.
- [Long-running jobs consume memory/processes] → Bound output buffers, enforce timeouts/retention, and expose cancellation.
- [HTTP endpoint exposure] → Bind/local-dev defaults and document risk; no secrets beyond existing local context.
- [Destructive calls by agents] → Server-side `confirm: true` gate and dry-run support.
- [Missing runtime `Dala.Test` on target node] → Return structured capability-unavailable error with remediation.

## Migration Plan

1. Add MCP core (registry, schemas, job manager, result/error normalization).
2. Add command adapters with 1:1 coverage and safety metadata.
3. Add runtime node adapters/wrappers.
4. Add stdio Mix task and HTTP/SSE endpoint; gate HTTP on server deps.
5. Add docs and agent config examples.
Rollback: remove `mix dala.mcp`/endpoint wiring; existing CLI/server behavior remains unchanged.

## Open Questions

- Should HTTP/SSE require a shared local token when enabled, or is localhost-only binding sufficient for the initial release?
- Should job state/output be process-memory only (initial) or optionally persisted under `.dala/` for post-mortem inspection?
