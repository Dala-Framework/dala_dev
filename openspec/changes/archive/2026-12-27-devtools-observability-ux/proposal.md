# Proposal

## Why

`dala_dev` already includes TUI, web dashboard, log collection, crash-dump parsing, remote debugging, deploy/hot-push, and a Dala design/preview LiveView, but these tools are uneven in day-to-day UX and lack a cohesive v1 contract for the workflows developers use most during device bring-up and debugging. This change defines a conservative, capability-focused improvement plan (assumptions recorded because the user requested "best judgment" across all areas) so implementation can prioritize high-value observability and developer-flow upgrades without inventing behavior ad hoc.

## What Changes

- Define a v1 UX/capability contract for **log streaming**: clearer per-node/device stream control, level/pattern filtering, and stable text/JSONL export behavior for live and collected logs.
- Define a v1 UX/capability contract for **crash dump analysis**: easier capture from remote nodes/devices, structured summary output, and actionable inspection/export paths for parsed crash dumps.
- Define a v1 UX/capability contract for **remote node debugging**: predictable attach/target selection, process/state/memory inspection, and bounded remote evaluation/trace workflows with explicit safety/timeout feedback.
- Define a v1 UX/capability contract for **remote deploy / hot update**: clearer deploy target selection, hot-push result reporting, and failure/rollback guidance for common device-cluster update flows.
- Define a v1 UX/capability contract for the **Dala design/preview UI**: more reliable component editing/preview feedback, inspectable generated output, and an explicit save/export workflow for previewed designs.
- Define cross-cutting devtools UX expectations where these areas surface in CLI/TUI/web flows: actionable errors, visible target/context, and non-destructive defaults.

**Assumptions (best-judgment v1):**
- Scope is additive/improvement-oriented; no breaking CLI flag removals.
- "All areas" is interpreted as the existing devtools surfaces in this repo (Mix tasks, TUI, `DalaDev.Server.*` web/LiveView, log/crash/debug/deploy modules), not new external services.
- Remote debug capabilities remain bounded diagnostic tools (timeouts/limits) and do not add unrestricted production mutation workflows.
- Design UI improvements target the existing `DalaDev.Server.DesignLive`/preview workflow, not a new standalone design product.

## Capabilities

### New Capabilities
- `log-streaming`: Live and collected log streaming with device/node targeting, filtering, and export-friendly output.
- `crash-dump-analysis`: Capture, parse, summarize, and inspect BEAM crash dumps with actionable developer-facing output.
- `remote-node-debugging`: Remote node inspection and bounded debugging workflows for processes, state, memory, and tracing.
- `hot-deploy-workflow`: Remote deploy and hot-update workflows with clear target selection, progress, and failure feedback.
- `design-preview-workbench`: Dala design/preview UI editing, preview, and export workflow behavior.

### Modified Capabilities
<!-- None. Existing specs (unit-test-coverage) do not have requirement-level behavior changes; new work must continue to satisfy them. -->

## Impact

- Affected code: `lib/dala_dev/log_collector.ex`, `lib/dala_dev/server/log_*`, `lib/dala_dev/crash_dump.ex`, `lib/dala_dev/debugger.ex`, `lib/dala_dev/observer.ex`, `lib/dala_dev/hot_push.ex`, `lib/dala_dev/deployer.ex`, `lib/dala_dev/connector.ex`, `lib/dala_dev/tui/*`, `lib/dala_dev/server/live/*` (especially `design_live.ex`), and related Mix tasks under `lib/mix/tasks/dala.*`.
- Affected tests: `test/dala_dev/**` and `test/mix/tasks/**` for new/changed device-free behavior contracts.
- APIs: additive CLI/UI options and output fields may be introduced; existing public seams should remain compatible.
- Dependencies/systems: no new external services required; existing Phoenix/LiveView/TUI/runtime RPC/ADB/simctl paths remain the integration points.
- Risk: scope sprawl across many surfaces; mitigated by v1 requirements, bounded diagnostics, and per-capability acceptance scenarios.
