# MCP Server for AI Agents

`dala_dev` includes a Model Context Protocol (MCP) server so AI agents can discover and call Dala development, deploy, and runtime-testing capabilities through structured tools.

## Stdio (local agent / project context)

Run from a Dala app project that depends on `dala_dev`:

```bash
mix dala.mcp
```

Example MCP client config:

```json
{
  "mcpServers": {
    "dala": {
      "command": "mix",
      "args": ["dala.mcp"],
      "cwd": "/path/to/your_dala_app"
    }
  }
}
```

The stdio server speaks JSON-RPC MCP messages over stdin/stdout.

## HTTP/SSE (Dala dev server)

When running `mix dala.server` or `mix dala.web`, the MCP endpoint is mounted at:

- `POST /mcp` (JSON-RPC MCP request/response)
- `GET /mcp/sse` (SSE endpoint for MCP-capable clients)

The HTTP endpoint is intended for local development (localhost).

## Tool groups

- **Command tools (`dala_*`)**: 1:1 mapping for existing `mix dala.*` command capabilities (devices, deploy, push, connect, watch, logs, screen, debug, trace, bench, file transfer, release/publish, etc.).
- **Runtime node tools (`dala_node_*`)**: node status/connect, bounded RPC/eval against explicit target nodes.
- **Runtime test tools (`dala_test_*`)**: convenience wrappers that call `Dala.Test` on a connected node (`screen`, `assigns`, `tree`, `find`, `tap`, `back`, `navigate`, `send_message`).
- **Job tools (`dala_job_*`)**: status/output/cancel/list for background jobs.

Use `tools/list` to discover the full catalog and input schemas.

## Execution model

- **Synchronous**: bounded commands return a structured result in the same call.
- **Background jobs**: long-running/streaming commands return `status: "accepted"` with a `job.id`. Poll with `dala_job_status` / `dala_job_output`, or cancel with `dala_job_cancel`.

## Safety

Destructive/high-risk actions require explicit `confirm: true`:

- `publish` / `publish.android` (store uploads)
- `reset --data` (data wipe)
- cache clear/delete and OTP clear actions
- provisioning side-effectful actions

Where supported, pass `dry_run: true` to preview mutating operations (for example deploy).

## Result shape

Tool calls return structured JSON content:

```json
{
  "ok": true,
  "status": "ok",
  "data": { "...": "..." }
}
```

Errors include actionable messages and diagnostics when available:

```json
{
  "ok": false,
  "status": "error",
  "error": {
    "message": "...",
    "id": "mcp.tool.failed",
    "remediation": ["..."]
  }
}
```
