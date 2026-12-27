# Design

## Context

See `proposal.md` for motivation. The codebase already has the core building blocks: `DalaDev.LogCollector`/server log buffers and LiveViews, `DalaDev.CrashDump`, `DalaDev.Debugger`/`DalaDev.Observer`, `DalaDev.HotPush`/`DalaDev.Deployer`/`DalaDev.Connector`, Mix tasks (`mix dala.logs`, `mix dala.debug`, `mix dala.deploy`, `mix dala.push`, etc.), the TUI (`DalaDev.Tui.*`), and the design LiveView (`DalaDev.Server.DesignLive`). The change is a v1 UX/capability contract across these surfaces; the user delegated scope selection ("best judgment"), so requirements are intentionally conservative and grounded in existing workflows.

Constraints:
- No breaking CLI flag removals; additive options/output only.
- Device-free unit tests remain the default verification path (`mix test --exclude integration`), per `unit-test-coverage` spec.
- Remote debug actions must be bounded (timeouts/limits) and report failures clearly.
- No new external services.

## Goals / Non-Goals

**Goals:**
- Define testable v1 behavior for log streaming, crash-dump analysis, remote debugging, hot deploy/update, and the design/preview workbench.
- Make target selection, progress, and failures visible across CLI/TUI/web surfaces.
- Prefer structured outputs and reusable seams so new UX can be tested without devices.

**Non-Goals:**
- A full redesign of all web/TUI screens or a new standalone design product.
- Unbounded remote code execution controls, breakpoint debugger, or production mutation tooling.
- Replacing existing transport mechanisms (RPC/ADB/simctl) or adding external log/trace backends.
- Breaking existing command names/flags.

## Decisions

### 1. Specify behavior per capability, implement through existing modules
Each capability maps to existing module surfaces (log collector/server, crash dump, debugger/observer, hot push/deployer/connector, design live) rather than a new parallel subsystem.
- **Why**: Reduces scope risk and keeps tasks implementable incrementally.
- **Alternative considered**: new unified "devtools platform" abstraction. Rejected as too broad for v1.

### 2. Additive UX with explicit target/context
New workflows will require/emit explicit target identity (node/device) and actionable failure messages; multi-target actions will report per-target outcomes.
- **Why**: The main pain in remote workflows is ambiguous target/failure state.
- **Alternative considered**: implicit default target. Rejected except where a single target is safely resolved.

### 3. Bounded diagnostics and structured outputs
Remote eval/trace get explicit limits/timeouts; logs/crash reports support structured export (JSONL/report) alongside human output.
- **Why**: Makes automation/tests possible and avoids hanging developer sessions.
- **Alternative considered**: free-form text only. Rejected because it is hard to assert and reuse.

### 4. Design workbench stays preview/export focused
Design UI v1 covers canvas edit state, generated output inspection, and export; no codebase-writing or device-sync coupling.
- **Why**: Keeps the feature testable and avoids risky file mutation.
- **Alternative considered**: direct "write screen to project". Rejected for v1 (needs stronger safety/ownership rules).

## Risks / Trade-offs

- [Risk] Five capabilities create scope sprawl → Mitigation: v1 requirements are minimal/observable; tasks should land per capability with tests.
- [Risk] UX changes across CLI/TUI/web drift apart → Mitigation: shared module-level contracts (structured results/errors) and capability-specific scenarios.
- [Risk] Remote debug/trace actions can hang or expose too much power → Mitigation: explicit timeouts/limits and no new unrestricted mutation workflows.
- [Risk] Design LiveView behavior is hard to test end-to-end → Mitigation: test pure state/render helpers and LiveView event handlers with existing Phoenix.LiveViewTest patterns.

## Migration Plan

- No data migration. Rollout is additive: new options/views/outputs behind compatible defaults.
- Existing commands keep current behavior when new options are not used.
- Rollback is standard git revert per capability slice.

## Open Questions

<!-- None blocking v1 planning. User delegated scope selection; assumptions are recorded in proposal.md. Implementation should confirm concrete UI/task names when touching each surface. -->
